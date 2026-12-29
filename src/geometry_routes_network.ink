module Studio.GeometryRoutesNetwork;
import "geometry_routes.ink" as r;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "geometry_sites.ink" as sites;
import "geometry_delaunay.ink" as triangulate;
import "portcurve_paths.ink" as paths;
import "js_math.ink" as js;
import "rig.ink" as v;

// Planar triangulation selects candidates. Cost and route length both
// use world coordinates, and explicit weights can differ from length.
record Options {loops:u32,minStretch:f64,constraints:List<sites.Edge>,maxChecks:u32,}
record Mesh {
    points:List<p.UV>,triangles:List<sites.Triangle>,edges:List<sites.Edge>,constraints:List<sites.Edge>,work:sites.Work,
}
record Work {checks:u32,loops:u32,}
record Road {a:u32,b:u32,cost:f64,loop:Bool,route:r.Route,}
record Network {
    status:String,points:List<v.Point>,work:Work,edges:List<Road>,candidates:List<paths.Edge>,triangulation:Option<Mesh>,
}
pub fn defaults()->Options {return Options{loops:0,minStretch:1.25f64,constraints:[],maxChecks:3500000};}
fn valid(points:List<v.Point>,limit0:u32,maxChecks:u32)->Bool {
    return length(points)>0 && length(points)<=limit0 && maxChecks>0 && maxChecks<=30000000 &&
        foldl(points,true,fn(pt)=>fn(ok)=>ok && hull.point(pt));
}
fn prepare(points:List<v.Point>,o:Options)->Result<Mesh,String> {
    if !valid(points,6000,o.maxChecks) || o.loops>128 || !is_finite(o.minStretch) || o.minStretch<1f64 {
        return Err("A route network needs world sites, loop controls and a work budget");
    }
    let n=length(points);
    if length(o.constraints)>14000 || !foldl(o.constraints,true,fn(e)=>fn(ok)=>ok && e.a<n && e.b<n && e.a!=e.b) {
        return Err("Delaunay needs finite planar points, valid constraint indices and work limits");
    }
    let domain=sites.Domain{points:points.map(fn(pt)=>[pt.x,pt.z]),maxChecks:16000000,maxFlips:30000};
    let mesh=triangulate.delaunay(domain,o.constraints);
    if mesh.work.error!="" {return Err(mesh.work.error);}
    return Ok(Mesh{points:points.map(fn(pt)=>plan.vec(pt)),triangles:mesh.triangles,
        edges:mesh.edges,constraints:mesh.fixed,work:mesh.work});
}
fn at(points:List<v.Point>,i:u32)->v.Point {return points.at_or(i,v.zero());}
fn candidates(points:List<v.Point>,mesh:Mesh,costs:List<f64>)->Result<List<paths.Edge>,String> {
    var edges:Buffer<paths.Edge>=Buffer.empty();
    var i:u32=0;
    var ok:Bool=true;
    for e in mesh.edges {
        let weight=costs.at_or(i,js.nan());
        if weight!=js.infinity() {
            let distance=m.dist(at(points,e.a),at(points,e.b));
            ok=ok && distance>=1e-8f64 && is_finite(weight) && weight>0f64;
            edges=edges.push(paths.Edge{a:e.a,b:e.b,cost:weight});
        }
        i=i+1;
    }
    if !ok {return Err("Network edge costs must be positive or infinity");}
    return Ok(edges.freeze());
}
fn route(points:List<v.Point>,e:paths.Edge)->r.Route {
    return r.polyline([at(points,e.a),at(points,e.b)],r.upward());
}
fn road(points:List<v.Point>,e:paths.Edge,loop:Bool)->Road {
    return Road{a:e.a,b:e.b,cost:e.cost,loop:loop,route:route(points,e)};
}
fn status(code:u32)->String {return if code==0 {"ok"} else {if code==1 {"budget"} else {"unreachable"}};}
fn build(points:List<v.Point>,o:Options,mesh:Mesh,costs:List<f64>)->Result<Network,String> {
    let edges=candidates(points,mesh,costs)?;
    let n=length(points);
    let selected=paths.network(n,edges,o.loops,o.minStretch,o.maxChecks);
    let work=Work{checks:selected.checks,loops:selected.loops};
    if selected.status!=0 {
        return Ok(Network{status:status(selected.status),points:points,work:work,edges:[],candidates:[],triangulation:None});
    }
    let roads=selected.indices.map_indexed(fn(i)=>fn(id)=>road(points,edges.at_or(id,paths.blank()),i>=n-1));
    return Ok(Network{status:"ok",points:points,work:work,edges:roads,candidates:edges,triangulation:Some(mesh)});
}
pub fn weightedNetwork(points:List<v.Point>,o:Options,cost:fn(v.Point,v.Point,u32,u32)->f64)->Result<Network,String> {
    let mesh=prepare(points,o)?;
    let costs=mesh.edges.map(fn(e)=>cost(at(points,e.a),at(points,e.b),e.a,e.b));
    return build(points,o,mesh,costs);
}
pub fn network(points:List<v.Point>,o:Options)->Result<Network,String> {
    return weightedNetwork(points,o,fn(a,b,i,j)=>m.dist(a,b));
}

record Link {a:u32,b:u32,cost:Option<f64>,}
record Connection {a:u32,b:u32,cost:f64,index:u32,route:r.Route,}
record Steiner {status:String,checks:u32,nodes:List<u32>,edges:List<Connection>,cost:Option<f64>,}
pub fn link(a:u32,b:u32)->Link {return Link{a:a,b:b,cost:None};}
fn terminalsValid(terminals:List<u32>,n:u32)->Bool {
    if length(terminals)<2 || length(terminals)>256 {return false;}
    var prev:u32=n;
    var ok:Bool=true;
    for id in terminals.sort() {
        ok=ok && id<n && id!=prev;
        prev=id;
    }
    return ok;
}
fn edgesFor(points:List<v.Point>,links:List<Link>)->Result<List<paths.Edge>,String> {
    var edges:Buffer<paths.Edge>=Buffer.empty();
    var issue:String="";
    for edge in links {
        if issue=="" {
            let pair=sites.edge(edge.a,edge.b);
            if pair.a==pair.b || pair.b>=length(points) {issue="Invalid Steiner graph edge";}
            else {
                let distance=m.dist(at(points,pair.a),at(points,pair.b));
                let cost=edge.cost.fold(fn(x)=>x,fn(u)=>distance);
                if distance<1e-8f64 || !is_finite(cost) || cost<=0f64 {issue="Steiner edges need finite positive costs";}
                edges=edges.push(paths.Edge{a:pair.a,b:pair.b,cost:cost});
            }
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(edges.freeze());
}
fn connection(points:List<v.Point>,e:paths.Edge,index:u32)->Connection {
    return Connection{a:e.a,b:e.b,cost:e.cost,index:index,route:route(points,e)};
}
pub fn steiner(points:List<v.Point>,links:List<Link>,terminals:List<u32>,maxChecks:u32)->Result<Steiner,String> {
    if !valid(points,20000,maxChecks) || length(links)>200000 || !terminalsValid(terminals,length(points)) {
        return Err("Steiner paths need world sites, graph links, distinct terminal indices and a work budget");
    }
    let edges=edgesFor(points,links)?;
    let solution=paths.steiner(length(points),edges,terminals,maxChecks);
    let roads=solution.indices.map(fn(i)=>connection(points,edges.at_or(i,paths.blank()),i));
    return Ok(Steiner{status:status(solution.status),checks:solution.checks,nodes:solution.nodes,edges:roads,
        cost:if solution.status==0 {Some(solution.cost)} else {None}});
}
