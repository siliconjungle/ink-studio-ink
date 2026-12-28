module Studio.SceneIntervals;
import "portscene_sdf.ink" as sdf;
import "geometry_math.ink" as m;
import "rig.ink" as r;

// par-geometry-intervals: use the existing postfix analytic field plan.
// Each primitive contributes a convex span. Endpoints, tangent contacts
// and rays travelling on a face all have sign zero.
record Ray {o:r.Point,d:r.Point,}
record Span {lo:f64,hi:f64,flat:Bool,}
fn inf()->f64 {return f64_from_bits(9218868437227405312);}
fn empty()->Span {return Span{lo:inf(),hi: -inf(),flat:true};}
fn error()->f64 {return 7.105427357601002e-15f64;}
fn slab(s:Span,o:f64,d:f64,h:f64)->Span {
    if d==0f64 {
        if m.abs(o)>h {return empty();}
        return Span{..s,flat:s.flat||m.abs(o)==h};
    }
    let a=(-h-o)/d;
    let b=(h-o)/d;
    return Span{..s,lo:r.max(s.lo,r.min(a,b)),hi:r.min(s.hi,r.max(a,b))};
}
fn box(q:Ray,h:r.Point)->Span {
    let first=Span{lo: -inf(),hi:inf(),flat:false};
    let x=slab(first,q.o.x,q.d.x,h.x);
    let y=slab(x,q.o.y,q.d.y,h.y);
    return slab(y,q.o.z,q.d.z,h.z);
}
fn radial(o:r.Point,d:r.Point,radius:f64)->Span {
    let speed=r.dot(d,d);
    let mid=if speed==0f64 {0f64} else {-r.dot(o,d)/speed};
    let p=r.add(o,r.scale(d,mid));
    let rr=radius*radius;
    let gap=rr-r.dot(p,p);
    if gap< -error()*rr {return empty();}
    if speed==0f64 {return Span{lo: -inf(),hi:inf(),flat:gap<=0f64};}
    let extent=sqrt(r.max(0f64,gap)/speed);
    return Span{lo:mid-extent,hi:mid+extent,flat:false};
}
fn merge(s:Span,p:Span)->Span {
    if p.lo>p.hi {return s;}
    return Span{lo:r.min(s.lo,p.lo),hi:r.max(s.hi,p.hi),flat:s.flat&&(p.flat||p.lo==p.hi)};
}
fn tube(q:Ray,radius:f64,h:f64,capsule:Bool)->Span {
    let axis=radial(r.point(q.o.x,0f64,q.o.z),r.point(q.d.x,0f64,q.d.z),radius);
    let body=slab(axis,q.o.y,q.d.y,h);
    if !capsule {return body;}
    let y=r.point(0f64,h,0f64);
    let a=radial(r.sub(q.o,y),q.d,radius);
    let b=radial(r.add(q.o,y),q.d,radius);
    return merge(merge(merge(empty(),body),a),b);
}
// Split the rounded box only where an axis enters or leaves the inner
// box. In each open interval the distance is radial on the active axes.
fn cut(t:f64,a:f64,b:f64)->f64 {return if t>a&&t<b {t} else {b};}
fn next(o:f64,d:f64,h:f64,a:f64,b:f64)->f64 {
    if d==0f64 {return b;}
    return r.min(cut((-h-o)/d,a,b),cut((h-o)/d,a,b));
}
fn outside(x:f64,h:f64,o:f64)->f64 {
    if x>h {return o-h;}
    return if x< -h {o+h} else {0f64};
}
fn part(q:Ray,h:r.Point,k:f64,a:f64,b:f64)->Span {
    let p=r.add(q.o,r.scale(q.d,a+(b-a)*0.5f64));
    let o=r.point(outside(p.x,h.x,q.o.x),outside(p.y,h.y,q.o.y),outside(p.z,h.z,q.o.z));
    let d=r.point(if m.abs(p.x)>h.x {q.d.x} else {0f64},if m.abs(p.y)>h.y {q.d.y} else {0f64},if m.abs(p.z)>h.z {q.d.z} else {0f64});
    let s=radial(o,d,k);
    return Span{..s,lo:r.max(a,s.lo),hi:r.min(b,s.hi)};
}
fn rounded(q:Ray,size:r.Point,k:f64)->Span {
    let limit=box(q,size);
    if k==0f64||limit.lo>limit.hi {return limit;}
    let h=r.sub(size,r.point(k,k,k));
    var a:f64=limit.lo;
    var s:Span=empty();
    for i in [0,1,2,3,4,5,6] {
        if a<limit.hi||i==0 {
            let x=next(q.o.x,q.d.x,h.x,a,limit.hi);
            let y=next(q.o.y,q.d.y,h.y,a,x);
            let b=next(q.o.z,q.d.z,h.z,a,y);
            s=merge(s,part(q,h,k,a,b));
            a=b;
        }
    }
    return s;
}
fn span(q:Ray,op:sdf.Op)->Span {
    let d=op.dimensions;
    if op.kind=="box" {return rounded(q,d,op.scale);}
    if op.kind=="sphere" {return radial(q.o,q.d,d.x);}
    return tube(q,d.x,d.y/2f64,op.kind=="capsule");
}
fn join(k:String)->Bool {return k=="union"||k=="intersection"||k=="subtract";}
fn leaf(k:String)->Bool {return k!="enter"&&k!="leave"&&k!="tag"&&!join(k);}
pub fn eligible(plan:sdf.Plan,rays:u32)->Bool {
    var count:u32=0;
    for op in plan.ops {
        if leaf(op.kind) {count=count+(if op.kind=="torus" {65} else {1});}
    }
    return count>0&&count<=64&&rays<=quot_or(84000000,2*count*count,0);
}
record Term {kind:String,s:Span,}
fn terms(plan:sdf.Plan,q:Ray)->List<Term> {
    var active:Ray=q;
    var stack:Map<u32,Ray>=Map.empty();
    var depth:u32=0;
    var out:Buffer<Term>=Buffer.empty();
    for op in plan.ops {
        if op.kind=="enter" {
            stack=stack.set(depth,active);
            depth=depth+1;
            active=Ray{o:r.apply(op.pose.axes,r.sub(active.o,op.pose.offset)),d:r.apply(op.pose.axes,active.d)};
        }
        if op.kind=="leave" {depth=depth-1;active=stack.get_or(depth,q);}
        if join(op.kind) {out=out.push(Term{kind:op.kind,s:empty()});}
        if leaf(op.kind) {out=out.push(Term{kind:"",s:span(active,op)});}
    }
    return out.freeze();
}
fn sign(s:Span,t:f64,eps:f64)->f64 {
    if s.lo>s.hi||t<s.lo-eps||t>s.hi+eps {return 1f64;}
    return if s.flat||t<=s.lo+eps||t>=s.hi-eps {0f64} else {-1f64};
}
fn boundary(items:List<Term>,t:f64)->Bool {
    let eps=error()*r.max(1f64,m.abs(t));
    var stack:Map<u32,f64>=Map.empty();
    var depth:u32=0;
    var last:f64=1f64;
    for term in items {
        if term.kind=="" {
            stack=stack.set(depth,last);
            depth=depth+1;
            last=sign(term.s,t,eps);
        } else {
            depth=depth-1;
            let a=stack.get_or(depth,1f64);
            last=if term.kind=="union" {r.min(a,last)} else {r.max(a,if term.kind=="subtract" {-last} else {last})};
        }
    }
    return last==0f64;
}
pub fn firstHit(plan:sdf.Plan,q:Ray,start:f64,end:f64)->f64 {
    let items=terms(plan,q);
    var best:f64=inf();
    for term in items {
        let s=term.s;
        if s.lo<=s.hi {
            let a=if s.flat&&s.lo<start {start} else {s.lo};
            if a<=s.hi&&a>=start&&a<=end&&a<best&&boundary(items,a) {best=a;}
            if s.hi>=start&&s.hi<=end&&s.hi<best&&boundary(items,s.hi) {best=s.hi;}
        }
    }
    return best;
}
