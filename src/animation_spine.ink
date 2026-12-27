module StudioAnimationSpine;
import "rig.ink" as r;
import "geometry_math.ink" as m;

// Catmull-Rom spans with linearly extrapolated endpoint neighbours.
// The shape callback may edit the dense points before arc-length sampling.
fn cat(a:f64,b:f64,c:f64,d:f64,t:f64)->f64 {
    return 0.5f64*(2f64*b+(c-a)*t+(2f64*a-5f64*b+4f64*c-d)*t*t+(3f64*b-3f64*c+d-a)*t*t*t);
}
pub fn curve(a:r.Point,b:r.Point,c:r.Point,d:r.Point,t:f64)->r.Point {
    return r.point(cat(a.x,b.x,c.x,d.x,t),cat(a.y,b.y,c.y,d.y,t),cat(a.z,b.z,c.z,d.z,t));
}
pub fn dense(ctrl:List<r.Point>)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    if length(ctrl)<2 {return [];}
    let last=length(ctrl)-1;
    for b in ctrl {
        if i<last {
            let c=ctrl.at_or(i+1,r.zero());
            let a=if i==0 {r.sub(r.scale(b,2f64),c)} else {ctrl.at_or(i-1,r.zero())};
            let d=if i+1==last {r.sub(r.scale(c,2f64),b)} else {ctrl.at_or(i+2,r.zero())};
            for j in 0..25 {
                if j!=24 || i+1==last {
                    out=out.push(curve(a,b,c,d,f64_from_u32(j)/24f64));
                }
            }
        }
        i=i+1;
    }
    return out.freeze();
}
record Centreline {c:List<r.Point>,arc:List<f64>,total:f64,step:f64,}
record Cursor {i:u32,out:Buffer<r.Point>,}
fn sample(points:List<r.Point>,arc:List<f64>,step:f64,limit:f64,state:Cursor)->Cursor {
    let target=r.min(limit,step*f64_from_u32(state.out.len()));
    let i=state.i;
    let b=arc.at_or(i+1,limit);
    if b<target {return Cursor{i:i+1,out:state.out};}
    let a=arc.at_or(i,0f64);
    let f=(target-a)/(if b==a {1f64} else {b-a});
    let p=m.lerp(points.at_or(i,r.zero()),points.at_or(i+1,r.zero()),f);
    return Cursor{i:i,out:state.out.push(p)};
}
pub fn line(points:List<r.Point>,n:u32)->Centreline {
    var arc:Buffer<f64>=Buffer.empty();
    var d:f64=0f64;
    var prev:r.Point=points.at_or(0,r.zero());
    for p in points {
        d=d+m.dist(p,prev);
        arc=arc.push(d);
        prev=p;
    }
    let lengths=arc.freeze();
    let step=d/f64_from_u32(n);
    let limit=d-1e-6f64;
    let start=Cursor{i:0,out:Buffer.empty()};
    let state=repeat_until(length(points)+n+1,start,fn(q)=>q.out.len()>n,fn(i)=>fn(q)=>sample(points,lengths,step,limit,q));
    return Centreline{c:state.out.freeze(),arc:lengths,total:d,step:step};
}
record Axes {d:r.Point,b:r.Point,}
record Frame {c:r.Point,t:r.Point,d:r.Point,b:r.Point,}
pub fn direction(a:r.Point,b:r.Point)->r.Point {return m.unit(r.sub(b,a));}
pub fn back(t:r.Point,hint:r.Point)->Axes {
    let d=m.norm(m.mad(hint,t,-r.dot(hint,t)),m.perp(t));
    return Axes{d:d,b:r.cross(t,d)};
}
pub fn segment(l:f64,step:f64,n:f64)->f64 {return m.clamp(l/step,0f64,n-1e-4f64);}
pub fn frame(a:Frame,b:Frame,f:f64)->Frame {
    let t=m.unit(m.lerp(a.t,b.t,f));
    let hint=m.lerp(a.d,b.d,f);
    let d=m.unit(m.mad(hint,t,-r.dot(hint,t)));
    return Frame{c:m.lerp(a.c,b.c,f),t:t,d:d,b:r.cross(t,d)};
}
pub fn at(f:Frame,radius:f64,angle:f64,distance:f64)->r.Point {
    let p=m.mad(f.c,f.d,m.cos(angle)*radius);
    return m.mad(m.mad(p,f.b,m.sin(angle)*radius),f.t,-distance);
}
pub fn offset(c:r.Point,d:r.Point,w:f64)->r.Point {return m.mad(c,d,-w);}
pub fn ring_count(radius:f64,res:f64)->f64 {
    let count=r.tau()*radius/res;let n:f64=floor(0f64-count);
    return r.max(5f64,-n);
}
pub fn angle(q:f64,n:f64)->f64 {return q/n*r.tau()-r.pi();}
pub fn nearest(c:List<r.Point>,radii:List<f64>,p:r.Point)->u32 {
    var best:f64=1e9f64;
    var j:u32=0;
    var i:u32=0;
    for v in c {
        let d=m.dist(p,v)/radii.at_or(i,1f64);
        if d<best {best=d;j=i;}
        i=i+1;
    }
    return j;
}

// At most one advance per input bend plus one per output link. After the
// final bend use the last non-degenerate tangent to finish the body.
record Lay {pos:r.Point,u:r.Point,i:u32,need:f64,out:Buffer<r.Point>,}
fn advance(want:List<r.Point>,step:f64,s:Lay)->Lay {
    let valid=s.i<length(want);
    let next=want.at_or(s.i,s.pos);
    let delta=r.sub(next,s.pos);
    let d=m.len(delta);
    let dir=if d>1e-6f64 && valid {m.divide(delta,d)} else {s.u};
    if d>=s.need || !valid {
        let p=m.mad(s.pos,dir,s.need);
        return Lay{pos:p,u:dir,i:s.i,need:step,out:s.out.push(p)};
    }
    return Lay{pos:next,u:dir,i:s.i+1,need:s.need-d,out:s.out};
}
pub fn lay(start:r.Point,want:List<r.Point>,step:f64)->List<r.Point> {
    let n=length(want);
    let first=Lay{pos:start,u:r.zero(),i:0,need:step,out:Buffer.empty()};
    let result=repeat_until(n+n,first,fn(s)=>s.out.len()>=n,fn(i)=>fn(s)=>advance(want,step,s));
    return result.out.freeze();
}
record Drive {a:r.Matrix,t:r.Point,}
pub fn drive(a:r.Point,b:r.Point,rest:r.Point,twist:Bool,angle:f64,squash:Bool,scale:f64)->Drive {
    let t=m.norm(r.sub(b,a),rest);
    let aim=m.aim(rest,t);
    let turned=if twist {r.multiply(aim,m.rot(rest,angle))} else {aim};
    let result=if squash {r.multiply(turned,m.stretch(rest,scale,true))} else {turned};
    return Drive{a:result,t:t};
}

// KIT.spine stations carry an orthogonal back and binormal. A shaped
// dense line can be supplied to orient before sampling by arc distance.
record Station {distance:f64,center:r.Point,tangent:r.Point,}
record Spine {path:Centreline,frames:List<Frame>,}
pub fn orient(path:Centreline,hint:fn(Station)->r.Point)->Spine {
    var out:Buffer<Frame>=Buffer.empty();
    var prev:r.Point=path.c.at_or(0,r.zero());
    var i:u32=0;
    for c in path.c {
        let t=direction(prev,path.c.at_or(i+1,c));
        let site=Station{distance:f64_from_u32(i)*path.step,center:c,tangent:t};
        let axes=back(t,hint(site));
        out=out.push(Frame{c:c,t:t,d:axes.d,b:axes.b});
        prev=c;
        i=i+1;
    }
    return Spine{path:path,frames:out.freeze()};
}
pub fn spine(ctrl:List<r.Point>,n:u32)->Result<Spine,String> {
    if length(ctrl)<2 || n==0 {return Err("A spine needs two stations and a positive segment count");}
    return Ok(orient(line(dense(ctrl),n),fn(site)=>r.identity().y));
}
pub fn frameAt(s:Spine,distance:f64)->Frame {
    let n=length(s.frames)-1;
    let q=if s.path.step>0f64 {segment(distance,s.path.step,f64_from_u32(n))} else {0f64};
    let i=m.unsigned(floor(q));
    let start=Frame{c:r.zero(),t:r.identity().y,d:r.identity().x,b:r.point(0f64,0f64,-1f64)};
    let a=s.frames.at_or(i,start);
    return frame(a,s.frames.at_or(i+1,a),q-floor(q));
}

// KIT.spine.lenAt uses one-based authored controls, not resampled
// stations. The zero index has no entry, and the far end saturates.
pub fn lenAt(s:Spine,index:u32)->Option<f64> {
    let size=length(s.path.arc);
    if index==0 || size==0 {return None;}
    let last=size-1;
    let slot=if index-1>quot_or(last,24,0) {last} else {(index-1)*24};
    return Some(s.path.arc.at_or(slot,0f64));
}

// KIT.spine
// One point on a four-control Catmull-Rom spine, without allocating a
// station array on the GPU. Each span has the same endpoint tangents
// as dense(). Integrate speed over two halves with Simpson's rule,
// then invert just the selected half. This approximates distance on
// the continuous curve; CPU line() retains the 24-chord table.
graphics {
    record SpineInterval {speed:Vec3<f32>,lengths:Vec2<f32>,}
    fn spineInterval(d:Vec3<f32>,l:Vec3<f32>,r:Vec3<f32>,ends:Vec2<f32>)->SpineInterval {
        // Cubic Hermite derivative at 1/4, 1/2 and 3/4 of the span.
        let s=Vec3<f32>(length(1.125*d+0.1875*l-0.3125*r),
            length(1.5*d-0.25*(l+r)),length(1.125*d+0.1875*r-0.3125*l));
        let halves=(ends+4.0*s.xz+Vec2<f32>(s.y))/12.0;
        return SpineInterval(s,Vec2<f32>(halves.x,halves.x+halves.y));
    }
    fn spineParameter(velocity:Vec3<f32>,distance:f32,total:f32)->f32 {
        // Integrate the quadratic interpolant through the three speeds.
        let p=velocity.x;
        let q=0.5*(4.0*velocity.y-3.0*p-velocity.z);
        let r=(2.0/3.0)*(p-2.0*velocity.y+velocity.z);
        var x=clamp(distance/max(0.000001,total),0.0,1.0);
        var i=0u;
        while i<3u {
            let error=x*(p+x*(q+x*r))-2.0*distance;
            let speed=p+x*(2.0*q+3.0*r*x);
            x=clamp(x-error/max(0.000001,speed),0.0,1.0);
            i=i+1u;
        }
        return x;
    }
    fn spineFour(a:Vec3<f32>,b:Vec3<f32>,c:Vec3<f32>,d:Vec3<f32>,u:f32)->Vec3<f32> {
        let va=b-a;
        let vb=0.5*(c-a);
        let vc=0.5*(d-b);
        let vd=d-c;
        let v=Vec4<f32>(length(va),length(vb),length(vc),length(vd));
        let first=spineInterval(va,va,vb,v.xy);
        let mid=spineInterval(c-b,vb,vc,v.yz);
        let last=spineInterval(vd,vc,vd,v.zw);
        let cut=first.lengths.y+mid.lengths.y;
        let goal=clamp(u,0.0,1.0)*(cut+last.lengths.y);
        let m=goal>first.lengths.y;
        let n=goal>cut;
        let local=goal-select(select(0.0,first.lengths.y,m),cut,n);
        let lengths=select(select(first.lengths,mid.lengths,m),last.lengths,n);
        let rates=select(select(first.speed,mid.speed,m),last.speed,n);
        let ends=select(select(v.xy,v.yz,m),v.zw,n);
        let right=local>lengths.x;
        let speeds=select(Vec3<f32>(ends.x,rates.xy),Vec3<f32>(rates.yz,ends.y),right);
        let offset=select(0.0,lengths.x,right);
        let t=spineParameter(speeds,local-offset,select(lengths.x,lengths.y,right)-offset);
        let f=0.5*t+select(0.0,0.5,right);
        let origin=select(select(a,b,m),c,n);
        let delta=select(select(va,c-b,m),vd,n);
        let l=select(select(va,vb,m),vc,n);
        let r=select(select(vb,vc,m),vd,n);
        return origin+f*((1.0-f)*(1.0-f)*l+f*((3.0-2.0*f)*delta+(f-1.0)*r));
    }
}
