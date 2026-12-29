module Studio.DioramaTrace;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "geometry_spatial.ink" as spatial;
import "diorama_plan.ink" as plan;
import "diorama_geometry.ink" as geo;
import "diorama_query.ink" as query;
import "rig.ink" as r;

record Shape {index:u32,placed:Bool,body:geo.Body,options:geo.Options,material:geo.Material,}
record Stage {id:String,before:Shape,after:Shape,tool:Option<spatial.Box>,operand:Option<Shape>,}
record Trace {
    program:query.Program,solid:String,measureBounds:Bool,output:Shape,stages:List<Stage>,
    sockets:j.Json,memberBumpPhases:Option<List<Option<f64>>>,
}
fn shape(scene:plan.Scene,index:u32,placed:Bool,measure:Bool)->Shape {
    let line=plan.command(scene,index);
    let b=if placed {line.body} else {line.local};
    let body=if measure {b} else {geo.Body{..b,tight:None}};
    return Shape{index:index,placed:placed,body:body,options:line.options,material:line.material};
}
fn resolved(scene:plan.Scene,step:plan.Stage,measure:Bool)->Stage {
    let operand:Option<Shape>=step.operand.fold(fn(i)=>Some(shape(scene,i,true,measure)),fn(u)=>None);
    let tool:Option<spatial.Box>=operand.fold(fn(s)=>if s.body.tight!=None {s.body.tight} else {geo.radiusBox(s.body)},fn(u)=>None);
    return Stage{id:step.id,before:shape(scene,step.before,true,measure),after:shape(scene,step.after,true,measure),tool:tool,operand:operand};
}
pub fn stage(trace:Trace,id:String)->Option<Stage> {
    var result:Option<Stage>=None;
    for item in trace.stages {if item.id==id {result=Some(item);}}
    return result;
}
// Keep each traced shape addressable in the shared program. Only the
// outer solid's placement is omitted, matching its authored socket space.
pub fn inspect(program:query.Program,id:String,measureBounds:Bool)->Result<Trace,String> {
    let scene=program.scene;
    let found:Result<plan.Solid,String>=plan.find(scene,id).fold(fn(v)=>Ok(v),
        fn(u)=>Err(string_concat("The resolved scene is missing the sculpt solid ",id)));
    let item=found?;
    let sockets=d.get(item.source,"sockets");
    return Ok(Trace{program:program,solid:id,measureBounds:measureBounds,output:shape(scene,item.root,false,measureBounds),
        stages:item.stages.map(fn(v)=>resolved(scene,v,measureBounds)),sockets:if sockets==j.null() {j.object([])} else {sockets},
        memberBumpPhases:if measureBounds {Some(item.phases)} else {None}});
}
pub fn sculptRestTrace(spec:j.Json,solid:String,measureBounds:Bool)->Result<Trace,String> {
    let scene=plan.prepare(spec)?;
    return inspect(query.program(scene),solid,measureBounds);
}
pub fn distance(trace:Trace,s:Shape,p:r.Point)->f64 {
    return query.distance(trace.program,s.index,p,s.placed);
}
pub fn materialAt(trace:Trace,p:r.Point,n:r.Point)->query.MaterialHit {
    return query.materialAt(trace.program,trace.output.index,p,n,false);
}
