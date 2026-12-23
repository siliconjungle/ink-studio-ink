module StudioLensOptics;
import "rig.ink" as r;
import "portcolor_raised.ink" as transfer;

import "js_math.ink" as m;
import "geometry_math.ink" as g;

pub fn linearRGB(v:r.Point)->r.Point {return r.point(transfer.decode(v.x),transfer.decode(v.y),transfer.decode(v.z));}
pub fn encodedRGB(v:r.Point)->r.Point {return r.point(transfer.encode(v.x),transfer.encode(v.y),transfer.encode(v.z));}
pub fn normal(p:r.Point)->r.Point {return g.divide(p,m.hypot_all([p.x,p.y,p.z]));}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn delta(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn distance(p:r.Point,at:r.Point,axis:r.Point)->f64 {return r.dot(r.sub(p,at),axis);}
record Row {axis:r.Point,offset:f64,}
pub fn mirror(axis:r.Point,offset:f64,n:r.Point,d:f64)->Row {
    let k=2f64*r.dot(axis,n);
    return Row{axis:r.sub(axis,r.scale(n,k)),offset:offset+k*d};
}
pub fn reflect(n:f64,total:f64,value:f64)->f64 {return n*(2f64*total)-value;}
pub fn product(sum:f64,a:f64,b:f64)->f64 {return sum+a*b;}
pub fn inside(p:r.Point,a:r.Point,b:r.Point)->Bool {
    return p.x>a.x && p.y>a.y && p.z>a.z && p.x<b.x && p.y<b.y && p.z<b.z;
}
pub fn within(x:f64,a:f64,b:f64)->Bool {return x>=a && x<=b;}
pub fn distinct(a:f64,b:f64)->Bool {return m.fround(b)>m.fround(a);}
fn smooth(t:f64)->f64 {return t*t*(3f64-2f64*t);}
pub fn weight(z:f64,a:f64,b:f64)->f64 {return smooth(m.min(1f64,m.max(0f64,(z-a)/(b-a))));}
pub fn keep(z:f64,a:f64,b:f64)->f64 {
    if z<=a {return 1f64;}
    if z>=b {return 0f64;}
    return 1f64-smooth((z-a)/(b-a));
}
pub fn rotate(u:r.Point,n:r.Point,angle:f64)->r.Point {
    return r.add(r.scale(u,m.cos(angle)),r.scale(r.cross(n,u),m.sin(angle)));
}
pub fn taps(along:f64,across:f64,gain:f64,sign:f64)->r.Point {
    if sign==0f64 {return r.point(0f64,0f64,gain*0.32f64);}
    if g.abs(sign)==1f64 {return r.point(along*sign,0f64,gain*0.17f64);}
    if g.abs(sign)==0.5f64 {return r.point(along*(sign*2f64)*0.5f64,0f64,gain*0.12f64);}
    return r.point(0f64,across*(sign/2f64),gain*0.05f64);
}
pub fn spread(stretch:f64,scale:f64,blur:f64)->f64 {return m.hypot_all([stretch*scale,blur]);}
pub fn mix(core:f64,far:f64)->r.Point {return r.point(core*(1f64-far),(1f64-core)*(1f64-far),far);}
pub fn tap(x:f64,y:f64,dx:f64,dy:f64,u:f64,v:f64,along:f64,across:f64)->r.Point {
    let len=m.hypot_all([u,v]);
    let a=if len>1e-8f64 {u/len} else {1f64};
    let b=if len>1e-8f64 {v/len} else {0f64};
    return r.point(x+dx+a*along-b*across,y+dy+b*along+a*across,0f64);
}

record Span {lo:f64,hi:f64,hit:Bool,changed:Bool,}
fn clip(lo:f64,hi:f64,a:f64,b:f64)->Span {
    let start=m.max(lo,a);
    let end=m.min(hi,b);
    return Span{lo:start,hi:end,hit:end>start,changed:true};
}
fn unchanged(lo:f64,hi:f64,hit:Bool)->Span {return Span{lo:lo,hi:hi,hit:hit,changed:false};}
pub fn slab(lo:f64,hi:f64,p:f64,d:f64,low:f64,high:f64)->Span {
    if g.abs(d)<1e-10f64 {return unchanged(lo,hi,p>low && p<high);}
    let a=(low-p)/d;
    let b=(high-p)/d;
    return clip(lo,hi,m.min(a,b),m.max(a,b));
}
pub fn radial(lo:f64,hi:f64,a:f64,b:f64,c:f64)->Span {
    if a<1e-10f64 {return unchanged(lo,hi,c<0f64);}
    let disc=b*b-a*c;
    if disc<=0f64 {return unchanged(lo,hi,false);}
    let width=sqrt(disc);
    return clip(lo,hi,(-b-width)/a,(-b+width)/a);
}
pub fn tube(p:r.Point,dir:r.Point,h:f64,d:f64,radius:f64)->r.Point {
    return r.point(1f64-d*d,r.dot(p,dir)-h*d,r.dot(p,p)-h*h-radius*radius);
}
pub fn gain(p:r.Point,a:r.Point,b:r.Point,fade:f64,value:f64)->f64 {
    let l=r.sub(p,a);
    let h=r.sub(b,p);
    let edge=m.min(m.min(l.x,h.x),m.min(m.min(l.y,h.y),m.min(l.z,h.z)));
    if edge<0f64 {return -1f64;}
    let u=if fade==0f64 {1f64} else {m.min(1f64,edge/fade)};
    return 1f64-(1f64-value)*smooth(u);
}
pub fn sample(origin:r.Point,dir:r.Point,start:f64,len:f64,j:f64)->r.Point {
    return r.add(origin,r.scale(dir,start+len*(j+0.5f64)/4f64));
}
pub fn opacity(density:f64,t:f64,last:f64,scale:f64)->f64 {
    return -m.expm1(-density*(t-last)*scale);
}
pub fn radiance(v:f64,trans:f64,alpha:f64,color:f64,density:f64)->f64 {
    return v+(trans*alpha*color)/density;
}
pub fn transmit(trans:f64,alpha:f64)->f64 {return trans*(1f64-alpha);}
pub fn medium(sum:f64,color:f64,density:f64,sign:f64)->f64 {return sum+color*density*sign;}

// Keep interval order stable at coincident boundaries. In a Float32Array
// each accumulation rounds before the next interval is evaluated.
record Event {t:f64,density:f64,rgb:r.Point,sign:f64,}
record Integral {color:r.Point,trans:f64,count:f64,}
record MediumState {last:f64,density:f64,rgb:r.Point,}
fn precision(x:f64,single:Bool)->f64 {return if single {m.fround(x)} else {x};}
fn segment(state:Integral,prior:MediumState,t:f64,scale:f64,only:Bool,single:Bool)->Integral {
    if !(prior.density>1e-10f64 && t>prior.last) {return state;}
    let a=opacity(prior.density,t,prior.last,scale);
    let q=state.color;
    let rgb=if only {q} else {r.point(
        precision(radiance(q.x,state.trans,a,prior.rgb.x,prior.density),single),
        precision(radiance(q.y,state.trans,a,prior.rgb.y,prior.density),single),
        precision(radiance(q.z,state.trans,a,prior.rgb.z,prior.density),single))};
    return Integral{color:rgb,trans:precision(transmit(state.trans,a),single),count:state.count+1f64};
}
pub fn analytic(events:List<Event>,scale:f64,only:Bool,single:Bool)->Integral {
    var state:Integral=Integral{color:r.zero(),trans:1f64,count:0f64};
    var prior:MediumState=MediumState{last:0f64,density:0f64,rgb:r.zero()};
    for event in events {
        state=segment(state,prior,event.t,scale,only,single);
        let next=r.add(prior.rgb,r.scale(r.scale(event.rgb,event.density),event.sign));
        prior=MediumState{last:event.t,density:prior.density+event.density*event.sign,rgb:next};
    }
    return state;
}

// Cube map texel centers. Project out-of-face bilinear taps back to the
// neighboring face using the same major-axis tie break as direct lookups.
pub fn direction(f:r.Point,right:r.Point,up:r.Point,x:f64,y:f64,size:f64)->r.Point {
    let u=(x+0.5f64)*2f64/size-1f64;
    let v=(y+0.5f64)*2f64/size-1f64;
    return r.add(r.add(f,r.scale(right,u)),r.scale(up,v));
}
pub fn face(d:r.Point)->f64 {
    let x=g.abs(d.x);
    let y=g.abs(d.y);
    let z=g.abs(d.z);
    if x>=y && x>=z {return if d.x<0f64 {1f64} else {0f64};}
    if y>=z {return if d.y<0f64 {3f64} else {2f64};}
    return if d.z<0f64 {5f64} else {4f64};
}
pub fn uv(d:r.Point,f:r.Point,right:r.Point,up:r.Point,size:f64)->r.Point {
    let scale=size*0.5f64/r.dot(d,f);
    let mid=(size-1f64)*0.5f64;
    return r.point(mid+r.dot(d,right)*scale,mid+r.dot(d,up)*scale,0f64);
}
pub fn down(a:f64,b:f64,c:f64,d:f64)->f64 {return (a+b+c+d)*0.25f64;}
pub fn bilinear(gain:f64,rx:f64,ry:f64,i:Bool,j:Bool)->f64 {
    let x=if i {rx} else {1f64-rx};
    let y=if j {ry} else {1f64-ry};
    return gain*x*y;
}
pub fn exitDistance(prior:f64,ray:f64,p:f64,a:f64,b:f64)->f64 {
    if ray>1e-8f64 {return m.min(prior,(b-p)/ray);}
    if ray< -1e-8f64 {return m.min(prior,(a-p)/ray);}
    return prior;
}
pub fn parallax(p:r.Point,ray:r.Point,d:f64,at:r.Point)->r.Point {
    return r.sub(r.add(p,r.scale(ray,d)),at);
}
pub fn influence(p:r.Point,a:r.Point,b:r.Point,feather:f64)->f64 {
    let l=r.sub(p,a);
    let h=r.sub(b,p);
    let edge=m.min(m.min(l.x,l.y),m.min(l.z,m.min(h.x,m.min(h.y,h.z))));
    if edge<0f64 {return 0f64;}
    if feather==0f64 {return 1f64;}
    return smooth(m.max(0f64,m.min(1f64,edge/feather)));
}
pub fn levels(along:f64,across:f64,size:f64,last:f64)->r.Point {
    let minor=m.min(along,across);
    let width=g.abs(along*along-across*across)*0.9f64;
    let lod=m.min(last,m.log2(1f64+(minor*minor+width*0.29f64)*size*0.65f64));
    return r.point(width,floor(lod),lod-floor(lod));
}
pub fn cluster(size:f64,angle:f64,count:f64,last:f64)->f64 {
    return m.min(last,m.log2(count*m.max(1f64,size*0.5f64*angle)));
}
pub fn tangent(grain:r.Point,n:r.Point)->r.Point {return r.sub(grain,r.scale(n,r.dot(grain,n)));}
pub fn offset(ray:r.Point,u:r.Point,v:r.Point,a:f64,b:f64)->r.Point {
    return r.add(r.add(ray,r.scale(u,a)),r.scale(v,b));
}
pub fn shift(ray:r.Point,axis:r.Point,a:f64,b:f64)->r.Point {
    return r.add(ray,r.scale(r.scale(axis,a),b));
}
