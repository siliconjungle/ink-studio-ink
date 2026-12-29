module Studio.GeometryRoutesCrossings;
import "geometry_routes_tensor.ink" as tensor;
import "geometry_routes_strips.ink" as strip;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "rig.ink" as v;

// Edge indices are permanent road identifiers. Splitting a road shortens
// the original edge and appends a new edge for the remaining span.
record Edge {a:u32,b:u32,}
record Agent {node:u32,angle:f64,age:u32,}
record Graph {nodes:Buffer<v.Point>,edges:Buffer<Edge>,agents:Buffer<Agent>,checks:u32,}
fn empty()->Graph {return Graph{nodes:Buffer.empty(),edges:Buffer.empty(),agents:Buffer.empty(),checks:0};}
fn edge(a:u32,b:u32)->Edge {return Edge{a:a,b:b};}
fn agent(node:u32,angle:f64,age:u32)->Agent {return Agent{node:node,angle:angle,age:age};}
fn seed(g:Graph,point:p.UV,angle:f64,y:f64)->Graph {
    let n=g.nodes.len();
    var id:u32=n;
    for i in p.indices(n) {
        if id==n && strip.distance(point,plan.vec(g.nodes.at_or(i,v.zero())))<=1e-8f64 {id=i;}
    }
    let nodes=if id==n {g.nodes.push(tensor.world(point,y))} else {g.nodes};
    return Graph{..g,nodes:nodes,agents:g.agents.push(agent(id,angle,0))};
}
fn connect(g:Graph,a:u32,b:u32)->Graph {
    var present:Bool=false;
    for i in p.indices(g.edges.len()) {
        let e=g.edges.at_or(i,edge(0,0));
        present=present || (e.a==a && e.b==b) || (e.a==b && e.b==a);
    }
    if present {return g;}
    return Graph{..g,edges:g.edges.push(edge(a,b))};
}
fn split(g:Graph,which:u32,point:v.Point)->Graph {
    let e=g.edges.at_or(which,edge(0,0));
    let id=g.nodes.len();
    let edges=g.edges.set(which,edge(e.a,id)).push(edge(id,e.b));
    return Graph{..g,nodes:g.nodes.push(point),edges:edges};
}
record Hit {index:u32,point:p.UV,t:f64,}
record Crossing {graph:Graph,hit:Option<Hit>,}
fn collinear(a:p.UV,d:p.UV,endpoint:p.UV,index:u32,prior:Hit)->Hit {
    let t=plan.dot(plan.sub(endpoint,a),d)/plan.dot(d,d);
    if t<=1e-8f64 || t>=prior.t {return prior;}
    return Hit{index:index,point:endpoint,t:t};
}
fn compare(origin:p.UV,d:p.UV,a:p.UV,b:p.UV,index:u32,prior:Hit)->Hit {
    let e=plan.sub(b,a);
    let side=plan.sub(a,origin);
    let det=plan.cross(d,e);
    if m.abs(det)<=1e-8f64 {
        if m.abs(plan.cross(side,d))>1e-8f64 {return prior;}
        return collinear(origin,d,b,index,collinear(origin,d,a,index,prior));
    }
    let t=plan.cross(side,e)/det;
    let u=plan.cross(side,d)/det;
    if t<=1e-8f64 || t>=prior.t || u< -1e-8f64 || u>1f64+1e-8f64 {return prior;}
    return Hit{index:index,point:tensor.move(origin,d,js.min(1f64,t)),t:t};
}
fn crossing(g:Graph,from:u32,into:p.UV,maxChecks:u32)->Crossing {
    let n=g.edges.len();
    if n+g.checks>maxChecks {return Crossing{graph:Graph{..g,checks:maxChecks+1},hit:None};}
    let origin=plan.vec(g.nodes.at_or(from,v.zero()));
    let d=plan.sub(into,origin);
    var best:Hit=Hit{index:n,point:origin,t:1f64+1e-8f64};
    for i in p.indices(n) {
        let e=g.edges.at_or(i,edge(0,0));
        if e.a!=from && e.b!=from {
            let a=plan.vec(g.nodes.at_or(e.a,v.zero()));
            let b=plan.vec(g.nodes.at_or(e.b,v.zero()));
            best=compare(origin,d,a,b,i,best);
        }
    }
    let hit:Option<Hit>=if best.index==n {None} else {Some(best)};
    return Crossing{graph:Graph{..g,checks:g.checks+n},hit:hit};
}
record Nearby {graph:Graph,index:Option<u32>,point:p.UV,}
fn closest(g:Graph,q:p.UV,exclude:u32,snap:f64,maxChecks:u32)->Nearby {
    let n=g.nodes.len();
    if g.checks+n>maxChecks {return Nearby{graph:Graph{..g,checks:maxChecks+1},index:None,point:q};}
    var nearest:Option<u32>=None;
    var pt:p.UV=q;
    var gap:f64=js.max(1.6e-7f64,snap);
    for i in p.indices(n) {
        let target=plan.vec(g.nodes.at_or(i,v.zero()));
        let d=strip.distance(q,target);
        if i!=exclude && d<gap {
            nearest=Some(i);
            gap=d;
            pt=target;
        }
    }
    return Nearby{graph:Graph{..g,checks:g.checks+n},index:nearest,point:pt};
}
