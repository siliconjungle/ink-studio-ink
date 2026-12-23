module StudioPortfieldLoft;
import "geometry_profile.ink" as g;
import "geometry_spatial.ink" as spatial;
import "portfield_cells.ink" as c;
import "portfield_boundary.ink" as b;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;
fn vec(p:g.UV)->List<f64> {return [p.x,p.y];}
fn point(p:List<f64>)->r.Point {return r.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64));}
fn f(i:u32)->f64 {return f64_from_u32(i);}
fn mix(a:g.UV,v:g.UV,t:f64)->List<f64> {return [a.x+(v.x-a.x)*t,a.y+(v.y-a.y)*t];}
fn distance(a:g.UV,v:g.UV)->f64 {return m.hypot(v.x-a.x,v.y-a.y);}
fn steps(d:f64,step:f64)->f64 {return if step==0f64 {1f64} else {m.max(1f64,ceil(d/step))};}
record Plan {center:List<f64>,boundary:List<List<f64>>,rings:u32,cost:u32,}
fn section(a:g.UV,v:g.UV,count:f64)->List<List<f64>> {
    return g.indices(n.uint32(count)).map(fn(i)=>mix(a,v,f(i)/count));
}
fn centerStep(q:g.UV,p:g.UV,count:f64)->g.UV {return g.uv(q.x+p.x/count,q.y+p.y/count);}
pub fn plan(raw:List<List<f64>>,step:f64,budget:u32,prism:Bool)->Plan {
    let points=raw.map(fn(v)=>c.point(v));
    let center=foldl(points,g.uv(0f64,0f64),fn(p)=>fn(q)=>centerStep(q,p,f(length(points))));
    let radius=foldl(points,0f64,fn(p)=>fn(q)=>m.max(q,distance(center,p)));
    let rings=steps(radius,step);
    let sections=points.map_indexed(fn(i)=>fn(p)=>steps(distance(p,b.at(points,i+1)),step));
    let count=foldl(sections,0f64,fn(v)=>fn(q)=>v+q);
    let cost=if prism {count*(rings*2f64-1f64)} else {count*rings*4f64};
    if cost>f(budget) {return Plan{center:[],boundary:[],rings:0,cost:budget+1};}
    var boundary:Buffer<List<f64>>=Buffer.empty();
    for i in g.indices(length(points)) {
        for p in section(b.at(points,i),b.at(points,i+1),sections.at_or(i,1f64)) {
            boundary=boundary.push(p);
        }
    }
    return Plan{center:vec(center),boundary:boundary.freeze(),rings:n.uint32(rings),cost:n.uint32(cost)};
}
pub fn layer(center:List<f64>,boundary:List<List<f64>>,ring:u32,rings:u32)->List<List<f64>> {
    return boundary.map(fn(p)=>mix(c.point(center),c.point(p),f(ring)/f(rings)));
}
pub fn winding(a:List<f64>,v:List<f64>,upper:List<List<f64>>)->f64 {
    let axis=r.sub(point(v),point(a));
    let edges=upper.map(fn(p)=>r.sub(point(p),point(v)));
    var best:f64=0f64;
    for i in g.indices(length(edges)) {
        let x=edges.at_or(i,axis);
        let y=edges.at_or(rem_or(i+1,length(edges),0),axis);
        let d=r.dot(r.cross(x,y),axis);
        if m.abs(d)>m.abs(best) {best=d;}
    }
    return best;
}
record Face {ids:List<u32>,levels:List<u32>,}
fn face(a:u32,v:u32,w:u32,x:u32,y:u32,z:u32,reverse:Bool)->Face {
    if reverse {return Face{ids:[a,w,v],levels:[x,z,y]};}
    return Face{ids:[a,v,w],levels:[x,y,z]};
}
fn caps(a:u32,v:u32,w:u32,reverse:Bool,prism:Bool)->List<Face> {
    if prism {return [face(a,v,w,0,0,0,false)];}
    return [face(a,v,w,1,1,1,reverse),face(a,w,v,0,0,0,reverse)];
}
// Slots 0..count-1 are outer samples, followed by the previous ring or center.
pub fn faces(count:u32,inner:Bool,reverse:Bool,prism:Bool,wall:Bool)->List<Face> {
    var out:Buffer<Face>=Buffer.empty();
    for i in g.indices(count) {
        let j=rem_or(i+1,count,0);
        if wall {
            out=out.push(face(i,j,j,0,0,1,reverse));
            out=out.push(face(i,j,i,0,1,1,reverse));
        } else {
            let p=if inner {i+count} else {count};
            for tri in caps(p,i,j,reverse,prism) {out=out.push(tri);}
            if inner {
                for tri in caps(p,j,j+count,reverse,prism) {out=out.push(tri);}
            }
        }
    }
    return out.freeze();
}
pub fn exterior(a:u32,v:u32,count:u32)->Bool {
    return a<count && v<count && (rem_or(a+1,count,0)==v || rem_or(v+1,count,0)==a);
}
pub fn bounds(points:List<List<f64>>)->spatial.Box {
    let first=point(points.at_or(0,[]));
    return foldl(points,spatial.box(first,first),fn(p)=>fn(q)=>spatial.include(q,spatial.box(point(p),point(p))));
}
