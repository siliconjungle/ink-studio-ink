module StudioGeometrySlices;
import "rig.ink" as r;
import "geometry_four.ink" as f;
import "geometry_polytopes.ink" as poly;
import "geometry_projection.ink" as projection;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as order;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Corner {id:u32,x:f64,y:f64,}
record Basis {origin:r.Point,u:r.Point,v:r.Point,}
record Side {id:u32,vertices:List<u32>,normal:r.Point,}
record Shape {dimension:f64,points:List<projection.Vertex>,edges:List<poly.Edge>,faces:List<Side>,error:String,}
fn empty()->Corner {return Corner{id:0,x:0f64,y:0f64};}
fn vertex(points:List<projection.Vertex>,i:u32)->projection.Vertex {
    return points.at_or(i,projection.Vertex{point:[],depth:0f64,id:0,edge:false});
}
fn corner(v:projection.Vertex,i:u32,axis:Basis)->Corner {
    let delta=r.sub(f.point(v.point),axis.origin);
    return Corner{id:i,x:r.dot(delta,axis.u),y:r.dot(delta,axis.v)};
}
fn ordered(items:List<Corner>,x:Bool)->List<Corner> {
    let keys=items.map(fn(v)=>if x {v.x} else {v.y});
    return order.order(keys).map(fn(i)=>items.at_or(i,empty()));
}
fn turn(a:Corner,b:Corner,c:Corner,eps:f64)->Bool {
    let x=b.x-a.x;
    let y=b.y-a.y;
    return x*(c.y-a.y)-y*(c.x-a.x)>eps*math.hypot(x,y);
}
record Stack {items:Buffer<Corner>,size:u32,capacity:u32,}
fn push(stack:Stack,c:Corner,eps:f64)->Stack {
    let s=repeat_until(stack.size,stack,fn(v)=>v.size<2||
        turn(v.items.at_or(v.size-2,empty()),v.items.at_or(v.size-1,empty()),c,eps),
        fn(i)=>fn(v)=>Stack{..v,size:v.size-1});
    if s.size==s.capacity {return Stack{items:s.items.push(c),size:s.size+1,capacity:s.capacity+1};}
    return Stack{..s,items:s.items.set(s.size,c),size:s.size+1};
}
fn chain(items:List<Corner>,eps:f64)->List<u32> {
    let first=Stack{items:Buffer.empty(),size:0,capacity:0};
    let end=foldl(items,first,fn(c)=>fn(s)=>push(s,c,eps));
    return end.items.freeze().take(end.size-1).map(fn(v)=>v.id);
}
fn hull(ids:List<u32>,points:List<projection.Vertex>,normal:r.Point,eps:f64)->List<u32> {
    let u=m.perp(normal);
    let axis=Basis{origin:f.point(vertex(points,ids.at_or(0,0)).point),u:u,v:r.cross(normal,u)};
    // Two stable merges follow ascending source IDs to realize the exact
    // x, y, index tie rule without introducing a rounded sort key.
    let raw=ids.sort().map(fn(i)=>corner(vertex(points,i),i,axis));
    let sorted=ordered(ordered(raw,false),true);
    let back=sorted.map_indexed(fn(i)=>fn(c)=>sorted.at_or(length(sorted)-1-i,empty()));
    return chain(sorted,eps).concat(chain(back,eps));
}

record ShapeBuilder {seen:List<List<u32>>,faces:Buffer<Side>,indices:Map<u32,u32>,edges:Buffer<poly.Edge>,
    size:u32,used:Map<u32,Bool>,}
fn start()->ShapeBuilder {
    return ShapeBuilder{seen:[],faces:Buffer.empty(),indices:Map.empty(),edges:Buffer.empty(),size:0,used:Map.empty()};
}
fn segment(a:u32,b:u32,s:ShapeBuilder)->ShapeBuilder {
    let key=if a<b {a*8192+b} else {b*8192+a};
    let id=s.indices.get_or(key,0);
    let e=poly.Edge{a:a,b:b};
    let used=s.used.set(a,true).set(b,true);
    if id>0 {
        return ShapeBuilder{seen:s.seen,faces:s.faces,indices:s.indices,edges:s.edges.set(id-1,e),size:s.size,used:used};
    }
    return ShapeBuilder{seen:s.seen,faces:s.faces,indices:s.indices.set(key,s.size+1),
        edges:s.edges.push(e),size:s.size+1,used:used};
}
fn polygon(id:u32,ids:List<u32>,points:List<projection.Vertex>,n:r.Point,eps:f64,s:ShapeBuilder)->ShapeBuilder {
    if length(ids)<3 {return s;}
    let vertices=hull(ids,points,n,eps);
    if length(vertices)<3 {return s;}
    let key=vertices.sort();
    if length(s.seen.filter(fn(item)=>poly.equal(item,key)))>0 {return s;}
    let side=Side{id:id,vertices:vertices,normal:n};
    let seed=ShapeBuilder{..s,seen:s.seen.concat([key]),faces:s.faces.push(side)};
    return repeat_until(length(vertices),seed,fn(v)=>false,fn(i)=>fn(v)=>segment(vertices.at_or(i,0),
        vertices.at_or(rem_or(i+1,length(vertices),0),0),v));
}
fn cell(view:f.View,cuts:projection.Cuts,c:poly.Cell,id:u32,eps:f64,s:ShapeBuilder)->ShapeBuilder {
    let n=f.point(f.project(view.plane,f.apply(view.turns,c.normal)));
    let size=m.len(n);
    if size<=1e-10f64 {return s;}
    let vertices=c.vertices.map(fn(i)=>cuts.vertices.at_or(i,0));
    let edges=c.edges.map(fn(i)=>cuts.edges.at_or(i,0));
    let ids=vertices.concat(edges).filter(fn(i)=>i>0).map(fn(i)=>i-1);
    return polygon(id,ids,cuts.points,r.scale(n,1f64/size),eps,s);
}
fn assemble(solid:poly.Solid,view:f.View,cuts:projection.Cuts,axes:List<List<f64>>,eps:f64)->ShapeBuilder {
    let s=start();
    if length(axes)==3 {
        var out:ShapeBuilder=s;
        var i:u32=0;
        for c in solid.cells {out=cell(view,cuts,c,i,eps,out);i=i+1;}
        return out;
    }
    let axis=poly.vertex(axes,0);
    if length(axes)==2 {
        let normal=r.cross(f.point(axis),f.point(poly.vertex(axes,1)));
        return polygon(0,p.indices(length(cuts.points)),cuts.points,normal,eps,s);
    }
    if length(axes)==1 {
        let ids=order.order(cuts.points.map(fn(q)=>r.dot(f.point(q.point),f.point(axis))));
        return segment(ids.at_or(0,0),ids.at_or(length(ids)-1,0),s);
    }
    if length(cuts.points)>0 {return ShapeBuilder{..s,used:s.used.set(0,true)};}
    return s;
}
fn remap(s:ShapeBuilder,cuts:projection.Cuts,dimension:f64)->Shape {
    let ids=s.used.keys().sort();
    var indices:Buffer<u32>=buffer_fill(length(cuts.points),0);
    var i:u32=0;
    for v in ids {
        indices=indices.set(v,i);
        i=i+1;
    }
    let slots=indices.freeze();
    let faces=s.faces.freeze().map(fn(side)=>Side{..side,vertices:side.vertices.map(fn(j)=>slots.at_or(j,0))});
    let edges=s.edges.freeze().map(fn(e)=>poly.Edge{a:slots.at_or(e.a,0),b:slots.at_or(e.b,0)});
    return Shape{dimension:dimension,points:ids.map(fn(i)=>vertex(cuts.points,i)),edges:edges,faces:faces,error:""};
}
pub fn slice(solid:poly.Solid,view:f.View,epsilon:f64,custom:Bool)->Shape {
    let eps=if custom {epsilon} else {solid.radius*1e-8f64};
    if eps<=0f64||!is_finite(eps) {
        return Shape{dimension: -1f64,points:[],edges:[],faces:[],error:"slice epsilon must be positive and finite"};
    }
    let cuts=projection.cut(solid,view,eps);
    if !cuts.valid {return Shape{dimension: -1f64,points:[],edges:[],faces:[],error:"depth needs a finite XYZW point"};}
    let axes=f.span(cuts.points.map(fn(v)=>v.point),eps);
    let dimension=if length(cuts.points)>0 {f64_from_u32(length(axes))} else {-1f64};
    return remap(assemble(solid,view,cuts,axes,eps),cuts,dimension);
}

record Triangle {face:u32,indices:List<u32>,}
pub fn triangles(faces:List<Side>)->List<Triangle> {
    var out:Buffer<Triangle>=Buffer.empty();
    var i:u32=0;
    for face in faces {
        let v=face.vertices;
        for j in p.indices(length(v)-2) {
            out=out.push(Triangle{face:i,indices:[v.at_or(0,0),v.at_or(j+1,0),v.at_or(j+2,0)]});
        }
        i=i+1;
    }
    return out.freeze();
}
