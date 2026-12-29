module Studio.GeometryRoutesMedial;
import "geometry_routes.ink" as route;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_parcels.ink" as parcels;
import "geometry_routes_strips.ink" as strip;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "geometry_sites.ink" as sites;
import "scene_mesh.ink" as mesh;
import "portcurve_transport.ink" as transport;
import "rig.ink" as v;
import "js_math.ink" as js;

record Options {spacing:f64,minRadius:f64,maxSites:u32,}
record Node {point:v.Point,radius:f64,}
record Edge {a:u32,b:u32,route:route.Route,}
record Graph {nodes:List<Node>,edges:List<Edge>,}
pub fn defaults()->Options {return Options{spacing:0.4f64,minRadius:0.08f64,maxSites:1800};}
fn valid(rings:List<List<p.UV>>,o:Options)->Bool {
    return length(rings)>0 && length(rings)<=200 && foldl(rings,true,fn(path)=>fn(ok)=>ok && hull.ring(path,3,4096)) &&
        is_finite(o.spacing) && o.spacing>1e-8f64 && is_finite(o.minRadius) && o.minRadius>=0f64 &&
        o.maxSites>=3 && o.maxSites<=6000;
}

// Sampled sites constrain triangulation. Radius queries retain the original
// segments so that subdividing a straight side cannot change its distance.
record Side {a:p.UV,d:p.UV,size:f64,}
record Border {sampled:List<List<List<f64>>>,sides:List<Side>,}
fn openRing(row:List<p.UV>)->List<p.UV> {
    let last=length(row)-1;
    return if strip.distance(p.get(row,0),p.get(row,last))<=1e-8f64 {row.take(last)} else {row};
}
record Loop {points:List<List<f64>>,sides:Buffer<Side>,total:f64,}
fn sampleLoop(row:List<p.UV>,o:Options,used:f64,prior:Buffer<Side>)->Loop {
    var sides:Buffer<Side>=prior;
    var total:f64=used;
    var points:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    for a in row {
        let b=plan.next(row,i);
        let delta=plan.sub(b,a);
        let steps=js.max(1f64,ceil(plan.size(delta)/o.spacing));
        total=total+steps;
        if total<=f64_from_u32(o.maxSites) {
            for j in p.indices(m.unsigned(steps)) {
                points=points.push(strip.coords(cv.mix(a,b,f64_from_u32(j)/steps)));
            }
            let size=m.len(route.horizontal(delta.x,delta.y));
            if size>1e-9f64 {sides=sides.push(Side{a:a,d:delta,size:size});}
        }
        i=i+1;
    }
    return Loop{points:points.freeze(),sides:sides,total:total};
}
fn border(rings:List<List<p.UV>>,o:Options)->Result<Border,String> {
    var sides:Buffer<Side>=Buffer.empty();
    var samples:Buffer<List<List<f64>>>=Buffer.empty();
    var total:f64=0f64;
    for ring in rings {
        if total<=f64_from_u32(o.maxSites) {
            let one=sampleLoop(openRing(ring),o,total,sides);
            samples=samples.push(one.points);
            total=one.total;
            sides=one.sides;
        }
    }
    if total>f64_from_u32(o.maxSites) {return Err("Medial routes exceed their site budget");}
    return Ok(Border{sampled:samples.freeze(),sides:sides.freeze()});
}
fn squareDistance(q:p.UV,side:Side)->f64 {
    let t=v.sat(plan.dot(plan.sub(q,side.a),side.d)/(side.size*side.size));
    let foot=plan.add(side.a,p.uv(side.d.x*t,side.d.y*t));
    let d=plan.sub(q,foot);
    return plan.dot(d,d);
}
fn radius(q:p.UV,sides:List<Side>)->f64 {
    return sqrt(foldl(sides,js.infinity(),fn(side)=>fn(best)=>js.min(best,squareDistance(q,side))));
}
record Domain {rings:List<List<List<f64>>>,sides:List<Side>,points:List<p.UV>,opts:Options,}
record Disk {point:p.UV,radius:f64,}
fn disk(d:Domain,t:sites.Triangle)->Option<Disk> {
    let a=p.get(d.points,t.a);
    let u=plan.sub(p.get(d.points,t.b),a);
    let w=plan.sub(p.get(d.points,t.c),a);
    let determinant=2f64*plan.cross(u,w);
    if m.abs(determinant)<=1e-16f64 {return None;}
    let uu=plan.dot(u,u);
    let ww=plan.dot(w,w);
    let q=p.uv(a.x+(uu*w.y-ww*u.y)/determinant,a.y+(ww*u.x-uu*w.x)/determinant);
    if !transport.inside(d.rings,q.x,q.y) {return None;}
    let size=radius(q,d.sides);
    return if size<d.opts.minRadius {None} else {Some(Disk{point:q,radius:size})};
}

// A link index of zero denotes an unseen edge, one an excluded center,
// and the rest a node index plus two. Shared circumcenters have one node.
record Lookup {key:p.UV,index:u32,}
record Build {points:Map<u64,List<Lookup>>,nodes:Buffer<Node>,current:u32,
    links:Map<u32,u32>,seen:Map<u32,Bool>,edges:Buffer<Edge>,issue:String,}
fn initial()->Build {
    return Build{points:Map.empty(),nodes:Buffer.empty(),current:0,links:Map.empty(),seen:Map.empty(),edges:Buffer.empty(),issue:""};
}
fn insert(choice:Option<Disk>,g:Build)->Build {
    if choice==None {return Build{..g,current:1};}
    let c=choice.fold(fn(ok)=>ok,fn(u)=>Disk{point:p.uv(0f64,0f64),radius:0f64});
    let key=parcels.quantized(c.point);
    let tag=parcels.hash(key);
    let entries=g.points.get_or(tag,[]);
    let old:u32=foldl(entries,0,fn(entry)=>fn(id)=>if entry.key==key {entry.index} else {id});
    if old>0 {return Build{..g,current:old};}
    let id=g.nodes.len()+2;
    let node=Node{point:route.horizontal(c.point.x,c.point.y),radius:c.radius};
    let added=entries.concat([Lookup{key:key,index:id}]);
    return Build{..g,current:id,points:g.points.set(tag,added),nodes:g.nodes.push(node)};
}
fn joints(a:u32,b:u32)->u32 {
    let ids=sites.edge(a,b);
    return ids.a*16384+ids.b;
}
fn clear(d:Domain,a:p.UV,b:p.UV,n:f64)->Bool {
    var ok:Bool=true;
    for i in p.indices(m.unsigned(n)).drop(1) {
        if ok {
            let q=cv.mix(a,b,f64_from_u32(i)/n);
            ok=transport.inside(d.rings,q.x,q.y);
        }
    }
    return ok;
}
fn connect(d:Domain,side:sites.Edge,g:Build)->Build {
    if g.issue!="" {return g;}
    let id=sites.id(side);
    let other=g.links.get_or(id,0);
    if other==0 {return Build{..g,links:g.links.set(id,g.current)};}
    if other==1 || g.current==1 || other==g.current {return g;}
    let a=g.current-2;
    let b=other-2;
    let key=joints(a,b);
    if g.seen.get_or(key,false) {return g;}
    let empty=Node{point:v.zero(),radius:0f64};
    let start=g.nodes.at_or(a,empty).point;
    let end=g.nodes.at_or(b,empty).point;
    let n=js.max(2f64,ceil(strip.distance(plan.vec(start),plan.vec(end))/(d.opts.spacing*0.5f64)));
    if n>10000f64 {return Build{..g,issue:"Medial paths exceed their segment budget"};}
    if !clear(d,plan.vec(start),plan.vec(end),n) {return g;}
    let path=route.polyline([start,end],route.upward());
    if path.error!=0 {return Build{..g,issue:"Route segments need distinct points and finite length"};}
    return Build{..g,seen:g.seen.set(key,true),edges:g.edges.push(Edge{a:a,b:b,route:path})};
}
record Program {domain:Domain,triangles:List<sites.Triangle>,}
fn prepare(rings:List<List<p.UV>>,o:Options)->Result<Program,String> {
    if !valid(rings,o) {return Err("Medial paths need bounded rings, sample spacing and a valid height field");}
    let coast=border(rings,o)?;
    let surface=mesh.triangulatePolygon(coast.sampled,16000000,30000)?;
    let bounds=rings.map(fn(row)=>row.map(fn(q)=>strip.coords(q)));
    let domain=Domain{rings:bounds,sides:coast.sides,points:surface.points.map(fn(row)=>strip.uv(row)),opts:o};
    return Ok(Program{domain:domain,triangles:surface.triangles});
}
fn finishTriangle(d:Domain,t:sites.Triangle,prior:u32,y:f64,g:Build)->Build {
    var next:Build=g;
    if prior<next.nodes.len() {
        if !is_finite(y) {return Build{..next,issue:"Medial path elevations must be finite"};}
        let center=next.nodes.at_or(prior,Node{point:v.zero(),radius:0f64});
        let node=Node{..center,point:route.lift(center.point,y)};
        next=Build{..next,nodes:next.nodes.set(prior,node)};
    }
    for e in sites.edges(t) {next=connect(d,e,next);}
    return next;
}
fn result(g:Build)->Result<Graph,String> {
    if g.issue!="" {return Err(g.issue);}
    return Ok(Graph{nodes:g.nodes.freeze(),edges:g.edges.freeze()});
}
pub fn medial(rings:List<List<p.UV>>,o:Options,height:fn(f64,f64)->f64)->Result<Graph,String> {
    let program=prepare(rings,o)?;
    var g:Build=initial();
    for t in program.triangles {
        if g.issue=="" {
            let n=g.nodes.len();
            g=insert(disk(program.domain,t),g);
            let center=g.nodes.at_or(n,Node{point:v.zero(),radius:0f64}).point;
            let y=if n==g.nodes.len() {0f64} else {height(center.x,center.z)};
            g=finishTriangle(program.domain,t,n,y,g);
        }
    }
    return result(g);
}
