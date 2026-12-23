module StudioGeometryWaves;

import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "geometry_math.ink" as m;
import "geometry_recipes.ink" as recipes;
import "geometry_spectral.ink" as spectral;

record Chart {
    lo:r.Point,hi:r.Point,center:r.Point,radius:f64,disk:Bool,fixed:Bool,dimensions:u32,spacing:f64,
}
record Mode {kind:String,wave:r.Point,phase:f64,order:u32,angle:f64,zero:f64,natural:f64,}
record Control {amplitude:f64,gain:f64,frequency:f64,phase:f64,shift:f64,traveling:Bool,}
record Motion {index:u32,angle:f64,value:f64,real:f64,imag:f64,}
record Mix {motion:List<Motion>,signed:f64,quadrature:f64,tolerance:f64,}
record Voice {mode:Mode,motion:Motion,knots:List<spectral.Knot>,}
record Frame {chart:Chart,voices:List<Voice>,signed:f64,quadrature:f64,tolerance:f64,}
record Basis {value:f64,d:r.Point,}
record Complex {real:f64,imag:f64,dx:r.Point,dy:r.Point,}
record Details {valid:Bool,signed:f64,quadrature:f64,magnitude:f64,phase:f64,energy:f64,phaseDefined:Bool,}
record Direction {valid:Bool,d:r.Point,}
record Level {valid:Bool,value:f64,}

pub fn chart(lo:r.Point,hi:r.Point,dims:u32,fixed:Bool)->Chart {
    let spacing=math.max(hi.x-lo.x,hi.y-lo.y)/96f64;
    return Chart{lo:lo,hi:hi,center:r.zero(),radius:0f64,disk:false,fixed:fixed,dimensions:dims,spacing:spacing};
}
pub fn circular(center:r.Point,radius:f64)->Chart {
    let d=r.point(radius,radius,0f64);
    let shape=chart(r.sub(center,d),r.add(center,d),2,true);
    return Chart{..shape,center:center,radius:radius,disk:true};
}
pub fn fourier(c:Chart,cycles:r.Point,phase:f64,traveling:Bool)->Mode {
    let span=r.sub(c.hi,c.lo);
    let tau=m.tau();
    let kz=if c.dimensions==3 {tau*cycles.z/span.z} else {0f64};
    let wave=r.point(tau*cycles.x/span.x,tau*cycles.y/span.y,kz);
    return Mode{kind:if traveling {"traveling"} else {"standing"},wave:wave,phase:number.remainder(phase,tau),
        order:0,angle:0f64,zero:0f64,natural:0f64};
}
pub fn rectangular(c:Chart,a:f64,b:f64,speed:f64)->Mode {
    let span=r.sub(c.hi,c.lo);
    let pi=m.tau()/2f64;
    let k=r.point(pi*a/span.x,pi*b/span.y,0f64);
    let natural=speed*math.hypot(k.x,k.y)/m.tau();
    return Mode{kind:"rectangle",wave:k,phase:if c.fixed {0f64} else {pi/2f64},
        order:0,angle:0f64,zero:0f64,natural:natural};
}
pub fn disk(c:Chart,order:u32,angle:f64,zero:f64,speed:f64)->Mode {
    let natural=speed*zero/(m.tau()*c.radius);
    return Mode{kind:"disk",wave:r.zero(),phase:0f64,order:order,angle:angle,zero:zero,natural:natural};
}
fn drive(control:Control,time:f64,i:u32)->Motion {
    let angle=recipes.timePhase(time,control.frequency,control.phase+control.shift);
    let value=control.amplitude*control.gain;
    return Motion{index:i,angle:angle,value:value,real:value*math.cos(angle),imag:value*math.sin(angle)};
}
pub fn mix(inputs:List<Control>,time:f64)->Mix {
    var signed:f64=0f64;
    var quadrature:f64=0f64;
    var total:f64=0f64;
    var i:u32=0;
    var motion:Buffer<Motion>=Buffer.empty();
    for control in inputs {
        let part=drive(control,time,i);
        if part.value!=0f64 {
            motion=motion.push(part);
            signed=signed+math.abs(if control.traveling {part.value} else {part.real});
            quadrature=quadrature+math.abs(if control.traveling {part.value} else {part.imag});
            total=total+math.abs(part.value);
        }
        i=i+1;
    }
    return Mix{motion:motion.freeze(),signed:signed,quadrature:quadrature,tolerance:total*1e-12f64};
}

fn interior(c:Chart,p:r.Point)->Bool {
    if c.disk {
        let d=r.sub(p,c.center);
        return math.hypot(d.x,d.y)<c.radius*(1f64-1e-10f64);
    }
    return !c.fixed||(p.x>c.lo.x&&p.x<c.hi.x&&p.y>c.lo.y&&p.y<c.hi.y);
}
fn inside(c:Chart,p:r.Point)->Bool {
    if p.x<c.lo.x||p.x>c.hi.x||p.y<c.lo.y||p.y>c.hi.y {return false;}
    if c.dimensions==3&&(p.z<c.lo.z||p.z>c.hi.z) {return false;}
    if !c.disk {return true;}
    let d=r.sub(p,c.center);
    return math.hypot(d.x,d.y)<=c.radius*(1f64+1e-13f64);
}
fn rectangle(c:Chart,mode:Mode,p:r.Point,diff:Bool)->Basis {
    let k=mode.wave;
    let x=k.x*(p.x-c.lo.x)+mode.phase;
    let y=k.y*(p.y-c.lo.y)+mode.phase;
    let sx=math.sin(x);
    let sy=math.sin(y);
    let value=if interior(c,p) {sx*sy} else {0f64};
    let d=if diff {r.point(k.x*math.cos(x)*sy,k.y*sx*math.cos(y),0f64)} else {r.zero()};
    return Basis{value:value,d:d};
}
fn center(c:Chart,mode:Mode,diff:Bool)->Basis {
    let value=if mode.order==0 {1f64} else {0f64};
    if !diff||mode.order!=1 {return Basis{value:value,d:r.zero()};}
    let dx=math.cos(mode.angle)*mode.zero/(2f64*c.radius);
    let dy=math.sin(mode.angle)*mode.zero/(2f64*c.radius);
    return Basis{value:value,d:r.point(dx,dy,0f64)};
}
fn radial(c:Chart,voice:Voice,p:r.Point,diff:Bool)->Basis {
    let mode=voice.mode;
    let v=m.divide(r.sub(p,c.center),c.radius);
    let length=math.hypot(v.x,v.y);
    if length==0f64 {return center(c,mode,diff);}
    let order=f64_from_u32(mode.order);
    let angle=order*(math.atan2(v.y,v.x)-mode.angle);
    let sample=spectral.interpolate(voice.knots,length);
    let cosine=math.cos(angle);
    let value=sample.value*cosine;
    if !diff {return Basis{value:value,d:r.zero()};}
    let dr=cosine*sample.slope/(c.radius*length);
    let da=-order*sample.value*math.sin(angle)/(c.radius*length*length);
    return Basis{value:value,d:r.point(dr*v.x-da*v.y,dr*v.y+da*v.x,0f64)};
}
fn angle(c:Chart,mode:Mode,p:r.Point)->f64 {
    let d=r.sub(p,c.lo);
    let phase=mode.phase+mode.wave.x*d.x+mode.wave.y*d.y;
    if c.dimensions==3 {return phase+mode.wave.z*d.z;}
    return phase;
}
fn shape(c:Chart,voice:Voice,p:r.Point,diff:Bool)->Basis {
    let mode=voice.mode;
    if mode.kind=="rectangle" {return rectangle(c,mode,p,diff);}
    if mode.kind=="disk" {return radial(c,voice,p,diff);}
    let t=angle(c,mode,p);
    return Basis{value:math.cos(t),d:if diff {r.scale(mode.wave,-math.sin(t))} else {r.zero()}};
}
fn add(sum:Complex,c:Chart,voice:Voice,p:r.Point,diff:Bool)->Complex {
    let motion=voice.motion;
    let mode=voice.mode;
    if mode.kind=="traveling" {
        let t=angle(c,mode,p)+motion.angle;
        let a=motion.value*math.cos(t);
        let b=motion.value*math.sin(t);
        return Complex{real:sum.real+a,imag:sum.imag+b,dx:r.sub(sum.dx,r.scale(mode.wave,b)),dy:m.mad(sum.dy,mode.wave,a)};
    }
    let v=shape(c,voice,p,diff);
    return Complex{real:sum.real+motion.real*v.value,imag:sum.imag+motion.imag*v.value,
        dx:m.mad(sum.dx,v.d,motion.real),dy:m.mad(sum.dy,v.d,motion.imag)};
}
fn evaluate(frame:Frame,p:r.Point,diff:Bool)->Complex {
    var sum:Complex=Complex{real:0f64,imag:0f64,dx:r.zero(),dy:r.zero()};
    for voice in frame.voices {sum=add(sum,frame.chart,voice,p,diff);}
    return sum;
}
pub fn details(frame:Frame,p:r.Point)->Details {
    if !inside(frame.chart,p) {
        return Details{valid:false,signed:0f64,quadrature:0f64,magnitude:0f64,phase:0f64,energy:0f64,phaseDefined:false};
    }
    let v=evaluate(frame,p,false);
    let size=math.hypot(v.real,v.imag);
    let defined=size>frame.tolerance;
    return Details{valid:true,signed:v.real,quadrature:v.imag,magnitude:size,
        phase:if defined {math.atan2(v.imag,v.real)} else {0f64},energy:size*size,phaseDefined:defined};
}
fn direction(d:r.Point)->Direction {return Direction{valid:true,d:d};}
fn invalid()->Direction {return Direction{valid:false,d:r.zero()};}
pub fn gradient(frame:Frame,p:r.Point,name:String)->Direction {
    if !inside(frame.chart,p) {return invalid();}
    let v=evaluate(frame,p,true);
    if name=="signed" {return direction(v.dx);}
    if name=="quadrature" {return direction(v.dy);}
    let size=math.hypot(v.real,v.imag);
    if size<=frame.tolerance {
        if name=="phase" {return invalid();}
        return direction(r.zero());
    }
    if name=="phase" {
        let d=r.sub(r.scale(v.dy,v.real),r.scale(v.dx,v.imag));
        return direction(m.divide(d,size*size));
    }
    let gain=if name=="energy" {2f64} else {1f64/size};
    let d=r.add(r.scale(v.dx,v.real),r.scale(v.dy,v.imag));
    return direction(r.scale(d,gain));
}
pub fn toward(frame:Frame,p:r.Point,signed:Bool,limit:f64)->Direction {
    if !inside(frame.chart,p) {return invalid();}
    let v=evaluate(frame,p,true);
    let value=if signed {v.real} else {v.imag};
    let d=if signed {v.dx} else {v.dy};
    let size=if frame.chart.dimensions==2 {math.hypot(d.x,d.y)} else {math.hypot_all([d.x,d.y,d.z])};
    if size<=frame.tolerance {return direction(r.zero());}
    let factor=math.max(-limit,math.min(limit,-value/size))/size;
    return direction(r.scale(d,factor));
}
fn amplitude(frame:Frame,signed:Bool)->f64 {return if signed {frame.signed} else {frame.quadrature};}
pub fn silent(frame:Frame,signed:Bool)->Bool {return amplitude(frame,signed)<=frame.tolerance;}
pub fn level(frame:Frame,p:r.Point,signed:Bool)->Level {
    if !interior(frame.chart,p) {return Level{valid:false,value:0f64};}
    let v=evaluate(frame,p,false);
    let value=if signed {v.real} else {v.imag};
    let small=math.abs(value)<amplitude(frame,signed)*1e-12f64;
    return Level{valid:true,value:if small {0f64} else {value}};
}
