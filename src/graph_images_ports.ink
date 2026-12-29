module Studio.GraphImagePorts;
import "graph_images.ink" as g;

// Specializers resolve literal binding sites. A link is dynamic even if
// graph inputs happen to contain a descriptor during a particular run.
enum Binding {Missing,Literal(g.Settings),Wrapped(g.Settings),Link(String),}
record Node {inputs:Binding,params:Binding,}
enum Default {Required,Text(String),Flag(Bool),Descriptor(g.Settings),}
record Port {name:String,kind:String,fallback:Default,}
record Plan {operation:String,inputs:List<Port>,outputs:List<Port>,}
record RasterValue {value:g.Raster,}
record InspectionValue {value:g.Inspection,}

pub fn node(s:g.Settings)->Node {return Node{inputs:Binding.Literal(s),params:Binding.Missing};}
fn input(n:Node)->Binding {return if n.inputs==Binding.Missing {n.params} else {n.inputs};}
fn literal(n:Node)->g.Settings {
    return match input(n) {
        Binding.Literal(s)=>s,
        Binding.Wrapped(s)=>s,
        Binding.Missing=>g.settings(""),
        Binding.Link(link)=>g.settings(""),
    };
}
fn port(name:String,kind:String)->Port {return Port{name:name,kind:kind,fallback:Default.Required};}
fn typedOutput(kind:String)->String {
    if kind=="color" || kind=="normal" || kind=="height" {return string_concat(kind,"Image");}
    return "typedImage";
}
fn plan(op:String,inputs:List<Port>,kind:String)->Plan {
    return Plan{operation:op,inputs:inputs,outputs:[port("value",typedOutput(kind))]};
}
fn value(result:Result<g.Image,String>)->Result<g.Value,String> {
    let image=result?;
    return Ok(g.Value{value:image});
}

pub fn specializeDeclare(n:Node)->Result<Plan,String> {
    let kind=literal(n).intent;
    if !g.intent(kind) {return Err("image.declare needs a literal descriptor with an image intent");}
    let source=if kind=="height" {"scalarRaster"} else {"raster"};
    return Ok(plan("image.declare",[port("source",source),port("descriptor","record")],kind));
}
pub fn runDeclare(p:Plan,source:g.Raster,descriptor:g.Settings)->Result<g.Value,String> {
    if p.operation!="image.declare" {return Err("Expected an image.declare plan");}
    return value(g.declare(source,descriptor));
}
pub fn specializeUniform(n:Node)->Result<Plan,String> {
    let s=literal(n);
    let layout=g.literal(s,None,"image.uniform")?;
    let kind=if layout=="r" {"number"} else {if string_byte_len(layout)==3 {"vec3"} else {"array<number>"}};
    let inputs=[port("value",kind),port("width","pixelCount"),port("height","pixelCount"),port("descriptor","record")];
    return Ok(plan("image.uniform",inputs,s.intent));
}
pub fn runUniform(p:Plan,samples:List<f64>,width:u32,height:u32,descriptor:g.Settings)->Result<g.Value,String> {
    if p.operation!="image.uniform" {return Err("Expected an image.uniform plan");}
    return value(g.uniform(samples,width,height,descriptor));
}
pub fn runInspect(source:g.Image)->Result<InspectionValue,String> {
    let info=g.inspect(source)?;
    return Ok(InspectionValue{value:info});
}
pub fn runToRaster(source:g.Image)->Result<RasterValue,String> {
    let raw=g.toRaster(source)?;
    return Ok(RasterValue{value:raw});
}
pub fn runResize(source:g.Image,width:u32,height:u32)->Result<g.Value,String> {
    return value(g.resize(source,width,height));
}
