module StudioGeometrySampledTrace;
import "geometry_sampled.ink" as grid;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;

// Restrict a trilinear cell to a cubic on the ray segment. Splitting at
// stationary points also finds a grazing root with identical endpoint signs.
record Cubic { a:f64,b:f64,c:f64,d:f64, }
fn coefficients(v:grid.Cell)->grid.Cell {
    let x=v.x-v.a;
    let y=v.y-v.a;
    let z=v.z-v.a;
    let xy=v.xy-v.a-x-y;
    let xz=v.xz-v.a-x-z;
    let yz=v.yz-v.a-y-z;
    return grid.Cell{a:v.a,x:x,y:y,z:z,xy:xy,xz:xz,yz:yz,xyz:v.xyz-v.a-x-y-z-xy-xz-yz};
}
fn evaluate(v:grid.Cell,p:r.Point)->f64 {
    return v.a+v.x*p.x+v.y*p.y+v.z*p.z+v.xy*p.x*p.y+v.xz*p.x*p.z+v.yz*p.y*p.z+v.xyz*p.x*p.y*p.z;
}
fn polynomial(v:grid.Cell,p:r.Point,h:r.Point)->Cubic {
    let b=v.x*h.x+v.y*h.y+v.z*h.z+v.xy*(p.x*h.y+p.y*h.x)+v.xz*(p.x*h.z+p.z*h.x)+
        v.yz*(p.y*h.z+p.z*h.y)+v.xyz*(h.x*p.y*p.z+h.y*p.x*p.z+h.z*p.x*p.y);
    let c=v.xy*h.x*h.y+v.xz*h.x*h.z+v.yz*h.y*h.z+v.xyz*(h.x*h.y*p.z+h.x*h.z*p.y+h.y*h.z*p.x);
    return Cubic{a:evaluate(v,p),b:b,c:c,d:v.xyz*h.x*h.y*h.z};
}
fn endpoints(f:Cubic,tolerance:f64)->List<f64> {
    if math.abs(f.d)<=tolerance {
        if math.abs(f.c)>tolerance {return [-f.b/(2f64*f.c),1f64];}
        return [1f64];
    }
    let discriminant=f.c*f.c-3f64*f.d*f.b;
    if discriminant<0f64 {return [1f64];}
    let q= -f.c-(if f.c<0f64 {-1f64} else {1f64})*sqrt(discriminant);
    let x=q/(3f64*f.d);
    let y=if q!=0f64 {f.b/q} else {x};
    return [math.min(x,y),math.max(x,y),1f64];
}
fn value(f:Cubic,t:f64)->f64 {return ((f.d*t+f.c)*t+f.b)*t+f.a;}
fn refine(f:Cubic,first:f64,last:f64,negative:Bool)->f64 {
    var lo:f64=first;
    var hi:f64=last;
    for i in 0..32 {
        let mid=(lo+hi)/2f64;
        if (value(f,mid)<0f64)==negative {lo=mid;} else {hi=mid;}
    }
    return (lo+hi)/2f64;
}
fn crossing(f:Cubic,a:f64,b:f64,low:f64,high:f64,tol:f64,anyHit:Bool)->f64 {
    if math.abs(low)<=tol {return a;}
    if (low<0f64)!=(high<0f64) {return if anyHit {a} else {refine(f,a,b,low<0f64)};}
    return if math.abs(high)<=tol {b} else {math.infinity()};
}
fn earliest(f:Cubic,anyHit:Bool)->f64 {
    let tol=7.105427357601002e-15f64*grid.maximum(math.abs(f.a),math.abs(f.b),math.abs(f.c),math.abs(f.d));
    var lower:f64=0f64;
    var low:f64=f.a;
    var result:f64=math.infinity();
    for upper in endpoints(f,tol) {
        if !is_finite(result) && upper>lower && upper<=1f64 {
            let high=value(f,upper);
            result=crossing(f,lower,upper,low,high,tol,anyHit);
            lower=upper;
            low=high;
        }
    }
    return result;
}

record Direction { axis:r.Point,valid:Bool, }
pub fn direction(v:r.Point)->Direction {
    let n=m.len(v);
    return Direction{axis:m.divide(v,n),valid:n>0f64&&is_finite(n)};
}
pub fn pointAt(p:r.Point,v:r.Point,t:f64)->r.Point {return m.mad(p,v,t);}
record Interval { start:f64,end:f64,valid:Bool, }
record Ray { origin:r.Point,d:r.Point,inv:r.Point,forward:r.Point,span:Interval, }
fn clip(bounds:Interval,o:f64,d:f64,lo:f64,hi:f64)->Interval {
    if d==0f64 {return Interval{..bounds,valid:bounds.valid&&o>=lo&&o<=hi};}
    let a=(lo-o)/d;
    let b=(hi-o)/d;
    let start=math.max(bounds.start,math.min(a,b));
    let end=math.min(bounds.end,math.max(a,b));
    return Interval{start:start,end:end,valid:bounds.valid&&start<=end};
}
fn positive(v:f64)->f64 {return if v>0f64 {1f64} else {0f64};}
pub fn ray(g:grid.Grid,origin:r.Point,axis:r.Point,start:f64,end:f64)->Ray {
    let initial=Interval{start:start,end:end,valid:true};
    let x=clip(initial,origin.x,axis.x,g.lo.x,g.hi.x);
    let y=clip(x,origin.y,axis.y,g.lo.y,g.hi.y);
    let z=clip(y,origin.z,axis.z,g.lo.z,g.hi.z);
    let d=grid.divide(axis,g.step);
    let inv=r.point(1f64/d.x,1f64/d.y,1f64/d.z);
    let forward=r.point(positive(d.x),positive(d.y),positive(d.z));
    return Ray{origin:grid.divide(r.sub(origin,g.lo),g.step),d:d,inv:inv,forward:forward,span:z};
}
fn time(face:f64,o:f64,d:f64,inv:f64,missing:f64)->f64 {
    if d==0f64 {return missing;}
    return if is_finite(inv) {(face-o)*inv} else {(face-o)/d};
}
fn faceTime(q:Ray,end:r.Point,missing:f64)->r.Point {
    return r.point(time(end.x,q.origin.x,q.d.x,q.inv.x,missing),time(end.y,q.origin.y,q.d.y,q.inv.y,missing),
        time(end.z,q.origin.z,q.d.z,q.inv.z,missing));
}
fn min3(p:r.Point)->f64 {return math.min(p.x,math.min(p.y,p.z));}
fn max3(p:r.Point)->f64 {return math.max(p.x,math.max(p.y,p.z));}
fn norm1(p:r.Point)->f64 {return math.abs(p.x)+math.abs(p.y)+math.abs(p.z);}
fn interior(v:grid.Cell,p:r.Point,delta:r.Point,guard:f64)->Bool {
    let a=m.mad(p,delta,0.03125f64);
    let b=m.mad(p,delta,0.96875f64);
    if math.min(min3(a),min3(b))<=guard||math.max(max3(a),max3(b))>=1f64-guard {return false;}
    let low=evaluate(v,a);
    let high=evaluate(v,b);
    let margin=(8f64*guard+1e-13f64)*(math.abs(v.a)+math.abs(v.x)+math.abs(v.y)+math.abs(v.z)+
        math.abs(v.xy)+math.abs(v.xz)+math.abs(v.yz)+math.abs(v.xyz));
    return (low< -margin&&high>margin)||(high< -margin&&low>margin);
}
pub fn hintSample(g:grid.Grid,k:u32)->u32 {
    return grid.address(grid.area(g.size),grid.coordinate(g.size,k));
}
// A cached cell may answer visibility only with a strict, interior sign
// change. Tangencies and nearest-hit queries use the full ordered walk.
pub fn witness(g:grid.Grid,q:Ray,k:u32,c:grid.Cell)->f64 {
    if grid.magnitude(c)<0f64 {return math.infinity();}
    let cell=grid.point(grid.coordinate(g.size,k));
    let near=r.sub(r.add(cell,r.point(1f64,1f64,1f64)),q.forward);
    let enter=math.max(q.span.start,max3(faceTime(q,near,-math.infinity())));
    let leave=math.min(q.span.end,min3(faceTime(q,r.add(cell,q.forward),math.infinity())));
    let width=leave-enter;
    if width<=0f64 {return math.infinity();}
    let o=q.origin;
    let guard=1e-12f64*(1f64+math.abs(o.x)+math.abs(o.y)+math.abs(o.z)+norm1(q.d)*math.max(math.abs(enter),math.abs(leave)));
    let p=r.sub(m.mad(o,q.d,enter),cell);
    return if interior(coefficients(c),p,r.scale(q.d,width),guard) {enter} else {math.infinity()};
}

record Cursor { position:r.Point,t:f64,brick:u32,cell:u32,done:Bool,hit:Bool, }
fn locate(p:f64,n:u32,d:f64)->f64 {
    return grid.restrict(if d<0f64 {ceil(p)-1f64} else {floor(p)},n-1);
}
fn cursor(g:grid.Grid,p:r.Point,t:f64)->Cursor {
    let n=grid.point(g.size);
    let valid=min3(p)>=0f64&&p.x<n.x&&p.y<n.y&&p.z<n.z;
    let i=grid.integer(p);
    return Cursor{position:p,t:t,brick:grid.address(g.bricks,grid.group(i,4)),
        cell:grid.address(g.size,i),done:!valid,hit:false};
}
pub fn begin(g:grid.Grid,q:Ray)->Cursor {
    let p=m.mad(q.origin,q.d,q.span.start);
    let start=r.point(locate(p.x,g.size.x,q.d.x),locate(p.y,g.size.y,q.d.y),locate(p.z,g.size.z,q.d.z));
    return cursor(g,start,q.span.start);
}
fn boundary(x:f64,forward:f64,n:u32,span:f64)->f64 {
    return math.min(f64_from_u32(n),floor(x/span)*span+span*forward);
}
fn faces(g:grid.Grid,q:Ray,p:r.Point,span:f64)->r.Point {
    return r.point(boundary(p.x,q.forward.x,g.size.x,span),boundary(p.y,q.forward.y,g.size.y,span),
        boundary(p.z,q.forward.z,g.size.z,span));
}
fn advanceAxis(current:f64,bound:f64,forward:f64,touch:Bool,skip:Bool,p:f64,n:u32,d:f64)->f64 {
    if touch {return bound+forward-1f64;}
    return if skip {locate(p,n,d)} else {current};
}
fn advance(g:grid.Grid,q:Ray,c:Cursor,b:r.Point,t:r.Point,next:f64,skip:Bool)->Cursor {
    if next>=q.span.end {return Cursor{..c,done:true};}
    let at=math.max(c.t,next);
    let p=m.mad(q.origin,q.d,at);
    let x=advanceAxis(c.position.x,b.x,q.forward.x,t.x==next,skip,p.x,g.size.x,q.d.x);
    let y=advanceAxis(c.position.y,b.y,q.forward.y,t.y==next,skip,p.y,g.size.y,q.d.y);
    let z=advanceAxis(c.position.z,b.z,q.forward.z,t.z==next,skip,p.z,g.size.z,q.d.z);
    return cursor(g,r.point(x,y,z),at);
}
fn intersection(q:Ray,c:Cursor,block:grid.Brick,next:f64,anyHit:Bool)->f64 {
    let index=grid.integer(r.sub(c.position,grid.point(block.start)));
    let values=grid.cell(block,index);
    if grid.magnitude(values)<0f64 {return math.infinity();}
    let p=r.sub(m.mad(q.origin,q.d,c.t),c.position);
    let width=next-c.t;
    let root=earliest(polynomial(coefficients(values),p,r.scale(q.d,width)),anyHit);
    return if is_finite(root) {c.t+width*root} else {math.infinity()};
}
fn stepCell(g:grid.Grid,q:Ray,c:Cursor,span:u32,block:grid.Brick,anyHit:Bool)->Cursor {
    let bound=faces(g,q,c.position,f64_from_u32(span));
    let t=faceTime(q,bound,math.infinity());
    let next=math.min(q.span.end,min3(t));
    if span==1&&next>=c.t {
        let hit=intersection(q,c,block,next,anyHit);
        if is_finite(hit) {return Cursor{..c,t:hit,done:true,hit:true};}
    }
    return advance(g,q,c,bound,t,next,span!=1);
}
pub fn traverse(g:grid.Grid,q:Ray,initial:Cursor,span:u32,block:grid.Brick,anyHit:Bool)->Cursor {
    return repeat_until(13,initial,fn(c)=>c.done||c.brick!=initial.brick,
        fn(i)=>fn(c)=>stepCell(g,q,c,span,block,anyHit));
}
