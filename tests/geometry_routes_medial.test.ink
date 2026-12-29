module Studio.GeometryRoutesMedialTests;
import "../src/geometry_routes_medial.ink" as t;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_sites.ink" as s;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn box(x:f64,z:f64,u:f64,w:f64)->List<p.UV> {
    return [p.uv(x,z),p.uv(u,z),p.uv(u,w),p.uv(x,w)];
}
fn rings()->List<List<p.UV>> {
    return [box(0f64,0f64,8f64,5f64),box(2.9f64,1.7f64,5.1f64,3.4f64)];
}
fn unwrap(r0:Result<t.Graph,String>)->t.Graph {
    return r0.fold(fn(data)=>data,fn(err)=>t.Graph{nodes:[],edges:[]});
}
fn links(g:t.Graph)->List<s.Edge> {return g.edges.map(fn(e)=>s.directed(e.a,e.b));}
fn interior(pt:v.Point)->Bool {
    return pt.x>0f64 && pt.x<8f64 && pt.z>0f64 && pt.z<5f64 &&
        (pt.x<=2.9f64 || pt.x>=5.1f64 || pt.z<=1.7f64 || pt.z>=3.4f64);
}
fn pathClear(e:t.Edge)->Bool {
    return foldl(p.indices(16),true,fn(i)=>fn(ok)=>ok && interior(r.sample(e.route,f64_from_u32(i)/15f64).point));
}
fn clearance(nodes:List<t.Node>)->Bool {
    let radii=nodes.map(fn(n)=>n.radius);
    let low=foldl(radii,js.infinity(),fn(x)=>fn(a)=>js.min(x,a));
    let high=foldl(radii,0f64,fn(x)=>fn(a)=>js.max(x,a));
    let sum=foldl(radii,0f64,fn(x)=>fn(a)=>x+a);
    return low>=0.2f64 && high>0.65f64 && m.abs(low-0.5698224852070997f64)<1e-10f64 &&
        m.abs(high-1.4547588005215126f64)<1e-10f64 && m.abs(sum-89.72349828846828f64)<1e-9f64;
}
fn test_hole()->Bool {
    let o=t.Options{..t.defaults(),minRadius:0.2f64};
    let graph=unwrap(t.medial(rings(),o,fn(x,z)=>0f64));
    let total=foldl(graph.edges,0f64,fn(e)=>fn(sum)=>sum+e.route.length);
    let first=[s.directed(1,0),s.directed(2,1),s.directed(5,3),s.directed(6,5),s.directed(7,6)];
    return length(graph.edges)>20 && length(graph.edges)==84 && length(graph.nodes)==84 && clearance(graph.nodes) &&
        links(graph).take(5)==first && m.abs(total-20.055331024184884f64)<1e-9f64 &&
        foldl(graph.edges,true,fn(e)=>fn(ok)=>ok && pathClear(e));
}
fn rectangle()->List<p.UV> {return box(0f64,0f64,4f64,3f64);}
fn test_lifted()->Bool {
    let o=t.Options{..t.defaults(),spacing:1f64,maxSites:14};
    let graph=unwrap(t.medial([rectangle()],o,fn(x,z)=>x-z));
    let first=[s.directed(1,0),s.directed(1,2),s.directed(3,1),s.directed(3,4),s.directed(3,5)];
    let spans=graph.edges.map(fn(e)=>e.route.length);
    return graph.nodes.map(fn(n)=>n.point.y)==[0f64,0f64,-2f64,1f64,1f64,3f64] && links(graph)==first &&
        graph.nodes.map(fn(n)=>n.radius)==[0.5f64,1.5f64,0.5f64,1.5f64,0.5f64,0.5f64] &&
        m.abs(spans.at_or(1,0f64)-sqrt(6f64))<1e-12f64 && m.abs(spans.at_or(2,0f64)-sqrt(2f64))<1e-12f64;
}
fn test_shared_center()->Bool {
    let square=box(0f64,0f64,2f64,2f64);
    let o=t.Options{..t.defaults(),spacing:2f64,minRadius:1f64};
    let graph=unwrap(t.medial([square],o,fn(x,z)=>0f64));
    let rejected=t.medial([square],t.Options{..o,minRadius:1.00001f64},fn(x,z)=>js.nan());
    return graph.nodes==[t.Node{point:v.point(1f64,0f64,1f64),radius:1f64}] && graph.edges==[] &&
        rejected==Ok(t.Graph{nodes:[],edges:[]});
}
fn test_closure()->Bool {
    let o=t.Options{..t.defaults(),spacing:2.5f64,minRadius:1f64,maxSites:8};
    let ring=rectangle().concat([p.uv(0f64,0f64)]);
    let graph=unwrap(t.medial([ring],o,fn(x,z)=>0f64));
    return links(graph)==[s.directed(1,0)] && graph.nodes.map(fn(n)=>n.radius)==[1.5f64,1.5f64] &&
        graph.nodes.map(fn(n)=>n.point.x)==[1.5625f64,2.4375f64] && graph.edges.map(fn(e)=>e.route.length)==[0.875f64];
}
fn test_limits()->Bool {
    let o=t.Options{..t.defaults(),spacing:1f64,maxSites:13};
    let budget=t.medial([rectangle()],o,fn(x,z)=>0f64);
    let height=t.medial([rectangle()],t.Options{..o,maxSites:14},fn(x,z)=>js.nan());
    return budget==Err("Medial routes exceed their site budget") && height==Err("Medial path elevations must be finite");
}
fn invalid(rows:List<List<p.UV>>,o:t.Options)->Bool {
    return t.medial(rows,o,fn(x,z)=>0f64)==Err("Medial paths need bounded rings, sample spacing and a valid height field");
}
fn test_invalid()->Bool {
    let o=t.defaults();
    return invalid([],o) && invalid([rectangle().take(2)],o) && invalid(rings(),t.Options{..o,spacing:1e-8f64}) &&
        invalid(rings(),t.Options{..o,maxSites:6001}) && invalid(rings(),t.Options{..o,minRadius: -1f64}) &&
        invalid([box(0f64,0f64,1e7f64,2f64)],o);
}
