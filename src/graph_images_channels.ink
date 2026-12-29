module Studio.GraphImageChannels;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;

// Numeric selectors are distinct from constant samples in route lists.
// Named images retain insertion order for all-constant packs.
enum Selector {Name(String),Index(u32),}
record Selection {name:String,channel:Selector,}
record Named {name:String,value:g.Image,}
enum Route {Input(Selection),Constant(f64),}
enum Shuffle {Lane(Selector),Constant(f64),}
record Target {
    intent:String,layout:Option<String>,precision:Option<String>,units:Option<String>,
    colorSpace:Option<String>,alpha:Option<String>,
}
pub fn target(kind:String)->Target {
    return Target{intent:kind,layout:None,precision:None,units:None,colorSpace:None,alpha:None};
}
pub fn named(name:String,image:g.Image)->Named {return Named{name:name,value:image};}
pub fn select(name:String,channel:String)->Selection {return Selection{name:name,channel:Selector.Name(channel)};}
pub fn index(name:String,i:u32)->Selection {return Selection{name:name,channel:Selector.Index(i)};}
pub fn route(name:String,channel:String)->Route {return Route.Input(select(name,channel));}
pub fn lane(name:String)->Shuffle {return Shuffle.Lane(Selector.Name(name));}

fn byName(d:g.Descriptor,key:String)->u32 {
    let n=string_byte_len(d.layout);
    if key=="alpha" && d.alpha!="none" {return n-1;}
    if string_byte_len(key)!=1 {return n;}
    var out:u32=n;
    for i in 0..4 {
        if i<n && string_byte_at(d.layout,i)==string_byte_at(key,0) {out=i;}
    }
    return out;
}
fn channel(d:g.Descriptor,key:Selector)->Result<u32,String> {
    let i=match key {Selector.Name(name)=>byName(d,name),Selector.Index(j)=>j,};
    if i>=string_byte_len(d.layout) {
        let label=match key {Selector.Name(n)=>n,Selector.Index(j)=>g.number(f64_from_u32(j)),};
        let text=string_concat("Image layout ",d.layout);
        return Err(string_concat(text,string_concat(" has no channel ",label)));
    }
    return Ok(i);
}
fn unique(names:List<String>)->Bool {
    var count:u32=0;
    for name in names {
        for other in names {if name==other {count=count+1;}}
    }
    return count==length(names);
}
fn extract(image:g.Image,s:Selection)->Result<Named,String> {
    let d=image.descriptor;
    let grid=image.raster;
    let i=channel(d,s.channel)?;
    let coverage=d.alpha!="none" && i+1==grid.channels;
    let intent=if coverage || d.intent=="mask" {"mask"} else {if d.intent=="height" {"height"} else {"data"}};
    let spec=g.Settings{..g.exact(d),intent:intent,layout:Some("r"),colorSpace:Some("none"),alpha:Some("none"),
        domain:None,units:Some(if coverage {"unitless"} else {d.units}),normalSpace:None,normalOrientation:None};
    let input=buffer(grid.data);
    let stride=grid.channels;
    var data:Buffer<f64>=Buffer.empty();
    for p in k.seq(grid.width*grid.height) {data=data.push(input.at_or(p*stride+i,0f64));}
    let raw=g.Raster{..grid,channels:1,storage:d.precision,colorSpace:None,data:data.freeze()};
    let value=g.declare(raw,spec)?;
    return Ok(named(s.name,value));
}
fn selections(channels:List<Selection>)->Bool {
    return length(channels)>=1 && length(channels)<=4 && unique(channels.map(fn(s)=>s.name));
}
pub fn split(source:g.Image,channels:List<Selection>)->Result<List<Named>,String> {
    let image=g.requireImage(source,None)?;
    if !selections(channels) {return Err("Image split needs one to four named output selectors");}
    var out:Buffer<Named>=Buffer.empty();
    var issue:String="";
    for s in channels {
        let item=extract(image,s);
        if issue=="" {issue=item.fold(fn(v)=>"",fn(e)=>e);}
        if issue=="" {out=out.push(item.fold(fn(v)=>v,fn(e)=>named("",image)));}
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}

record Assignment {input:Option<g.Image>,lane:u32,constant:f64,}
fn constant(value:f64)->Assignment {return Assignment{input:None,lane:0,constant:value};}
fn assign(images:List<Named>,s:Selection)->Result<Assignment,String> {
    var found:Option<g.Image>=None;
    for item in images {if item.name==s.name {found=Some(item.value);}}
    let source:Result<g.Image,String>=found.fold(fn(v)=>g.requireImage(v,None),fn(u)=>Err(string_concat("Unknown image packing source ",s.name)));
    let image=source?;
    let lane=channel(image.descriptor,s.channel)?;
    return Ok(Assignment{input:Some(image),lane:lane,constant:0f64});
}
fn resolve(images:List<Named>,route:Route)->Result<Assignment,String> {
    return match route {
        Route.Input(s)=>assign(images,s),
        Route.Constant(x)=>if is_finite(x) {Ok(constant(x))} else {Err("An image packing route needs a source and channel or a finite constant")},
    };
}
fn assignments(images:List<Named>,routes:List<Route>)->Result<List<Assignment>,String> {
    var items:Buffer<Assignment>=Buffer.empty();
    var issue:String="";
    for route in routes {
        let slot=resolve(images,route);
        if issue=="" {issue=slot.fold(fn(v)=>"",fn(e)=>e);}
        items=items.push(slot.fold(fn(v)=>v,fn(e)=>constant(0f64)));
    }
    if issue!="" {return Err(issue);}
    return Ok(items.freeze());
}
fn firstImage(images:List<Named>,items:List<Assignment>)->Result<g.Image,String> {
    var source:Option<g.Image>=None;
    for item in items {if source==None {source=item.input;}}
    if source==None {for image in images {if source==None {source=Some(image.value);}}}
    return source.fold(fn(v)=>g.requireImage(v,None),fn(u)=>Err("Image packing needs a source"));
}
fn aligned(a:g.Image,b:g.Image)->Bool {
    return g.aligned(a,b,false) && a.descriptor.sampling==b.descriptor.sampling && a.descriptor.tiling==b.descriptor.tiling;
}
fn routingDescriptor(first:g.Image,items:List<Assignment>,t:Target)->Result<g.Descriptor,String> {
    let d=first.descriptor;
    var mismatch:Bool=false;
    var mixedUnits:Bool=false;
    var mixedPrecision:Bool=false;
    var integral:Bool=g.maximum(d.precision)>0f64;
    for entry in items {
        let image=entry.input.fold(fn(v)=>v,fn(u)=>first);
        if !aligned(first,image) {mismatch=true;}
        if image.descriptor.units!=d.units {mixedUnits=true;}
        if image.descriptor.precision!=d.precision {mixedPrecision=true;}
        if g.floating(image.descriptor.precision) {integral=false;}
    }
    if mismatch {return Err("Image packing sources must match extent, pivot, pitch, tiling and sampling");}
    if mixedUnits && t.units==None {return Err("Image packing sources have different units. Set the intended output units explicitly.");}
    let auto=if !mixedPrecision {d.precision} else {if integral {"unorm16"} else {"float64"}};
    let spec=g.Settings{..g.settings(t.intent),layout:t.layout,precision:Some(g.get(t.precision,auto)),
        units:Some(g.get(t.units,d.units)),tiling:d.tiling,sampling:d.sampling,pixelPitchMm:d.pixelPitchMm,
        materialSeed:d.materialSeed,colorSpace:t.colorSpace,alpha:t.alpha};
    let raw=g.Raster{..first.raster,channels:length(items),colorSpace:None};
    return g.descriptor(raw,spec);
}
fn wrongColor(source:g.Image,d:g.Descriptor,lane:u32)->Bool {
    let from=source.descriptor;
    return lane<3 && from.intent=="color" && (from.colorSpace!=d.colorSpace ||
        (from.alpha=="premultiplied")!=(d.alpha=="premultiplied"));
}
fn readRoute(item:Assignment)->k.Route {
    let empty=k.Route{data:[],stride:0,index:0,scale:1f64,value:item.constant};
    return item.input.fold(fn(image)=>k.Route{data:image.raster.data,stride:image.raster.channels,
        index:item.lane,scale:g.scale(image.descriptor),value:0f64},fn(u)=>empty);
}
fn routed(grid:g.Raster,items:List<Assignment>,d:g.Descriptor)->Result<g.Image,String> {
    if d.intent=="color" {
        let wrong=items.take(3).map(fn(item)=>item.input.fold(fn(image)=>wrongColor(image,d,item.lane),fn(u)=>false));
        if foldl(wrong,false,fn(v)=>fn(any)=>v || any) {
            return Err("Color packing needs matching source color spaces and RGB association. Use image.convert before routing.");
        }
    }
    let routes=items.map(fn(item)=>readRoute(item));
    let data=g.packAll(k.route(routes,grid.width*grid.height),d,"error")?;
    let raw=g.Raster{..grid,channels:length(items),storage:d.precision,data:data};
    if !g.samples(raw,d,true) {return Err("Packed channels do not match the output alpha encoding");}
    return Ok(g.wrap(raw,d));
}
pub fn pack(images:List<Named>,routes:List<Route>,t:Target)->Result<g.Image,String> {
    if length(images)<1 || length(images)>32 || length(routes)<1 || length(routes)>4 ||
        !unique(images.map(fn(v)=>v.name)) {return Err("Image packing needs named input images and one to four routes");}
    if !g.intent(t.intent) {return Err("Invalid image packing descriptor");}
    let items=assignments(images,routes)?;
    let first=firstImage(images,items)?;
    let d=routingDescriptor(first,items,t)?;
    return routed(first.raster,items,d);
}
fn sourceRoute(s:Shuffle)->Route {
    return match s {
        Shuffle.Lane(key)=>Route.Input(Selection{name:"source",channel:key}),
        Shuffle.Constant(x)=>Route.Constant(x),
    };
}
pub fn shuffle(source:g.Image,routes:List<Shuffle>,t:Target)->Result<g.Image,String> {
    let finite=routes.map(fn(s)=>match s {Shuffle.Lane(key)=>true,Shuffle.Constant(x)=>is_finite(x),});
    if !foldl(finite,true,fn(x)=>fn(all)=>x && all) {
        return Err("An image shuffle route needs a channel selector or a finite constant");
    }
    return pack([named("source",source)],routes.map(fn(s)=>sourceRoute(s)),t);
}

enum Operand {Scalar(f64),Image(g.Image),}
record MathOptions {precision:String,outOfRange:String,}
pub fn mathOptions()->MathOptions {return MathOptions{precision:"float64",outOfRange:"error"};}
fn operationId(name:String)->u32 {
    let names=["add","subtract","multiply","divide","min","max","difference","power","greater","less","equal"];
    var index:u32=0;
    var id:u32=11;
    for s in names {if s==name {id=index;} index=index+1;}
    return id;
}
fn numeric(d:g.Descriptor)->Bool {
    return (d.intent=="data" || d.intent=="mask" || d.intent=="height") && d.alpha=="none";
}
record Right {data:List<f64>,scale:f64,broadcast:Bool,scalar:f64,}
fn mathError()->String {return "Image channel math needs aligned unassociated numeric channels. Split color or alpha first.";}
fn rightInput(a:g.Image,b:g.Image)->Result<Right,String> {
    let image=g.requireImage(b,None)?;
    let scalar=image.raster.channels==1;
    if !numeric(image.descriptor) || !aligned(a,image) || (!scalar && a.descriptor.layout!=image.descriptor.layout) {
        return Err(mathError());
    }
    return Ok(Right{data:image.raster.data,scale:g.scale(image.descriptor),broadcast:scalar,scalar:0f64});
}
fn operand(source:g.Image,b:Operand)->Result<Right,String> {
    return match b {
        Operand.Scalar(x)=>if is_finite(x) {Ok(Right{data:[],scale:1f64,broadcast:false,scalar:x})} else {Err("Expected a valid typed image")},
        Operand.Image(image)=>rightInput(source,image),
    };
}
fn mathSamples(values:List<f64>,d:g.Descriptor,policy:String)->Result<List<f64>,String> {
    var issue:String="";
    var data:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in values {
        if issue=="" {
            if !is_finite(x) {issue=string_concat("Image channel math returned a nonfinite sample at index ",g.number(f64_from_u32(i)));}
            else {issue=g.packIssue(x,d,false,policy);}
        }
        data=data.push(g.encode(x,d,false));
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(data.freeze());
}
pub fn channelMath(a:g.Image,b:Operand,operation:String,o:MathOptions)->Result<g.Image,String> {
    let source=g.requireImage(a,None)?;
    let right=operand(source,b)?;
    let id=operationId(operation);
    if id>=11 || !g.policy(o.outOfRange) {return Err("Invalid image channel math operation or range policy");}
    if !numeric(a.descriptor) {return Err(mathError());}
    let grid=source.raster;
    let d=g.retag(grid,source.descriptor,Some(o.precision))?;
    let values=k.channelOp(grid.data,right.data,grid.channels,grid.width*grid.height,right.scalar,
        id,g.scale(source.descriptor),right.scale,right.broadcast);
    let data=mathSamples(values,d,o.outOfRange)?;
    return Ok(g.wrap(g.Raster{..grid,data:data},d));
}

enum Channels {Missing,Literal(List<Selection>),Wrapped(List<Selection>),Link(String),}
fn literalChannel(key:Selector)->Bool {
    return match key {
        Selector.Name(s)=>s=="r" || s=="g" || s=="b" || s=="a" || s=="x" || s=="y" || s=="z" || s=="alpha",
        Selector.Index(i)=>i<4,
    };
}
pub fn specializeSplit(inputs:Channels,params:Channels)->Result<ports.Plan,String> {
    let binding=if inputs==Channels.Missing {params} else {inputs};
    let names:List<Selection>=match binding {
        Channels.Missing=>[],Channels.Link(id)=>[],Channels.Literal(keys)=>keys,Channels.Wrapped(keys)=>keys,
    };
    if !selections(names) || !foldl(names,true,fn(s)=>fn(ok)=>ok && literalChannel(s.channel)) {
        return Err("image.split needs literal channel selectors keyed by output name");
    }
    let args=[ports.port("source","typedImage"),ports.port("channels","record")];
    let outputs=names.map(fn(s)=>ports.port(s.name,"typedImage"));
    return Ok(ports.Plan{operation:"image.split",inputs:args,outputs:outputs});
}
pub fn runSplit(plan:ports.Plan,source:g.Image,channels:List<Selection>)->Result<List<Named>,String> {
    if plan.operation!="image.split" {return Err("Expected an image.split plan");}
    return split(source,channels);
}
fn specializeRouter(n:ports.Node,packing:Bool)->Result<ports.Plan,String> {
    let fallback=g.settings("data");
    let descriptor=if ports.input(n)==ports.Binding.Missing {fallback} else {ports.literal(n)};
    let name=if packing {"image.pack"} else {"image.shuffle"};
    let layout=g.literal(descriptor,None,name)?;
    let first=if packing {ports.port("sources","record")} else {ports.port("source","typedImage")};
    let settings=ports.Port{name:"descriptor",kind:"record",fallback:ports.Default.Descriptor(fallback)};
    return Ok(ports.plan(name,[first,ports.port("routes","array"),settings],descriptor.intent));
}
pub fn specializePack(n:ports.Node)->Result<ports.Plan,String> {return specializeRouter(n,true);}
pub fn specializeShuffle(n:ports.Node)->Result<ports.Plan,String> {return specializeRouter(n,false);}
pub fn runPack(plan:ports.Plan,sources:List<Named>,routes:List<Route>,spec:Option<Target>)->Result<g.Value,String> {
    if plan.operation!="image.pack" {return Err("Expected an image.pack plan");}
    let t=spec.fold(fn(s)=>s,fn(u)=>target("data"));
    return ports.value(pack(sources,routes,t));
}
pub fn runShuffle(plan:ports.Plan,source:g.Image,routes:List<Shuffle>,spec:Option<Target>)->Result<g.Value,String> {
    if plan.operation!="image.shuffle" {return Err("Expected an image.shuffle plan");}
    let t=spec.fold(fn(s)=>s,fn(u)=>target("data"));
    return ports.value(shuffle(source,routes,t));
}
pub fn runChannelMath(a:g.Image,b:Operand,operation:String,options:MathOptions)->Result<g.Value,String> {
    return ports.value(channelMath(a,b,operation,options));
}
