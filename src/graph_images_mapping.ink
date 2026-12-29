module Studio.GraphImageMapping;
import "graph_images.ink" as g;
import "graph_images_scatter.ink" as s;
import "graph_images_texels.ink" as tex;
import "graph_images_color.ink" as pix;
import "portimages_patterns.ink" as p;
import "portimages_core.ink" as k;
import "rig.ink" as r;
import "js_math.ink" as m;

record Options {
    mode:String,opacity:f64,textureBy:String,uvScale:g.Pair,uvOffset:g.Pair,uvAngle:f64,
    filter:String,border:g.Border,seed:Option<f64>,
}
record Color {options:Options,value:tex.Pigment,}
record Gray {options:Options,value:f64,}
record Mapped {value:g.Image,mask:g.Image,}
pub fn options()->Options {
    return Options{mode:"replace",opacity:1f64,textureBy:"shape",uvScale:g.pair(1f64,1f64),uvOffset:g.pair(0f64,0f64),
        uvAngle:0f64,filter:"image",border:g.inherit(),seed:None};
}
pub fn pigment()->Color {return Color{options:options(),value:tex.hex("#ffffff")};}
pub fn gray()->Gray {return Gray{options:options(),value:1f64};}
fn bounded(v:g.Pair)->Bool {return g.finitePair(v) && m.abs(v.x)<=64f64 && m.abs(v.y)<=64f64;}
fn by(mode:String)->u32 {
    if mode=="shape" {return 0;}
    if mode=="instance" {return 1;}
    return if mode=="random" {2} else {3};
}
fn transform(o:Options,count:u32,seed:f64)->Result<p.Transform,String> {
    let key=o.seed.fold(fn(n)=>n,fn(u)=>seed);
    let pick=by(o.textureBy);
    if (o.mode!="replace" && o.mode!="tint") || !g.unit(o.opacity) || pick>2 || !bounded(o.uvOffset) ||
        !bounded(o.uvScale) || o.uvScale.x==0f64 || o.uvScale.y==0f64 || !is_finite(o.uvAngle) ||
        !tex.validFilter(o.filter) || !g.safeInteger(key) {
        return Err("Invalid scatter mapping mode, opacity, UV transform or texture picking");
    }
    let edges=g.borders(o.border,g.edges("clamp","clamp"))?;
    if count>32 {return Err("Scatter mapper supports up to 32 textures");}
    return Ok(p.Transform{angle:o.uvAngle,scale:[o.uvScale.x,o.uvScale.y],offset:[o.uvOffset.x,o.uvOffset.y],
        opacity:o.opacity,by:pick,textures:count,key:s.key("scatter texture/",key)});
}
fn compatible(d:g.Descriptor,colored:Bool)->Bool {
    return if colored {d.intent=="color"} else {g.gray(d)};
}
fn kind(colored:Bool)->String {return if colored {"color"} else {"gray"};}
fn existing(source:s.Surface,base:g.Image,colored:Bool)->Result<g.Image,String> {
    let image=g.requireImage(base,None)?;
    if !g.aligned(source.instanceId,image,false) || !compatible(image.descriptor,colored) {
        return Err(string_concat(string_concat("Scatter mapper needs an aligned ",kind(colored))," base image"));
    }
    return Ok(image);
}
fn fresh(source:s.Surface,colored:Bool,tint:Bool)->Result<g.Image,String> {
    if tint {return Err("Scatter tint needs a base image");}
    let grid=source.instanceId.raster;
    let stride:u32=if colored {4} else {1};
    let plan=if colored {s.meta(source,"color","unorm8")} else {s.meta(source,"data","float32")};
    let words=buffer_fill(grid.width*grid.height*stride,0f64).freeze();
    let r0=g.Raster{..grid,channels:stride,data:words};
    let d=g.descriptor(r0,plan)?;
    return Ok(g.wrap(r0,d));
}
fn reader(image:g.Image,colored:Bool,o:Options)->Result<tex.Reader,String> {
    let valid=g.requireImage(image,None)?;
    if !compatible(valid.descriptor,colored) {
        return Err(string_concat(string_concat("Scatter ",kind(colored))," texture has an incompatible image type"));
    }
    return tex.prepare(valid,o.filter,o.border,!colored);
}
fn readers(images:List<g.Image>,colored:Bool,o:Options)->Result<tex.Atlas,String> {
    let results=images.map(fn(im)=>reader(im,colored,o));
    var issue:String="";
    var out:Buffer<tex.Reader>=Buffer.empty();
    for result in results {
        if issue=="" {
            issue=result.fold(fn(v)=>"",fn(e)=>e);
            if issue=="" {out=out.push(result.fold(fn(v)=>v,fn(e)=>tex.Reader{entry:tex.empty(),values:[]}));}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(tex.combine(out.freeze()));
}
fn addresses(source:s.Surface,weights:List<f64>,t:p.Transform)->List<p.Sample> {
    let ids=buffer(source.instanceId.raster.data);
    let kinds=buffer(source.shapeId.raster.data);
    let uv=buffer(source.uv.raster.data);
    let salt=p.salt(t.key);
    let c=m.cos(p.rad(t.angle));
    let sine=m.sin(p.rad(t.angle));
    var i:u32=0;
    var positions:Buffer<p.Sample>=Buffer.empty();
    for w in weights {
        if w*t.opacity==0f64 {positions=positions.push(p.Sample{weight:0f64,index:0,u:0f64,v:0f64});}
        else {
            let id=s.index(ids.at_or(i,0f64));
            let shape=s.index(kinds.at_or(i,0f64));
            let a=uv.at_or(i*2,0f64)-0.5f64;
            let b=uv.at_or(i*2+1,0f64)-0.5f64;
            positions=positions.push(p.mapped(t,salt,c,sine,id,shape,a,b,w));
        }
        i=i+1;
    }
    return positions.freeze();
}
record Frame {base:g.Image,tint:Bool,mask:g.Image,points:List<p.Sample>,}
fn frame(input:s.Surface,base:Option<g.Image>,textures:u32,q:s.Query,o:Options,seed:f64,colored:Bool)->Result<Frame,String> {
    let source=s.read(input)?;
    let t=transform(o,textures,seed)?;
    let tint=o.mode=="tint";
    let dst=base.fold(fn(im)=>existing(source,im,colored),fn(u)=>fresh(source,colored,tint))?;
    // A mapper seed controls texture slots. Only an explicit selector
    // seed can override the graph context used for picking a subset.
    let chosen=s.selected(source,q,seed)?;
    let samples=addresses(source,chosen.value.raster.data,t);
    return Ok(Frame{base:dst,tint:tint,mask:chosen.value,points:samples});
}
fn finish(frame:Frame,words:List<f64>)->Mapped {
    let grid=g.Raster{..frame.base.raster,data:words};
    return Mapped{value:g.wrap(grid,frame.base.descriptor),mask:frame.mask};
}
fn grayPixels(frame:Frame,data:List<pix.Pixel>,solid:f64)->Result<Mapped,String> {
    if !g.unit(solid) {return Err("Scatter grayscale value must be in [0,1]");}
    let d=frame.base.descriptor;
    let divisor=g.scale(d);
    let previous=buffer(frame.base.raster.data);
    let samples=buffer(data);
    var i:u32=0;
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for point in frame.points {
        let old=previous.at_or(i,0f64);
        if point.weight==0f64 {out=out.push(old);}
        else {
            let value=p.gray(old,divisor,solid,samples.at_or(i,tex.white()).rgb.x,frame.tint,point.weight);
            if issue=="" {issue=g.packIssue(value,d,false,"clamp");}
            out=out.push(g.encode(value,d,false));
        }
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(finish(frame,out.freeze()));
}
pub fn grayscale(source:s.Surface,base:Option<g.Image>,textures:List<g.Image>,q:s.Query,o:Gray,seed:f64)->Result<Mapped,String> {
    let plan=frame(source,base,length(textures),q,o.options,seed,false)?;
    let atlas=readers(textures,false,o.options)?;
    return grayPixels(plan,tex.sample(atlas,plan.points),o.value);
}

record Change {pixel:pix.Pixel,active:Bool,}
fn mix(previous:pix.Pixel,sample:pix.Pixel,solid:pix.Pixel,tint:Bool,weight:f64)->Change {
    let amount=p.amount(weight,solid.a,sample.a);
    let a=p.opacity(amount,previous.a,tint);
    if amount==0f64 || a==0f64 {return Change{pixel:previous,active:false};}
    let old=previous.rgb;
    let ink=solid.rgb;
    let src=sample.rgb;
    let x=p.blend(old.x,ink.x,src.x,amount,previous.a,a,tint);
    let y=p.blend(old.y,ink.y,src.y,amount,previous.a,a,tint);
    let z=p.blend(old.z,ink.z,src.z,amount,previous.a,a,tint);
    return Change{pixel:pix.pixel(r.point(x,y,z),a),active:true};
}
fn changes(frame:Frame,base:List<pix.Pixel>,sampled:List<pix.Pixel>,solid:pix.Pixel)->List<Change> {
    let source=buffer(base);
    let colors=buffer(sampled);
    var i:u32=0;
    var out:Buffer<Change>=Buffer.empty();
    for point in frame.points {
        let old=source.at_or(i,tex.black());
        let sample=colors.at_or(i,tex.white());
        out=out.push(mix(old,sample,solid,frame.tint,point.weight));
        i=i+1;
    }
    return out.freeze();
}
fn transformColor(v:Change,curve:pix.Curve)->Change {
    if !v.active {return v;}
    return Change{pixel:pix.pixel(pix.apply(curve,v.pixel.rgb),v.pixel.a),active:true};
}
fn encode(v:pix.Pixel,d:g.Descriptor)->Result<List<f64>,String> {
    let policy=if d.domain=="unit" {"clamp"} else {"preserve"};
    let issue=pix.rgbIssue(v.rgb,1f64,policy);
    if issue!="" {return Err(issue);}
    let color=pix.bounded(v.rgb,1f64,policy);
    let gain=if d.alpha=="premultiplied" {v.a} else {1f64};
    let data=pix.components(r.scale(color,gain));
    return g.packAll(if d.alpha=="none" {data} else {data.concat([v.a])},d,"clamp");
}
fn write(frame:Frame,pixels:List<Change>)->Result<Mapped,String> {
    let d=frame.base.descriptor;
    let grid=frame.base.raster;
    let original=buffer(grid.data);
    let lanes=k.seq(grid.channels);
    var out:Buffer<f64>=Buffer.empty();
    var offset:u32=0;
    var issue:String="";
    for v in pixels {
        if !v.active {
            for c in lanes {out=out.push(original.at_or(offset+c,0f64));}
        } else {
            let codes=encode(v.pixel,d);
            if issue=="" {issue=codes.fold(fn(v)=>"",fn(e)=>e);}
            let values:List<f64>=codes.fold(fn(v)=>v,fn(e)=>[]);
            for code in values {out=out.push(code);}
        }
        offset=offset+grid.channels;
    }
    if issue!="" {return Err(issue);}
    return Ok(finish(frame,out.freeze()));
}
fn colorPixels(frame:Frame,data:List<pix.Pixel>,solid:pix.Pixel)->Result<Mapped,String> {
    let base=pix.colors(frame.base,"srgb-linear",1f64,"preserve")?;
    let changed=changes(frame,base,data,solid);
    let curve=pix.prepare("srgb-linear",frame.base.descriptor.colorSpace);
    return write(frame,changed.map(fn(v)=>transformColor(v,curve)));
}
pub fn color(source:s.Surface,base:Option<g.Image>,textures:List<g.Image>,q:s.Query,o:Color,seed:f64)->Result<Mapped,String> {
    let plan=frame(source,base,length(textures),q,o.options,seed,true)?;
    let atlas=readers(textures,true,o.options)?;
    let ink=tex.linear(o.value)?;
    return colorPixels(plan,tex.sample(atlas,plan.points),ink);
}
pub fn runScatterColor(source:s.Surface,base:Option<g.Image>,textures:List<g.Image>,selection:s.Query,o:Color,seed:f64)->Result<Mapped,String> {
    return color(source,base,textures,selection,o,seed);
}
pub fn runScatterGrayscale(source:s.Surface,base:Option<g.Image>,textures:List<g.Image>,selection:s.Query,o:Gray,seed:f64)->Result<Mapped,String> {
    return grayscale(source,base,textures,selection,o,seed);
}
