module StudioSplatFields;
import "rig.ink" as r;
import "noise.ink" as noise;

record Window { first:f64,last:f64, }
pub fn window(start:f64,stop:f64,rate:f64,longest:f64,time:f64)->Window {
    return Window { first:r.max(0f64,ceil((time-start-longest)*rate)), last:floor((stop-start)*rate), };
}
// Serial labels consist exclusively of ASCII, so a byte is one JS code unit.
fn hashStep(h:u32,label:String,i:u32)->u32 {
    let ch=string_byte_at(label,i).fold(fn(n)=>n,fn(unit)=>0);
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(h^ch)*16777619);
}
pub fn emitterSeed(seed:u32,label:String)->u32 {
    let h=repeat_until(string_byte_len(label),seed,fn(value)=>false,fn(i)=>fn(value)=>hashStep(value,label,i));
    return if h==0 { 1 } else { h };
}
pub fn draw(seed:u32,index:u32)->f64 {
    return noise.fraction(noise.random_word(seed,index));
}
record Birth { birth:f64,age:f64,phase:f64,active:Bool, }
pub fn particle(start:f64,rate:f64,serial:f64,time:f64,low:f64,high:f64,u:f64)->Birth {
    let birth=start+serial/rate;
    let life=low+(high-low)*u;
    let age=time-birth;
    let active=age>=0f64&&age<life;
    return Birth { birth:birth, age:age, phase:if active { age/life } else { 0f64 }, active:active, };
}

fn smooth(value:f64)->f64 {
    let t=r.max(0f64,r.min(1f64,value));
    return t*t*(3f64-2f64*t);
}
pub fn alpha(opacity:f64,phase:f64,rise:f64,fall:f64)->f64 {
    let a=if rise==0f64 { 1f64 } else { smooth(phase/rise) };
    let b=if fall==0f64 { 1f64 } else { smooth((1f64-phase)/fall) };
    return opacity*a*b;
}
fn jitter(center:f64,spread:f64,u:f64)->f64 { return center+spread*(u*2f64-1f64); }
pub fn scatter(p:r.Point,s:r.Point,u:r.Point)->r.Point {
    return r.point(jitter(p.x,s.x,u.x),jitter(p.y,s.y,u.y),jitter(p.z,s.z,u.z));
}
pub fn place(p:r.Point,origin:r.Point,side:r.Point,normal:r.Point,x:f64,y:f64)->r.Point {
    return r.add(r.add(r.add(p,origin),r.scale(side,x)),r.scale(normal,y));
}
fn advance(p:f64,v:f64,g:f64,w:f64,age:f64,bend:f64)->f64 {
    return p+v*age+g*(age*age)/2f64+w*bend;
}
pub fn position(p:r.Point,v:r.Point,g:r.Point,w:r.Point,age:f64,bend:f64)->r.Point {
    return r.point(advance(p.x,v.x,g.x,w.x,age,bend),advance(p.y,v.y,g.y,w.y,age,bend),advance(p.z,v.z,g.z,w.z,age,bend));
}
fn channel(a:f64,b:f64,t:f64)->f64 {
    let c=a+(b-a)*t;
    let base=floor(c);
    if c-base>=0.5f64 { return base+1f64; }
    return base;
}
pub fn color(a:r.Point,b:r.Point,t:f64)->f64 {
    return channel(a.x,b.x,t)+256f64*channel(a.y,b.y,t)+65536f64*channel(a.z,b.z,t);
}
record Covariance { xx:f64,xy:f64,xz:f64,yy:f64,yz:f64,zz:f64, }
pub fn covariance(axis:r.Point,size:f64,stretch:f64,endScale:f64,phase:f64,u:f64)->Covariance {
    let radius=size*(0.7f64+0.6f64*u)*(1f64+(endScale-1f64)*phase);
    let v=radius*radius;
    let d=(stretch*stretch-1f64)*v;
    return Covariance { xx:v+d*axis.x*axis.x, xy:d*axis.x*axis.y, xz:d*axis.x*axis.z,
        yy:v+d*axis.y*axis.y, yz:d*axis.y*axis.z, zz:v+d*axis.z*axis.z, };
}
