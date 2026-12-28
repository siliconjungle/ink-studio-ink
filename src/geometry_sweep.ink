module Studio.GeometrySweep;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as p;
import "geometry_curve.ink" as curve;
import "js_math.ink" as m;
import "portscene_services.ink" as section;
import "portscene_raised.ink" as shape;

// kp-curve. The sculpt field mixes rolled endpoint frames, whereas
// surface sampling transports first and then applies the roll.
record Size {w:f64,h:f64,}
record Axes {n:r.Point,b:r.Point,t:f64,}
record Span {a:curve.Frame,b:curve.Frame,lo:f64,hi:f64,delta:r.Point,square:f64,start:Axes,end:Axes,}
record Path {
    center:r.Point,radius:f64,closed:Bool,total:f64,spans:List<Span>,
    table:List<Size>,profile:section.SweepProfile,slope:f64,twist:f64,
}
pub fn defaults()->section.SweepProfile {
    return section.SweepProfile{shape:"flat",w:0.1f64,h:0.02f64,fold:0f64,cup:0f64,round:0.3f64};
}
pub fn leaf(wide:f64,base:f64,t:f64)->f64 {
    return wide*m.pow(m.sin(3.141592653589793f64*m.min(1f64,t*0.92f64+0.04f64)),0.75f64)*(1f64-0.35f64*t)+base*(1f64-t);
}
fn size(table:List<Size>,t:f64)->Size {
    let q=g.clamp(t*64f64,0f64,64f64);
    let i=g.unsigned(m.min(63f64,floor(q)));
    let f=q-f64_from_u32(i);
    let a=table.at_or(i,Size{w:0f64,h:0f64});
    let b=table.at_or(i+1,a);
    return Size{w:a.w+(b.w-a.w)*f,h:a.h+(b.h-a.h)*f};
}
fn divisor(n:f64)->f64 {return if n==0f64 {1f64} else {n};}
fn unit(v:r.Point)->r.Point {
    let d=divisor(g.len(v));
    return r.point(v.x/d,v.y/d,v.z/d);
}
fn axes(a:curve.Frame,b:curve.Frame,t:f64,twist:f64,f:f64)->Axes {
    let n=unit(g.lerp(a.normal,b.normal,f));
    let side=r.cross(unit(g.lerp(a.tangent,b.tangent,f)),n);
    let angle=twist*r.tau()*t;
    let c=m.cos(angle);
    let s=m.sin(angle);
    return Axes{n:g.mad(r.scale(n,c),side,s),b:g.mad(r.scale(side,c),n,-s),t:t};
}
fn spans(route:curve.Path,up:r.Point,twist:f64)->List<Span> {
    let frames=curve.frames(route.points,up);
    let blank=curve.Frame{p:r.zero(),normal:r.zero(),binormal:r.zero(),tangent:r.zero(),t:0f64};
    var out:Buffer<Span>=Buffer.empty();
    for i in p.indices(length(frames)-1) {
        let a=frames.at_or(i,blank);
        let b=frames.at_or(i+1,a);
        let delta=r.sub(b.p,a.p);
        let sq=r.dot(delta,delta);
        let lo=route.stations.at_or(i,0f64);
        let hi=route.stations.at_or(i+1,0f64);
        let d=divisor(route.distance);
        out=out.push(Span{a:a,b:b,lo:lo,hi:hi,delta:delta,square:if sq==0f64 {1e-12f64} else {sq},
            start:axes(a,b,lo/d,twist,0f64),end:axes(a,b,hi/d,twist,1f64)});
    }
    return out.freeze();
}
fn extent(table:List<Size>,slope:f64,cup:f64)->f64 {
    var bound:f64=0f64;
    for i in p.indices(21) {
        let a=size(table,f64_from_u32(i)/20f64);
        bound=m.max(bound,m.max(a.h,a.w+m.abs(a.w)*(m.abs(slope)+m.abs(cup)*a.w)));
    }
    return bound;
}
pub fn variable(points:List<r.Point>,up:r.Point,profile:section.SweepProfile,twist:f64,
    width:fn(f64)->f64,height:fn(f64)->f64)->Result<Path,String> {
    if length(points)<2 {return Err("A sweep needs two or more points");}
    var sizes:Buffer<Size>=Buffer.empty();
    for i in p.indices(65) {
        let t=f64_from_u32(i)/64f64;
        sizes=sizes.push(Size{w:f64_from_f32(f32_from_f64(width(t))),h:f64_from_f32(f32_from_f64(height(t)))});
    }
    let table=sizes.freeze();
    let n=length(points);
    let d=f64_from_u32(n);
    let center=foldl(points,r.zero(),fn(v)=>fn(c)=>r.add(c,r.point(v.x/d,v.y/d,v.z/d)));
    let radius=foldl(points,0f64,fn(v)=>fn(br)=>m.max(br,g.len(r.sub(v,center))));
    let slope=m.tan(profile.fold);
    let route=curve.path(points);
    let closed=n>3 && g.len(r.sub(points.at_or(0,r.zero()),points.at_or(n-1,r.zero())))<1e-8f64;
    return Ok(Path{center:center,radius:radius+extent(table,slope,profile.cup)+0.02f64,closed:closed,total:route.distance,
        spans:spans(route,up,twist),table:table,profile:profile,slope:slope,twist:twist});
}
pub fn path(points:List<r.Point>,up:r.Point,profile:section.SweepProfile,twist:f64)->Result<Path,String> {
    return variable(points,up,profile,twist,fn(t)=>profile.w,fn(t)=>profile.h);
}
record Hit {span:Option<Span>,index:u32,f:f64,t:f64,error:r.Point,}
fn near(a:Path,q:r.Point)->Hit {
    var hit:Hit=Hit{span:None,index:0,f:0f64,t:0f64,error:r.zero()};
    var best:f64=1e18f64;
    var i:u32=0;
    for span in a.spans {
        let rel=r.sub(q,span.a.p);
        let f=g.clamp(r.dot(rel,span.delta)/span.square,0f64,1f64);
        let e=r.sub(rel,r.scale(span.delta,f));
        let d=r.dot(e,e);
        if d<best {
            best=d;
            hit=Hit{span:Some(span),index:i,f:f,t:span.start.t+(span.end.t-span.start.t)*f,error:e};
        }
        i=i+1;
    }
    return hit;
}
pub fn along(a:Path,q:r.Point)->f64 {return near(a,q).t;}
fn crossDistance(a:Path,u:f64,v:f64,t:f64)->f64 {
    let dims=size(a.table,t);
    let w=m.max(0.0001f64,dims.w);
    let h=m.max(0.0001f64,dims.h);
    let y=v-a.profile.cup*u*u-m.abs(u)*a.slope;
    if a.profile.shape=="round" {return (m.hypot(u/w,y/h)-1f64)*m.min(w,h);}
    let radius=if a.profile.shape=="rect" {a.profile.round*h} else {h};
    return shape.sweepRoundedBox(u,y,w,h,radius);
}
fn atHit(a:Path,hit:Hit,s:Span)->f64 {
    let b=g.lerp(s.start.b,s.end.b,hit.f);
    let n=g.lerp(s.start.n,s.end.n,hit.f);
    let u=r.dot(hit.error,b)/divisor(g.len(b));
    let v=r.dot(hit.error,n)/divisor(g.len(n));
    let d=crossDistance(a,u,v,hit.t);
    let safe=if a.profile.fold!=0f64||a.profile.cup!=0f64 {0.75f64} else {0.95f64};
    let axial=r.dot(hit.error,s.delta)/sqrt(s.square);
    let past=(hit.index==0&&hit.f==0f64&&axial<0f64)||(hit.index+1==length(a.spans)&&hit.f==1f64&&axial>0f64);
    return if past&&!a.closed {m.hypot(m.max(d,0f64),axial)*safe} else {d*safe};
}
pub fn distance(a:Path,q:r.Point)->f64 {
    let hit=near(a,q);
    return hit.span.fold(fn(s)=>atHit(a,hit,s),fn(u)=>1e18f64);
}
fn strip(out:Buffer<r.Point>,a:Path,s:Span,want:f64,step:f64)->Buffer<r.Point> {
    let f=if s.hi>s.lo {g.clamp((want-s.lo)/(s.hi-s.lo),0f64,1f64)} else {0f64};
    let frame=axes(s.a,s.b,(s.lo+(s.hi-s.lo)*f)/divisor(a.total),a.twist,f);
    let center=g.lerp(s.a.p,s.b.p,f);
    let d=size(a.table,frame.t);
    let count=m.max(1f64,ceil(2f64*d.w/step));
    var pts:Buffer<r.Point>=out;
    for j in p.indices(g.unsigned(count)+1) {
        let u= -d.w+2f64*d.w*f64_from_u32(j)/count;
        let lift=shape.sweepLift(u,a.slope,a.profile.cup);
        let v=g.mad(center,frame.b,u);
        pts=pts.push(g.mad(v,frame.n,lift-d.h)).push(g.mad(v,frame.n,lift+d.h));
    }
    return pts;
}
pub fn samples(a:Path,res:f64)->List<r.Point> {
    if res<=0f64 {return [];}
    let step=res*0.8f64;
    let count=m.max(2f64,ceil(a.total/step));
    var out:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for s in a.spans {
        for k in p.indices(g.unsigned(ceil((s.hi-s.lo)/step))+3) {
            let want=f64_from_u32(i)/count*a.total;
            if i<=g.unsigned(count)&&want<=s.hi {
                out=strip(out,a,s,want,step);
                i=i+1;
            }
        }
    }
    return out.freeze();
}
