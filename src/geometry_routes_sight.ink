module Studio.GeometryRoutesSight;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_corridor.ink" as corridor;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "rig.ink" as v;
import "js_math.ink" as js;

record Work {pairs:u32,tests:u32,}
record Crossing {link:u32,from:u32,to:u32,}
record Found {status:String,points:List<v.Point>,links:List<Crossing>,work:Work,}
record Link {start:p.UV,end:p.UV,through:List<u32>,via:List<p.UV>,direction:String,}
record Options {maxVertices:u32,maxTests:u32,links:List<Link>,waypoints:List<p.UV>,}
record Domain {spacing:f64,minClearance:f64,}
pub fn defaults()->Options {return Options{maxVertices:600,maxTests:2500000,links:[],waypoints:[]};}
pub fn domain()->Domain {return Domain{spacing:0.12f64,minClearance:0f64};}
pub fn link(a:p.UV,b:p.UV,through:List<u32>)->Link {
    return Link{start:a,end:b,through:through,via:[],direction:"both"};
}
fn zero()->Work {return Work{pairs:0,tests:0};}
fn point(pt:p.UV,y:f64)->v.Point {return v.point(pt.x,y,pt.y);}
fn result(status:String,w:Work)->Found {return Found{status:status,work:w,points:[],links:[]};}
fn controls(vertices:u32,tests:u32)->Bool {
    return vertices>=2 && vertices<=3000 && tests>=1 && tests<=30000000;
}
fn valid(start:v.Point,end:v.Point,rings:List<List<p.UV>>,o:Options)->Bool {
    return hull.point(start) && hull.point(end) && m.dist(start,end)>1e-9f64 && length(rings)<=500 &&
        length(o.links)<=64 && controls(o.maxVertices,o.maxTests);
}
fn sampling(d:Domain)->Bool {
    return is_finite(d.spacing) && d.spacing>1e-9f64 && is_finite(d.minClearance) && d.minClearance>=0f64;
}
fn direction(name:String)->Bool {return name=="forward" || name=="reverse" || name=="both";}
fn through(ids:List<u32>,size:u32)->Bool {
    if length(ids)==0 || length(ids)>size {return false;}
    var seen:Buffer<Bool>=buffer_fill(size,false);
    var ok:Bool=true;
    for id in ids {
        ok=ok && !seen.at_or(id,true);
        if ok {seen=seen.set(id,true);}
    }
    return ok;
}
fn measure(x:Link,n:u32)->Result<f64,String> {
    if !direction(x.direction) || !hull.valid(x.start) || !hull.valid(x.end) || obs.near(x.start,x.end) || !through(x.through,n) {
        return Err("Visibility links need two distinct XZ points and valid obstacle indices");
    }
    if !hull.ring(x.via,0,16) {return Err("Visibility link waypoints need at most sixteen finite XZ points");}
    var prev:p.UV=x.start;
    var total:f64=0f64;
    var ok:Bool=true;
    for q in x.via.concat([x.end]) {
        let step=obs.span(prev,q);
        total=total+step;
        ok=ok && step>1e-9f64;
        prev=q;
    }
    if !ok {return Err("Visibility link waypoints must define nonzero spans");}
    return Ok(total);
}

// Only the endpoints of a tunnel join the ordinary graph. Each private
// bend retains a separate endpoint cache entry for domain sampling.
record Arc {from:u32,to:u32,index:u32,path:List<u32>,bypass:List<u32>,length:f64,}
record Network {vertices:List<p.UV>,privatePoints:List<p.UV>,arcs:List<Arc>,polygons:List<obs.Polygon>,}
fn addShape(g:Network,ring:List<p.UV>,limit0:u32)->Result<Network,String> {
    let polygon=obs.shape(ring,limit0,length(g.vertices))?;
    return Ok(Network{..g,vertices:g.vertices.concat(polygon.loop),polygons:g.polygons.concat([polygon])});
}
fn addLink(g:Network,x:Link,index:u32,start:u32,limit0:u32)->Result<Network,String> {
    let distance=measure(x,length(g.polygons))?;
    let a=length(g.vertices);
    let b=a+1;
    let offset=length(g.privatePoints);
    if b+1+offset+length(x.via)>limit0 {return Err(obs.vertexBudget());}
    let via=p.indices(length(x.via)).map(fn(i)=>start+offset+i);
    let ids=[a].concat(via).concat([b]);
    let arc=Arc{from:a,to:b,index:index,path:ids,bypass:x.through,length:distance};
    let rev=Arc{..arc,from:b,to:a,path:p.indices(length(ids)).map(fn(i)=>ids.at_or(length(ids)-1-i,0))};
    let direct=if x.direction=="reverse" {g.arcs} else {g.arcs.concat([arc])};
    let arcs=if x.direction=="forward" {direct} else {direct.concat([rev])};
    return Ok(Network{..g,vertices:g.vertices.concat([x.start,x.end]),privatePoints:g.privatePoints.concat(x.via),arcs:arcs});
}
fn reject(issue:String)->Result<Network,String> {return Err(issue);}
fn linkNetwork(initial:Network,o:Options)->Result<Network,String> {
    let start=length(initial.vertices)+length(o.links)*2;
    let first:Result<Network,String>=Ok(initial);
    var data:Result<Network,String>=first;
    var i:u32=0;
    for x in o.links {
        data=data.fold(fn(g)=>addLink(g,x,i,start,o.maxVertices),fn(err)=>reject(err));
        i=i+1;
    }
    return data;
}
fn layout(start:v.Point,end:v.Point,rings:List<List<p.UV>>,o:Options,d:Option<Domain>)->Result<Network,String> {
    if !valid(start,end,rings,o) {return Err("Visibility paths need distinct finite pins, polygons, and work limits");}
    if !d.fold(fn(x)=>sampling(x),fn(u)=>true) {return Err("A visibility domain needs an XZ clearance field and valid sampling controls");}
    if length(o.waypoints)+2>o.maxVertices {return Err(obs.vertexBudget());}
    if !hull.ring(o.waypoints,0,o.maxVertices) {return Err("Visibility waypoints need finite XZ points");}
    let pins=[plan.vec(start),plan.vec(end)].concat(o.waypoints);
    let initial:Result<Network,String>=Ok(Network{vertices:pins,polygons:[],privatePoints:[],arcs:[]});
    let data=foldl(rings,initial,fn(ring)=>fn(r)=>r.fold(fn(g)=>addShape(g,ring,o.maxVertices),fn(err)=>reject(err)));
    let shaped=data?;
    return linkNetwork(shaped,o);
}

// Profile searches enforce a forward grade. Guide repairs constrain the
// entire candidate edge to a union of capsules around the local guide.
record Rule {grade:f64,low:f64,high:f64,guide:List<p.UV>,deviation:f64,}
fn open()->Rule {return Rule{grade:0f64,low:0f64,high:0f64,guide:[],deviation:0f64};}
fn allowed(a:p.UV,b:p.UV,rule:Rule,prior:u32,limit0:u32)->obs.Hit {
    if rule.grade>0f64 {
        let pass=b.x>=a.x && b.y>=rule.low && b.y<=rule.high && a.y>=rule.low && a.y<=rule.high &&
            m.abs(b.y-a.y)<=rule.grade*(b.x-a.x)+1e-9f64;
        return obs.hit(!pass,prior);
    }
    if length(rule.guide)==0 {return obs.hit(false,prior);}
    let tests=prior+length(rule.guide);
    if tests>limit0 {return obs.hit(false,limit0+1);}
    return obs.hit(!corridor.within(a,b,rule.guide,rule.deviation),tests);
}
record Program {start:v.Point,end:v.Point,points:List<p.UV>,arcs:List<Arc>,polygons:List<obs.Polygon>,
    size:u32,rule:Rule,domain:Domain,sample:Bool,maxTests:u32,}
fn program(start:v.Point,end:v.Point,rings:List<List<p.UV>>,o:Options,d:Option<Domain>,rule:Rule)->Result<Program,String> {
    let net=layout(start,end,rings,o,d)?;
    let data=Program{start:start,end:end,points:net.vertices.concat(net.privatePoints),size:length(net.vertices),
        arcs:net.arcs,polygons:net.polygons,rule:rule,domain:d.fold(fn(x)=>x,fn(u)=>domain()),sample:d!=None,maxTests:o.maxTests};
    return Ok(data);
}
