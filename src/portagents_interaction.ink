module StudioWorldInteractions;
import "portagents_contract.ink" as c;
import "portagents_transitions.ink" as t;
import "portauthor_records.ink" as graph;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;

pub fn identifier(name:String)->Bool {return c.identifier(name,false);}
pub fn tick(n:f64)->Bool {return c.integer(n,0f64,9007199254740991f64);}
pub fn positive(n:f64)->Bool {return is_finite(n)&&n>0f64;}
pub fn fraction(n:f64)->Bool {return n>=0f64&&n<=1f64;}
pub fn health(n:f64,maximum:f64)->Bool {return n>=0f64&&n<=maximum;}
pub fn hit(state:t.Shape_hit_0,amount:f64)->t.Shape_hit_1 {return t.hit(state,amount);}
pub fn press(state:t.Shape_press_0,ticks:f64)->t.Shape_press_1 {return t.press(state,ticks);}
pub fn reset(timer:Bool,active:Bool)->Bool {return timer&&active;}
pub fn nearby(a:r.Point,b:r.Point,d:f64)->Bool {return v.dist(a,b)<=d;}
pub fn inRange(d:f64)->Bool {return d>=0f64&&d<=128f64;}
pub fn validBounds(lo:r.Point,hi:r.Point)->Bool {return lo.x<=hi.x&&lo.y<=hi.y&&lo.z<=hi.z;}
pub fn inside(p:r.Point,lo:r.Point,hi:r.Point)->Bool {return validBounds(lo,p)&&validBounds(p,hi);}
pub fn trigger(present:Bool,index:f64,size:f64)->String {
    if present==(index>=0f64)||(present&&size>=256f64) {return "";}
    return if present {"trigger-entered"} else {"trigger-left"};
}
pub fn handle(verb:String,held:Bool,owner:Bool,close:Bool)->String {
    if verb=="grab"&&!held&&close {return "handle-grabbed";}
    if verb=="release"&&owner {return "handle-released";}
    if verb=="move"&&owner&&close {return "handle-moved";}
    return "";
}
pub fn pickup(take:Bool,mode:String,authorized:Bool,located:Bool)->String {
    if !authorized||!located {return "";}
    if take&&mode=="world" {return "pickup-taken";}
    if !take&&mode=="held" {return "pickup-dropped";}
    return "";
}
pub fn socket(insert:Bool,near:Bool,empty:Bool,accepted:Bool,held:Bool)->String {
    if !near {return "";}
    if !insert&&!empty {return "socket-removed";}
    if insert&&empty&&accepted&&held {return "socket-inserted";}
    return "";
}
pub fn checkpoint(known:Bool,count:f64)->Bool {return known||count<256f64;}
pub fn orientation(a:r.Matrix)->Bool {
    let b=v.multiply(v.tr(a),a);
    return m.abs(v.det(a)-1f64)<1e-4f64&&m.abs(b.x.x-1f64)<1e-4f64&&m.abs(b.y.y-1f64)<1e-4f64&&
        m.abs(b.z.z-1f64)<1e-4f64&&m.abs(b.x.y)<1e-4f64&&m.abs(b.x.z)<1e-4f64&&m.abs(b.y.z)<1e-4f64;
}
pub fn cycle(edges:List<List<u32>>)->List<u32> {return graph.dependencies(edges).cycle;}
pub fn assembly(parts:f64,routes:f64)->Bool {return parts>0f64&&parts<=64f64&&routes<=128f64;}
pub fn identity(name:String,generation:String)->String {
    if generation=="" {return name;}
    return string_concat(string_concat(name,"@"),generation);
}
pub fn route(component:String,action:String)->String {
    return string_concat(string_concat(component,"/"),action);
}
pub fn nextJob(accepted:Bool,required:Bool)->String {
    if accepted {return "commit";}
    return if required {"abort"} else {"skip"};
}
