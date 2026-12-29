module Studio.GraphImageScatter;
import "graph_images.ink" as g;
import "portimages_patterns.ink" as p;
import "portimages_core.ink" as k;
import "rig.ink" as r;
import "std:json" as j;

// The IDs are indexed. Other authored placement and layout properties
// travel with the packet, including the details of occluded instances.
record Placement {id:u32,shapeId:u32,attributes:List<j.Member>,}
record Layout {placements:List<Placement>,attributes:List<j.Member>,}
record Inputs {
    instanceId:g.Image,shapeId:g.Image,uv:g.Image,coverage:g.Image,
    height:Option<g.Image>,normal:Option<g.Image>,layout:Option<Layout>,
}
record Surface {
    format:String,version:u32,instanceId:g.Image,shapeId:g.Image,uv:g.Image,coverage:g.Image,
    height:Option<g.Image>,normal:Option<g.Image>,layout:Option<Layout>,
}
pub fn placement(id:u32,shapeId:u32)->Placement {return Placement{id:id,shapeId:shapeId,attributes:[]};}
pub fn inputs(ids:g.Image,shapes:g.Image,uv:g.Image,coverage:g.Image)->Inputs {
    return Inputs{instanceId:ids,shapeId:shapes,uv:uv,coverage:coverage,height:None,normal:None,layout:None};
}
fn packet(data:Inputs)->Surface {
    return Surface{format:"ink-studio/scatter-surface",version:1,instanceId:data.instanceId,
        shapeId:data.shapeId,uv:data.uv,coverage:data.coverage,height:data.height,normal:data.normal,layout:data.layout};
}
fn discrete(d:g.Descriptor)->Bool {
    return d.intent=="data" && d.layout=="r" && d.units=="unitless" && d.sampling=="nearest" && g.floating(d.precision);
}
fn descriptors(s:Surface)->Bool {
    let uv=s.uv.descriptor;
    return discrete(s.instanceId.descriptor) && discrete(s.shapeId.descriptor) && uv.intent=="data" &&
        uv.layout=="rg" && uv.units=="uv" && g.floating(uv.precision) && s.coverage.descriptor.intent=="mask" &&
        s.height.fold(fn(im)=>im.descriptor.intent=="height",fn(u)=>true) &&
        s.normal.fold(fn(im)=>im.descriptor.intent=="normal",fn(u)=>true);
}
fn aligned(first:g.Image,image:g.Image)->Bool {
    return g.aligned(first,image,false) && first.descriptor.tiling==image.descriptor.tiling;
}
fn additional(image:Option<g.Image>)->List<g.Image> {return image.fold(fn(im)=>[im],fn(u)=>[]);}
fn grid(source:Surface)->Result<Bool,String> {
    let first=g.requireImage(source.instanceId,None)?;
    if first.raster.width*first.raster.height>1000000 {return Err("Scatter surface exceeds its texel budget");}
    let others=[source.shapeId,source.uv,source.coverage].concat(additional(source.height)).concat(additional(source.normal));
    var error:String="";
    for im in others {
        if error=="" {
            if !g.valid(im,None) {error="Expected a valid typed image";}
            else {if !aligned(first,im) {error="Scatter maps must have aligned grids and addressing";}}
        }
    }
    if error!="" {return Err(error);}
    if !descriptors(source) {
        return Err("Scatter surface needs discrete IDs, planar RG UVs, coverage and optional height and normal");
    }
    return Ok(true);
}
fn validId(id:u32)->Bool {return id>=1 && id<=4096;}
fn checkLayout(layout:Layout,visible:List<p.Association>)->Result<Bool,String> {
    if length(layout.placements)>4096 {return Err("Scatter layout needs a bounded placement list");}
    var shapes:Buffer<u32>=buffer_fill(4097,0);
    var good:Bool=true;
    for row in layout.placements {
        good=good && validId(row.id) && validId(row.shapeId) && shapes.at_or(row.id,0)==0;
        if good {shapes=shapes.set(row.id,row.shapeId);}
    }
    var missing:Bool=false;
    for row in visible {
        let shape=shapes.at_or(row.id,0);
        if shape==0 {missing=true;} else {good=good && shape==row.shapeId;}
    }
    if !good {return Err("Scatter layout is inconsistent with the visible instance IDs");}
    if missing {return Err("Scatter layout omits a visible instance");}
    return Ok(true);
}
fn read(s:Surface)->Result<Surface,String> {
    if s.format!="ink-studio/scatter-surface" || s.version!=1 {return Err("Expected a version 1 scatter surface");}
    let checked=grid(s)?;
    let relations=p.associations(s.instanceId.raster.data,s.shapeId.raster.data,s.coverage.raster.data,g.scale(s.coverage.descriptor));
    if !relations.valid {return Err("Scatter IDs and coverage must identify the same visible instance");}
    let layout=s.layout.fold(fn(v)=>checkLayout(v,relations.visible),fn(u)=>Ok(true))?;
    return Ok(s);
}
pub fn surface(data:Inputs)->Result<Surface,String> {return read(packet(data));}
pub fn valid(source:Surface)->Bool {return read(source).fold(fn(v)=>true,fn(e)=>false);}

record Selection {format:String,version:u32,ids:List<u32>,}
record Span {low:u32,high:u32,}
record Options {
    instanceIds:Option<List<u32>>,shapeIds:Option<List<u32>>,instanceRange:Option<Span>,shapeRange:Option<Span>,
    fraction:f64,invert:Bool,seed:Option<f64>,
}
enum Query {Filter(Options),Saved(Selection),}
record Mask {value:g.Image,selection:Selection,}
pub fn options()->Options {
    return Options{instanceIds:None,shapeIds:None,instanceRange:None,shapeRange:None,fraction:1f64,invert:false,seed:None};
}
pub fn all()->Query {return Query.Filter(options());}
pub fn selection(ids:List<u32>)->Selection {return Selection{format:"ink-studio/scatter-selection",version:1,ids:ids};}
fn validIds(ids:List<u32>)->Bool {
    if length(ids)>4096 {return false;}
    var seen:Buffer<Bool>=buffer_fill(4097,false);
    var good:Bool=true;
    for id in ids {
        good=good && validId(id) && !seen.at_or(id,false);
        if good {seen=seen.set(id,true);}
    }
    return good;
}
fn isSelection(s:Selection)->Bool {
    return s.format=="ink-studio/scatter-selection" && s.version==1 && validIds(s.ids);
}
fn range(span:Option<Span>)->Span {return span.fold(fn(v)=>v,fn(u)=>Span{low:1,high:4096});}
fn permitted(s:Span)->Bool {return validId(s.low) && validId(s.high) && s.low<=s.high;}
fn key(prefix:String,seed:f64)->String {return string_concat(prefix,if seed==0f64 {"0"} else {g.number(seed)});}
fn filterBy(o:Options,seed:f64)->Result<p.Selector,String> {
    let a=range(o.instanceRange);
    let b=range(o.shapeRange);
    let ids:List<u32>=o.instanceIds.fold(fn(v)=>v,fn(u)=>[]);
    let types:List<u32>=o.shapeIds.fold(fn(v)=>v,fn(u)=>[]);
    let n=o.seed.fold(fn(v)=>v,fn(u)=>seed);
    if !permitted(a) || !permitted(b) || !validIds(ids) || !validIds(types) || !g.unit(o.fraction) || !g.safeInteger(n) {
        return Err("Invalid scatter selection IDs, fraction or seed");
    }
    return Ok(p.Selector{ids:ids,types:types,all:o.instanceIds==None,anyType:o.shapeIds==None,first:a.low,last:a.high,
        low:b.low,high:b.high,invert:o.invert,key:key("scatter subset/",n),fraction:o.fraction});
}
fn saved(s:Selection)->Result<p.Selector,String> {
    if !isSelection(s) {return Err("Invalid saved scatter selection");}
    return filterBy(Options{..options(),instanceIds:Some(s.ids)},0f64);
}
fn selector(q:Query,seed:f64)->Result<p.Selector,String> {
    return match q {Query.Filter(o)=>filterBy(o,seed),Query.Saved(s)=>saved(s),};
}
fn meta(source:Surface,intent:String,precision:String)->g.Settings {
    let d=source.coverage.descriptor;
    return g.Settings{..g.settings(intent),precision:Some(precision),tiling:d.tiling,pixelPitchMm:d.pixelPitchMm,materialSeed:d.materialSeed};
}
fn maskImage(source:Surface,data:List<f64>)->Result<g.Image,String> {
    let raster=g.Raster{..source.instanceId.raster,data:data,storage:"array"};
    return g.declare(raster,meta(source,"mask","float32"));
}
// Decide once for each visible instance. Sorting the selected IDs is
// independent of first appearance and the raster's scan direction.
fn markVisible(source:Surface,s:p.Selector)->p.Selection {
    let chosen=buffer(p.flags(s.ids,s.all));
    let kinds=buffer(p.flags(s.types,s.anyType));
    let salt=p.salt(s.key);
    let types=buffer(source.shapeId.raster.data);
    let samples=buffer(source.coverage.raster.data);
    let divisor=g.scale(source.coverage.descriptor);
    var state:Buffer<u32>=buffer_fill(4097,0);
    var data:Buffer<f64>=Buffer.empty();
    var highest:u32=0;
    var i:u32=0;
    for x in source.instanceId.raster.data {
        let id=u32_from_f64(x).fold(fn(n)=>n,fn(u)=>0);
        let old=state.at_or(id,0);
        if id>0 && old==0 {
            let shape=u32_from_f64(types.at_or(i,0f64)).fold(fn(n)=>n,fn(u)=>0);
            let selected=s.invert!=(chosen.at_or(id,false) && kinds.at_or(shape,false) && p.allowed(s,salt,id,shape));
            state=state.set(id,if selected {2} else {1});
            if selected && id>highest {highest=id;}
        }
        let value=if state.at_or(id,0)==2 {samples.at_or(i,0f64)/divisor} else {0f64};
        data=data.push(value);
        i=i+1;
    }
    var selected:Buffer<u32>=Buffer.empty();
    for id in k.seq(highest+1) {if state.at_or(id,0)==2 {selected=selected.push(id);}}
    return p.Selection{ids:selected.freeze(),data:data.freeze()};
}
fn selected(source:Surface,q:Query,seed:f64)->Result<Mask,String> {
    let decision=selector(q,seed)?;
    let output=markVisible(source,decision);
    let value=maskImage(source,output.data)?;
    return Ok(Mask{value:value,selection:selection(output.ids)});
}
pub fn mask(input:Surface,q:Query,seed:f64)->Result<Mask,String> {
    let source=read(input)?;
    return selected(source,q,seed);
}

record Texel {x:u32,y:u32,}
record Probe {pixel:Option<Texel>,instanceId:Option<u32>,}
record Bounds {firstX:u32,firstY:u32,lastX:u32,lastY:u32,}
record Sample {texel:Texel,coverage:f64,uv:Option<g.Pair>,height:Option<f64>,normal:Option<r.Point>,}
record Inspection {
    status:String,instanceId:u32,shapeId:u32,visiblePixels:u32,coverageSum:f64,
    bounds:Option<Bounds>,placement:Option<Placement>,sample:Option<Sample>,
}
record Inspected {value:Inspection,mask:g.Image,}
pub fn origin()->Probe {return Probe{pixel:None,instanceId:None};}
pub fn at(x:u32,y:u32)->Probe {return Probe{pixel:Some(Texel{x:x,y:y}),instanceId:None};}
pub fn instance(id:u32)->Probe {return Probe{pixel:None,instanceId:Some(id)};}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(n)=>n,fn(u)=>0);}
record Hit {id:u32,offset:u32,}
fn hit(grid:g.Raster,o:Probe)->Result<Hit,String> {
    let message="Scatter inspection needs an in-bounds pixel or a positive instance ID";
    if o.instanceId!=None && o.pixel!=None {return Err("Scatter inspection takes one pixel or one instance ID");}
    if o.instanceId==None {
        let q=o.pixel.fold(fn(v)=>v,fn(u)=>Texel{x:0,y:0});
        if q.x>=grid.width || q.y>=grid.height {return Err(message);}
        let pos=q.y*grid.width+q.x;
        return Ok(Hit{id:index(grid.data.at_or(pos,0f64)),offset:pos});
    }
    let id=o.instanceId.fold(fn(v)=>v,fn(u)=>0);
    if !validId(id) {return Err(message);}
    let n=length(grid.data);
    var pos:u32=n;
    var i:u32=0;
    for x in grid.data {
        if pos==n && x==f64_from_u32(id) {pos=i;}
        i=i+1;
    }
    return Ok(Hit{id:id,offset:pos});
}
fn findPlacement(layout:Layout,id:u32)->Option<Placement> {
    var found:Option<Placement>=None;
    for row in layout.placements {if row.id==id {found=Some(row);}}
    return found;
}
fn normalAt(image:g.Image,offset:u32)->r.Point {
    let d=image.descriptor;
    let grid=image.raster;
    let start=offset*grid.channels;
    let lanes=k.seq(grid.channels).map(fn(c)=>grid.data.at_or(start+c,0f64));
    let xyz=p.normal(lanes,g.maximum(d.precision),d.alpha=="premultiplied");
    return r.point(xyz.at_or(0,0f64),xyz.at_or(1,0f64),xyz.at_or(2,1f64));
}
fn sampled(source:Surface,found:Hit,stamp:g.Image)->Option<Sample> {
    let i=found.offset;
    if i>=length(stamp.raster.data) {return None;}
    let w=stamp.raster.width;
    let xy=Texel{x:rem_or(i,w,0),y:quot_or(i,w,0)};
    let values=source.uv.raster.data;
    let uv=g.pair(values.at_or(2*i,0f64),values.at_or(2*i+1,0f64));
    return Some(Sample{texel:xy,coverage:stamp.raster.data.at_or(i,0f64),uv:if found.id==0 {None} else {Some(uv)},
        height:source.height.fold(fn(im)=>Some(im.raster.data.at_or(i,0f64)),fn(u)=>None),
        normal:source.normal.fold(fn(im)=>Some(normalAt(im,i)),fn(u)=>None)});
}
fn bounds(s:p.Stamp)->Option<Bounds> {
    if s.visiblePixels==0 {return None;}
    return Some(Bounds{firstX:index(s.firstX),firstY:index(s.firstY),lastX:index(s.lastX),lastY:index(s.lastY)});
}
fn status(id:u32,count:u32,placement:Option<Placement>)->String {
    if id==0 {return "background";}
    if count>0 {return "visible";}
    return if placement==None {"missing"} else {"occluded"};
}
fn report(source:Surface,found:Hit,stamp:g.Image)->Inspection {
    let id=found.id;
    let grid=stamp.raster;
    let stats=p.inspect(grid.data,grid.width,grid.height);
    let item:Option<Placement>=source.layout.fold(fn(v)=>findPlacement(v,id),fn(u)=>None);
    let shape=if found.offset<length(grid.data) {index(source.shapeId.raster.data.at_or(found.offset,0f64))}
        else {item.fold(fn(row)=>row.shapeId,fn(u)=>0)};
    return Inspection{status:status(id,stats.visiblePixels,item),instanceId:id,shapeId:shape,placement:item,
        visiblePixels:stats.visiblePixels,coverageSum:stats.coverageSum,bounds:bounds(stats),sample:sampled(source,found,stamp)};
}
pub fn inspect(input:Surface,o:Probe)->Result<Inspected,String> {
    let source=read(input)?;
    let found=hit(source.instanceId.raster,o)?;
    let ids:List<u32>=if found.id==0 {[]} else {[found.id]};
    let stamp=selected(source,Query.Saved(selection(ids)),0f64)?;
    return Ok(Inspected{value:report(source,found,stamp.value),mask:stamp.value});
}

record EditOptions {action:String,shapeId:Option<u32>,}
record Edits {hide:List<u32>,replace:List<p.Association>,}
pub fn edits()->Edits {return Edits{hide:[],replace:[]};}
pub fn hide()->EditOptions {return EditOptions{action:"hide",shapeId:None};}
pub fn replace(shapeId:u32)->EditOptions {return EditOptions{action:"replace",shapeId:Some(shapeId)};}
pub fn edit(s:Selection,o:EditOptions)->Result<Edits,String> {
    if !isSelection(s) {return Err("Scatter edit needs a valid selection and edit options");}
    if o.action=="hide" && o.shapeId==None {return Ok(Edits{..edits(),hide:s.ids});}
    let id=o.shapeId.fold(fn(v)=>v,fn(u)=>0);
    if o.action!="replace" || id<1 || id>32 {return Err("Scatter edit needs hide or a replacement library shape ID");}
    return Ok(Edits{..edits(),replace:p.replacements(s.ids,id)});
}
record Built {value:Surface,}
record Changes {value:Edits,}
pub fn runScatterSurface(data:Inputs)->Result<Built,String> {
    let source=surface(data)?;
    return Ok(Built{value:source});
}
pub fn runScatterMask(source:Surface,q:Query,seed:f64)->Result<Mask,String> {return mask(source,q,seed);}
pub fn runScatterInspect(source:Surface,o:Probe)->Result<Inspected,String> {return inspect(source,o);}
pub fn runScatterEdit(s:Selection,o:EditOptions)->Result<Changes,String> {
    let value=edit(s,o)?;
    return Ok(Changes{value:value});
}
