module StudioGeometryQuadrics;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_vectors.ink" as vectors;
import "js_math.ink" as math;

// Symmetric homogeneous 4x4 form, stored as its ten upper-triangle entries.
record Node {point:r.Point,q:List<f64>,mass:f64,faces:List<u32>,version:u32,parent:u32,locked:Bool,
    uv:List<f64>,group:u32,}
record Face {ids:List<u32>,normal:r.Point,uv:List<List<f64>>,alive:Bool,}
record Pair {a:u32,b:u32,av:u32,bv:u32,error:f64,point:r.Point,}
record Minimum {point:r.Point,error:f64,}
fn missing()->Node {
    return Node{point:r.zero(),q:[0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64],
        mass:0f64,faces:[],version:0,parent:0,locked:false,uv:[],group:0};
}
fn blank()->Face {return Face{ids:[],normal:r.zero(),uv:[],alive:false};}
fn emptyPair()->Pair {return Pair{a:0,b:0,av:0,bv:0,error:0f64,point:r.zero()};}
fn normal(a:r.Point,b:r.Point,c:r.Point)->r.Point {return r.cross(r.sub(b,a),r.sub(c,a));}
fn support(n:r.Point,a:r.Point,area:f64)->List<f64> {
    let d= -r.dot(n,a);
    let x=n.x;
    let y=n.y;
    let z=n.z;
    return [x*x,x*y,x*z,x*d,y*y,y*z,y*d,z*z,z*d,d*d].map(fn(v)=>v*area);
}
fn combine(a:List<f64>,b:List<f64>)->List<f64> {return a.map_indexed(fn(i)=>fn(v)=>v+b.at_or(i,0f64));}
fn quadratic(q:List<f64>,p:r.Point)->f64 {
    let x=p.x;
    let y=p.y;
    let z=p.z;
    let square=q.at_or(0,0f64)*x*x+q.at_or(4,0f64)*y*y+q.at_or(7,0f64)*z*z+q.at_or(9,0f64);
    let cross=q.at_or(1,0f64)*x*y+q.at_or(2,0f64)*x*z+q.at_or(5,0f64)*y*z;
    return square+2f64*(cross+q.at_or(3,0f64)*x+q.at_or(6,0f64)*y+q.at_or(8,0f64)*z);
}
fn stationary(q:List<f64>,mid:r.Point,limit:f64)->List<r.Point> {
    let a=q.at_or(0,0f64);
    let b=q.at_or(1,0f64);
    let c=q.at_or(2,0f64);
    let u=q.at_or(3,0f64);
    let d=q.at_or(4,0f64);
    let e=q.at_or(5,0f64);
    let v=q.at_or(6,0f64);
    let f=q.at_or(7,0f64);
    let w=q.at_or(8,0f64);
    let aa=d*f-e*e;
    let bb=c*e-b*f;
    let cc=b*e-c*d;
    let dd=a*f-c*c;
    let ee=b*c-a*e;
    let ff=a*d-b*b;
    let det=a*aa+b*bb+c*cc;
    let scale=math.max(a,math.max(d,f));
    if m.abs(det)<=1e-10f64*math.pow(scale,3f64) {return [];}
    let p=r.point(-(aa*u+bb*v+cc*w)/det,-(bb*u+dd*v+ee*w)/det,-(cc*u+ee*v+ff*w)/det);
    if is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z)&&m.dist(p,mid)<=limit {return [p];}
    return [];
}
fn choosePosition(a:Node,b:Node)->Minimum {
    let q=combine(a.q,b.q);
    let mid=r.scale(r.add(a.point,b.point),0.5f64);
    let radius=math.max(1e-9f64,m.dist(a.point,b.point)*2f64);
    let options=[a.point,b.point,mid].concat(stationary(q,mid,radius));
    var best:Minimum=Minimum{point:a.point,error:f64_from_bits(9218868437227405312)};
    for p in options {
        let error=math.max(0f64,quadratic(q,p))/(a.mass+b.mass);
        if error<best.error {best=Minimum{point:p,error:error};}
    }
    return best;
}
pub fn pair(i:u32,j:u32,a:Node,b:Node)->Pair {
    let best=choosePosition(a,b);
    return Pair{a:i,b:j,av:a.version,bv:b.version,error:best.error,point:best.point};
}
fn interpolate(a:Node,b:Node,q:r.Point)->List<f64> {
    if length(a.uv)==0||length(b.uv)==0 {return [];}
    let edge=r.sub(b.point,a.point);
    let dd=r.dot(edge,edge);
    let t=if dd>0f64 {m.clamp(r.dot(r.sub(q,a.point),edge)/dd,0f64,1f64)} else {0f64};
    return a.uv.map_indexed(fn(i)=>fn(x)=>x+(b.uv.at_or(i,0f64)-x)*t);
}
fn area(uv:List<List<f64>>)->f64 {return vectors.uvArea(uv.at_or(0,[]),uv.at_or(1,[]),uv.at_or(2,[]));}
fn same(a:List<f64>,b:List<f64>)->Bool {return vectors.uvEqual(a,b);}
fn changed(old:List<List<f64>>,newUV:List<List<f64>>)->Bool {
    if length(old)==0 {return false;}
    let before=area(old);
    let after=area(newUV);
    return (if before<0f64 {-after} else {after})<=1e-15f64;
}

// The heap owns only the position and revision of each candidate. On
// acceptance its quadric is recovered from the two still-current nodes.
record Heap {items:Buffer<Pair>,size:u32,capacity:u32,}
record Cursor {items:Buffer<Pair>,i:u32,stop:Bool,}
fn heap()->Heap {return Heap{items:Buffer.empty(),size:0,capacity:0};}
fn prior(a:Pair,b:Pair)->Bool {
    return a.error<b.error||(a.error==b.error&&(a.a<b.a||(a.a==b.a&&a.b<b.b)));
}
fn up(old:Cursor,x:Pair)->Cursor {
    let parent=quot_or(old.i-1,2,0);
    let p=old.items.at_or(parent,emptyPair());
    if !prior(x,p) {return Cursor{..old,stop:true};}
    return Cursor{items:old.items.set(old.i,p),i:parent,stop:false};
}
fn push(h:Heap,x:Pair)->Heap {
    let grow=h.size==h.capacity;
    let start=Cursor{items:if grow {h.items.push(x)} else {h.items},i:h.size,stop:false};
    let end=repeat_until(32,start,fn(c)=>c.i==0||c.stop,fn(i)=>fn(c)=>up(c,x));
    return Heap{items:end.items.set(end.i,x),size:h.size+1,capacity:if grow {h.capacity+1} else {h.capacity}};
}
fn down(old:Cursor,x:Pair,size:u32)->Cursor {
    let a=old.i*2+1;
    if a>=size {return Cursor{..old,stop:true};}
    let l=old.items.at_or(a,emptyPair());
    let rightChild=old.items.at_or(a+1,emptyPair());
    let right=a+1<size&&prior(rightChild,l);
    let child=if right {rightChild} else {l};
    if !prior(child,x) {return Cursor{..old,stop:true};}
    return Cursor{items:old.items.set(old.i,child),i:if right {a+1} else {a},stop:false};
}
fn pop(h:Heap)->Heap {
    let n=h.size-1;
    let last=h.items.at_or(n,emptyPair());
    let start=Cursor{items:h.items,i:0,stop:false};
    let end=repeat_until(32,start,fn(c)=>c.stop,fn(i)=>fn(c)=>down(c,last,n));
    return Heap{items:end.items.set(end.i,last),size:n,capacity:h.capacity};
}
