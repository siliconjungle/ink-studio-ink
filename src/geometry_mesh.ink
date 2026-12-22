module StudioGeometryMesh;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as s;

// A triangle may specify its own shading normals. Still reject degenerate
// faces in geometry space before attaching attributes or advancing a group.
record Face { emit:Bool,normal:r.Point, }
pub fn face(a:r.Point,b:r.Point,c:r.Point)->Face {
    let cross=r.cross(r.sub(b,a),r.sub(c,a));
    return Face{emit:m.len(cross)>=1e-8f64*1e-8f64,normal:m.unit(cross)};
}
pub fn quad()->List<u32> { return [0,1,2,0,2,3]; }
pub fn defaultUV()->List<List<f64>> { return [[0f64,0f64],[0f64,1f64],[1f64,1f64],[1f64,0f64]]; }
pub fn grouping(same:Bool,previous:u32,count:u32,start:u32)->Bool { return same && previous+count==start; }
record Corner { p:r.Point,n:r.Point,u:f64,v:f64, }
fn moved(t:r.Transform,inv:r.Matrix,v:Corner)->Corner {
    return Corner{..v,p:r.place(t,v.p),n:m.unit(r.apply(inv,v.n))};
}
pub fn append(t:r.Transform,corners:List<Corner>)->List<Corner> {
    let inv=r.transpose(m.inv(t.axes));
    let mirrored=m.det(t.axes)<0f64;
    return corners.map_indexed(fn(i)=>fn(v)=>moved(t,inv,
        if mirrored && rem_or(i,3,0)!=0 { corners.at_or(if rem_or(i,3,0)==1 { i+1 } else { i-1 },v) } else { v }));
}
pub fn bounds(points:List<r.Point>)->s.Box { return s.boxOf(points); }

// Weld by exact numeric equality. Hash collisions, including signed zero,
// share a bucket, and never alias vertices with different coordinates.
fn hash(value:f64)->u64 { return if value==0f64 { 0 } else { f64_bits(value) }; }
fn key(p:r.Point)->u64 {
    return ((hash(p.x)*1099511628211)^hash(p.y))*1099511628211^hash(p.z);
}
record Slot { point:r.Point,id:u32, }
record Pool {
    table:Map<u64,List<Slot>>,positions:Buffer<r.Point>,triangles:Buffer<u32>,count:u32,
}
fn intern(p:r.Point,state:Pool)->Pool {
    let k=key(p);
    let bucket=state.table.get_or(k,[]);
    let slot=foldl(bucket,state.count,fn(v)=>fn(old)=>
        if v.point.x==p.x && v.point.y==p.y && v.point.z==p.z { v.id } else { old });
    let triangles=state.triangles.push(slot);
    if slot!=state.count { return Pool{..state,triangles:triangles}; }
    return Pool{table:state.table.set(k,bucket.concat([Slot{point:p,id:slot}])),positions:state.positions.push(p),
        triangles:triangles,count:state.count+1};
}
record Indexed { positions:List<r.Point>,triangles:List<u32>, }
pub fn weld(points:List<r.Point>)->Indexed {
    let initial=Pool{table:Map.empty(),positions:Buffer.empty(),triangles:Buffer.empty(),count:0};
    let data=foldl(points,initial,fn(p)=>fn(state)=>intern(p,state));
    return Indexed{positions:data.positions.freeze(),triangles:data.triangles.freeze()};
}
record Projection { at:r.Point,weights:r.Point,score:f64, }
fn segment(p:r.Point,a:r.Point,b:r.Point,i:u32,best:Projection)->Projection {
    let v=r.sub(b,a);
    let t=r.sat(r.dot(v,r.sub(p,a))/r.dot(v,v));
    let q=m.mad(a,v,t);
    let d=m.dist(p,q);
    if d>=best.score { return best; }
    let weights=if i==0 { r.point(1f64-t,t,0f64) } else {
        if i==1 { r.point(0f64,1f64-t,t) } else { r.point(t,0f64,1f64-t) } };
    return Projection{at:q,weights:weights,score:d};
}
pub fn closest(p:r.Point,a:r.Point,b:r.Point,c:r.Point,u:r.Point,v:r.Point)->Projection {
    let dx=r.sub(p,a);
    let uu=r.dot(u,u);
    let uv=r.dot(u,v);
    let vv=r.dot(v,v);
    let pu=r.dot(u,dx);
    let pv=r.dot(v,dx);
    let det=uu*vv-uv*uv;
    let x=(pu*vv-pv*uv)/det;
    let y=(pv*uu-pu*uv)/det;
    if x>=0f64 && y>=0f64 && x+y<=1f64 {
        return Projection{at:m.mad(m.mad(a,u,x),v,y),weights:r.point(1f64-x-y,x,y),score:0f64};
    }
    let empty=Projection{at:a,weights:r.zero(),score:f64_from_bits(9218868437227405312)};
    return segment(p,c,a,2,segment(p,b,c,1,segment(p,a,b,0,empty)));
}

fn single(v:f64)->f64 { return f64_from_f32(f32_from_f64(v)); }
fn roundPoint(p:r.Point)->r.Point { return r.point(single(p.x),single(p.y),single(p.z)); }
pub fn make(values:List<f64>)->List<f64> { return values.map(fn(x)=>single(x)); }
pub fn defaultMaterial()->r.Point { return r.point(0.7f64,0.7f64,0.7f64); }
pub fn box(points:List<r.Point>)->s.Box {
    let bound=r.point(1e9f64,1e9f64,1e9f64);
    return foldl(points,s.box(bound,r.scale(bound,-1f64)),fn(p)=>fn(b)=>s.include(b,s.box(p,p)));
}
fn rotate(p:r.Point,zUp:Bool,c:f64,sine:f64)->r.Point {
    let y=if zUp { p.z } else { p.y };
    let z=if zUp { -p.y } else { p.z };
    return r.point(p.x*c+z*sine,y,-p.x*sine+z*c);
}
record Socket { p:r.Point,dir:r.Point, }
record Fitted { positions:List<r.Point>,sockets:List<Socket>, }
fn offset(p:r.Point,center:r.Point,scale:f64,at:r.Point)->r.Point {
    return r.add(r.scale(r.sub(p,center),scale),at);
}
fn longest(p:r.Point)->f64 { return r.max(p.x,r.max(p.y,p.z)); }
pub fn fit(points:List<r.Point>,sockets:List<Socket>,at:r.Point,turn:f64,zUp:Bool,size:f64,ground:Bool)->Fitted {
    let c=m.cos(turn);
    let sine=m.sin(turn);
    let rotated=points.map(fn(p)=>roundPoint(rotate(roundPoint(p),zUp,c,sine)));
    let b=box(rotated);
    let scale=if size==0f64 { 1f64 } else { size/r.max(1e-9f64,longest(r.sub(b.max,b.min))) };
    let mid=r.scale(r.add(b.min,b.max),0.5f64);
    let center=if ground { r.point(mid.x,b.min.y,mid.z) } else { mid };
    let final=rotated.map(fn(p)=>roundPoint(offset(p,center,scale,at)));
    let attachments=sockets.map(fn(v)=>Socket{p:offset(rotate(v.p,zUp,c,sine),center,scale,at),dir:rotate(v.dir,zUp,c,sine)});
    return Fitted{positions:final,sockets:attachments};
}
record Topology { use:Map<u64,u32>,edges:u32,open:u32, }
fn addEdge(state:Topology,a:u32,b:u32)->Topology {
    let lo=if a<b { a } else { b };
    let hi=if a<b { b } else { a };
    let k=word_widen_u32_to_u64(lo)*4294967296+word_widen_u32_to_u64(hi);
    let n=state.use.get_or(k,0);
    let count=if n==0 { state.edges+1 } else { state.edges };
    let odd=if n==1 { state.open-1 } else { if n<=2 { state.open+1 } else { state.open } };
    return Topology{use:state.use.set(k,n+1),edges:count,open:odd};
}
pub fn openness(indices:List<u32>)->f64 {
    var topo:Topology=Topology{use:Map.empty(),edges:0,open:0};
    var i:u32=0;
    for a in indices {
        let j=if rem_or(i,3,0)==2 { i-2 } else { i+1 };
        topo=addEdge(topo,a,indices.at_or(j,0));
        i=i+1;
    }
    if topo.edges==0 { return 1f64; }
    return f64_from_u32(topo.open)/f64_from_u32(topo.edges);
}

record Weight { start:u32,near:u32,t:f64,d:f64, }
fn weight(p:f64,origin:f64,n:u32,h:f64)->Weight {
    let x=(p-origin)/h;
    let count=f64_from_u32(n);
    let d=if x<0f64 { x } else { if x>count-1f64 { x-count+1f64 } else { 0f64 } };
    let v=m.clamp(x,0f64,count-1f64);
    let base=r.min(count-2f64,floor(v));
    return Weight{start:m.unsigned(base),near:m.unsigned(floor(v+0.5f64)),t:v-base,d:d*d};
}
record Dimensions { x:u32,y:u32,z:u32, }
record Voxel { indices:List<u32>,near:u32,weight:r.Point,outside:f64, }
pub fn voxel(p:r.Point,lo:r.Point,n:Dimensions,h:f64)->Voxel {
    let x=weight(p.x,lo.x,n.x,h);
    let y=weight(p.y,lo.y,n.y,h);
    let z=weight(p.z,lo.z,n.z,h);
    let a=x.start+n.x*(y.start+n.y*z.start);
    let b=a+n.x*n.y;
    return Voxel{indices:[a,a+1,a+n.x,a+n.x+1,b,b+1,b+n.x,b+n.x+1],near:x.near+n.x*(y.near+n.y*z.near),
        weight:r.point(x.t,y.t,z.t),outside:sqrt(x.d+y.d+z.d)*h};
}
fn row(data:List<f64>,i:u32,t:r.Point)->f64 {
    return r.mix(r.mix(data.at_or(i,0f64),data.at_or(i+1,0f64),t.x),
        r.mix(data.at_or(i+2,0f64),data.at_or(i+3,0f64),t.x),t.y);
}
pub fn sample(data:List<f64>,t:r.Point,outside:f64)->f64 {
    return r.mix(row(data,0,t),row(data,4,t),t.z)+outside;
}
fn shade(rgb:r.Point,u:f64)->r.Point {
    let f=0.36f64+0.82f64*u;
    let cool=r.max(0f64,0.62f64-u)*0.5f64;
    let warm=r.max(0f64,u-0.7f64)*0.9f64;
    return r.point(r.sat(rgb.x*f*(1f64-cool)+0.07f64*cool+(1f64-rgb.x*f)*warm*0.5f64),
        r.sat(rgb.y*f*(1f64-cool)+0.06f64*cool+(0.95f64-rgb.y*f)*warm*0.45f64),
        r.sat(rgb.z*f*(1f64-cool)+0.2f64*cool+(0.8f64-rgb.z*f)*warm*0.3f64));
}
pub fn ramp(rgb:r.Point,shades:u32)->List<r.Point> {
    return buffer_fill(shades,0).freeze().map_indexed(fn(i)=>fn(j)=>shade(rgb,
        if shades>1 { f64_from_u32(i)/f64_from_u32(shades-1) } else { 0.6f64 }));
}

// glTF keeps column-major matrices. Its TRS path deliberately accepts
// arbitrary quaternion components without normalising or losing scale.
fn component(mtx:List<f64>,i:u32)->f64 { return mtx.at_or(i,0f64); }
fn cell(a:List<f64>,b:List<f64>,i:u32)->f64 {
    let row=i & 3;
    let col=i-row;
    return component(a,row)*component(b,col)+component(a,4+row)*component(b,col+1)+
        component(a,8+row)*component(b,col+2)+component(a,12+row)*component(b,col+3);
}
pub fn mat4(a:List<f64>,b:List<f64>)->List<f64> {
    return buffer_fill(16,0).freeze().map_indexed(fn(i)=>fn(v)=>cell(a,b,i));
}
pub fn trs(t:r.Point,q:List<f64>,scale:r.Point)->List<f64> {
    let x=component(q,0);
    let y=component(q,1);
    let z=component(q,2);
    let w=component(q,3);
    return [(1f64-2f64*(y*y+z*z))*scale.x,2f64*(x*y+z*w)*scale.x,2f64*(x*z-y*w)*scale.x,0f64,
        2f64*(x*y-z*w)*scale.y,(1f64-2f64*(x*x+z*z))*scale.y,2f64*(y*z+x*w)*scale.y,0f64,
        2f64*(x*z+y*w)*scale.z,2f64*(y*z-x*w)*scale.z,(1f64-2f64*(x*x+y*y))*scale.z,0f64,t.x,t.y,t.z,1f64];
}
