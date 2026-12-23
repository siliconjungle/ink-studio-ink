module StudioPortfieldPlasma;
import "portfield_generator_math.ink" as base;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_profile.ink" as g;
record Spec {type:String,frequency:f64,angle:f64,arms:f64,center:g.UV,weight:f64,wave:String,phase:f64,rate:f64,velocity:g.UV,}
record Layer {plane:Bool,spiral:Bool,sine:Bool,f:f64,arms:f64,weight:f64,a:f64,b:f64,x:f64,y:f64,start:f64,}
record Plan {layers:List<Layer>,scale:f64,fit:f64,low:f64,high:f64,slots:f64,}
record Pixel {value:f64,index:u32,}
fn tau()->f64 {return 6.283185307179586f64;}
fn layer(s:Spec,w:f64,h:f64,t:f64,fit:f64)->Layer {
    let theta=base.wrap(s.angle,1f64)*tau();
    return Layer{plane:s.type=="plane",spiral:s.type=="spiral",sine:s.wave=="sine",f:s.frequency,arms:s.arms,weight:s.weight,
        a:m.cos(theta),b:m.sin(theta),x:s.center.x*w/fit+s.velocity.x*t,y:s.center.y*h/fit+s.velocity.y*t,
        start:base.wrap(s.phase+s.rate*t,1f64)};
}
pub fn program(specs:List<Spec>,w:f64,h:f64,t:f64,low:f64,high:f64,slots:f64)->Plan {
    let fit=m.min(w,h);
    let layers=specs.map(fn(s)=>layer(s,w,h,t,fit));
    let scale=foldl(layers,0f64,fn(l)=>fn(q)=>q+m.abs(l.weight));
    return Plan{layers:layers,scale:scale,fit:fit,low:low,high:high,slots:slots};
}
fn sample(l:Layer,u:f64,v:f64)->f64 {
    let x=u-l.x;
    let y=v-l.y;
    let cycles=if l.plane {l.f*(l.a*x+l.b*y)} else {l.f*m.hypot(x,y)+(if l.spiral {l.arms*m.atan2(y,x)/tau()} else {0f64})};
    let turns=cycles+l.start;
    let wave=if l.sine {m.sin(tau()*turns)} else {1f64-4f64*m.abs(base.wrap(turns,1f64)-0.5f64)};
    return l.weight*wave;
}
fn pixel(c:Plan,x:f64,y:f64)->Pixel {
    let u=(x+0.5f64)/c.fit;
    let v=(y+0.5f64)/c.fit;
    let sum=foldl(c.layers,0f64,fn(l)=>fn(q)=>q+sample(l,u,v));
    let value=m.fround(sum/c.scale);
    let index=m.min(c.slots-1f64,floor(base.unit((value-c.low)/(c.high-c.low))*c.slots));
    return Pixel{value:value,index:n.uint32(index)};
}
pub fn row(c:Plan,width:u32,y:f64)->List<Pixel> {
    return g.indices(width).map(fn(i)=>pixel(c,f64_from_u32(i),y));
}
fn shift(offset:f64,gain:f64,camera:f64,velocity:f64,time:f64)->f64 {
    return offset+gain*camera-velocity*time;
}
pub fn parallax(w:f64,h:f64,sw:f64,sh:f64,o:g.UV,gain:g.UV,camera:g.UV,v:g.UV,time:f64)->List<List<f64>> {
    let x=shift(o.x,gain.x,camera.x,v.x,time);
    let y=shift(o.y,gain.y,camera.y,v.y,time);
    return [[w/sw,0f64,x/sw],[0f64,h/sh,y/sh]];
}
fn pixelAt(value:f64,lo:f64,hi:f64,extent:f64)->f64 {
    return m.min(extent-1f64,floor(base.unit((value-lo)/(hi-lo))*extent));
}
pub fn maskIndex(p:g.UV,low:g.UV,high:g.UV,w:f64,h:f64,channels:f64,channel:f64)->u32 {
    let x=pixelAt(p.x,low.x,high.x,w);
    let y=pixelAt(p.y,low.y,high.y,h);
    return n.uint32((y*w+x)*channels+channel);
}
pub fn gate(value:f64,threshold:f64)->Bool {return value>threshold;}
