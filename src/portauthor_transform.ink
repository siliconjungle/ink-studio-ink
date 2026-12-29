module StudioAuthorTransform;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_groups.ink" as g;
import "portauthor_selection.ink" as s;
import "portauthor_space.ink" as m;

// Free-standing roots use the procedural local transform. A selected
// attachment needs its owner's frame adapter and must never be moved twice.
record Root {id:String,pose:g.Pose,rotation:j.Json,scale:List<f64>,}
record Plan {graph:s.Selection,entries:List<Root>,pivot:List<f64>,error:String,}
fn xyz(value:j.Json)->List<f64> {return j.elements(value).fold(fn(items)=>items.map(fn(n)=>d.number(n)),fn(e)=>[]);}
fn vector(v:List<f64>)->Bool {return length(v)==3 && length(v.filter(fn(x)=>!is_finite(x)))==0;}
fn axis(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn matrix(r:List<f64>,scale:List<f64>)->List<f64> {
    let x=m.rot([1f64,0f64,0f64],axis(r,0));
    let y=m.rot([0f64,1f64,0f64],axis(r,1));
    let z=m.rot([0f64,0f64,1f64],axis(r,2));
    let basis=m.mul(z,m.mul(y,x));
    return basis.map_indexed(fn(i)=>fn(n)=>n*axis(scale,rem_or(i,3,0)));
}
fn local(id:String,e:j.Json)->Root {
    let t=d.get(d.get(e,"parameters"),"transform");
    let pos=if d.has(t,"position") {xyz(d.get(t,"position"))} else {[0f64,0f64,0f64]};
    let rotation=if d.has(t,"rotation") {d.get(t,"rotation")} else {j.number("0")};
    let yaw=d.number(rotation);
    let r=if is_finite(yaw) {[0f64,yaw,0f64]} else {xyz(rotation)};
    let size=if d.has(t,"scale") {d.get(t,"scale")} else {j.number("1")};
    let scalar=d.number(size);
    let scale=if is_finite(scalar) {[scalar,scalar,scalar]} else {xyz(size)};
    let ok=vector(r) && vector(scale) && length(scale.filter(fn(n)=>n> -1e-8f64 && n<1e-8f64))==0;
    let pose=g.Pose{t:pos,R:if ok {matrix(r,scale)} else {[]}};
    return Root{id:id,pose:pose,rotation:rotation,scale:scale};
}
fn problem(row:Root,e:j.Json)->String {
    if d.get(e,"parent")!=j.null() || d.get(e,"anchor")!=j.null() {return "A selected attachment needs a group transform adapter";}
    if d.has(e,"derived") {return "A generated root needs an override adapter";}
    if !vector(row.pose.t) || length(row.pose.R)!=9 || !g.invertible(row.pose.R) {return "Group roots need finite, invertible frames";}
    return "";
}
pub fn capture(source:j.Json,ids:List<String>,pivot:Option<List<f64>>)->Plan {
    let graph=s.select(source,ids);
    let entities=d.get(source,"entities");
    var error:String=graph.error;
    if error=="" && length(graph.roots)==0 {error="Select something to transform";}
    var entries:Buffer<Root>=Buffer.empty();
    for id in graph.roots {
        let e=d.get(entities,id);
        let row=local(id,e);
        if error=="" {error=problem(row,e);}
        entries=entries.push(row);
    }
    let rows=entries.freeze();
    let point=if error=="" {pivot.fold(fn(v)=>v,fn(unit)=>g.center(rows.map(fn(row)=>row.pose.t)))} else {[]};
    if error=="" && !vector(point) {error="Group pivot must be an XYZ point";}
    return Plan{graph:graph,entries:rows,pivot:point,error:error};
}
fn num(n:f64)->j.Json {return j.number(if n==0f64 {"0"} else {d.token(n)});}
fn numericArray(v:List<f64>)->j.Json {return j.array(v.map(fn(n)=>num(n)));}
fn patch(e:j.Json,row:Root,pose:g.Pose,yaw:f64)->j.Member {
    let params=d.get(e,"parameters");
    let previous=d.get(params,"transform");
    let angle=d.number(row.rotation);
    let rotation=if is_finite(angle) {num(g.yaw(angle,yaw))} else {numericArray(g.euler(pose.R,row.scale))};
    let transform=d.overlay(previous,[d.member("position",numericArray(pose.t)),d.member("rotation",rotation)]);
    let updated=d.overlay(params,[d.member("transform",transform)]);
    return d.member(row.id,d.overlay(e,[d.member("parameters",updated)]));
}
pub fn apply(doc:d.Editor,plan:Plan,translation:List<f64>,yaw:f64,label:Option<String>)->d.Editor {
    if plan.error!="" {return d.Editor{..doc,error:plan.error};}
    if !vector(translation) || !vector(plan.pivot) || !is_finite(yaw) {
        return d.Editor{..doc,error:"Group transform needs finite translation, yaw and pivot"};
    }
    let motion=g.delta(translation,yaw,plan.pivot);
    let entities=d.get(doc.current,"entities");
    var error:String="";
    var changes:Buffer<j.Member>=Buffer.empty();
    for row in plan.entries {
        let pose=g.combine(motion,row.pose);
        if error=="" && !d.has(entities,row.id) {error=string_concat("Missing group root: ",row.id);}
        if error=="" && (!vector(pose.t) || length(pose.R.filter(fn(n)=>!is_finite(n)))>0) {error="Invalid transformed pose";}
        if error=="" {changes=changes.push(patch(d.get(entities,row.id),row,pose,yaw));}
    }
    if error!="" {return d.Editor{..doc,error:error};}
    let draft=if doc.label=="" {d.begin(doc,label.fold(fn(text)=>text,fn(unit)=>"Transform group"))} else {doc};
    let edited=d.stage(draft,d.Patch{metadata:[],upserts:changes.freeze(),removed:[]});
    return if doc.label=="" {d.commit(edited)} else {edited};
}
