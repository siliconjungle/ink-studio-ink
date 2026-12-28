module StudioAnimationPresentation;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "js_number.ink" as number;
import "animation_timing.ink" as timing;

record Interval {start:f64,end:f64,rate:f64,}
record Timeline {items:List<Interval>,points:List<f64>,}
fn duration(cues:List<Interval>,a:f64,b:f64)->f64 {
    let mid=(a+b)/2f64;
    var speed:f64=1f64;
    for s in cues {
        if mid>=s.start&&mid<s.end {speed=speed*m.clamp(s.rate,0f64,4f64);}
    }
    return (b-a)*speed;
}
pub fn elapsed(c:Timeline,time:f64)->f64 {
    if length(c.items)==0 {return time;}
    if time<0f64 {return duration(c.items,time,0f64);}
    var t:f64=0f64;
    var total:f64=0f64;
    for x in c.points {
        if x>t&&x<time {
            total=total+duration(c.items,t,x);
            t=x;
        }
    }
    return r.max(0f64,total+duration(c.items,t,time));
}
pub fn wall(c:Timeline,target:f64,limit:f64)->f64 {
    if length(c.items)==0 {return target;}
    var lo:f64=0f64;
    var hi:f64=limit+10f64;
    for i in 0..40 {
        let mid=(lo+hi)/2f64;
        if elapsed(c,mid)<target-1e-8f64 {lo=mid;} else {hi=mid;}
    }
    return (lo+hi)/2f64;
}

record Cue {kind:String,time:f64,duration:f64,amount:f64,hold:Bool,easing:String,lightning:Bool,
    seed:f64,frequency:f64,damping:f64,x:f64,y:f64,rotation:f64,}
record Overlay {index:u32,opacity:f64,blend:String,}
record Camera {x:f64,y:f64,rotation:f64,scale:f64,sprite:f64,letterbox:f64,}
record Presentation {camera:Camera,overlays:List<Overlay>,}
fn jitter(seed:f64,i:f64,axis:f64)->f64 {
    let x=(seed*1.37f64+0.11f64)*127.1f64+i*311.7f64+axis*74.7f64;
    return m.frac(js.sin(x)*43758.5453f64)*2f64-1f64;
}
fn shake(c:Cue,age:f64,u:f64)->r.Point {
    let phase=age*c.frequency;
    let i=floor(phase);
    let w=r.smooth(number.remainder(phase,1f64));
    let decay=js.exp(-u*c.damping)*(1f64-u);
    let x=r.mix(jitter(c.seed,i,1f64),jitter(c.seed,i+1f64,1f64),w);
    let y=r.mix(jitter(c.seed,i,2f64),jitter(c.seed,i+1f64,2f64),w);
    return r.point(x*c.amount*decay*c.x,y*c.amount*decay*c.y,jitter(c.seed,i,3f64)*c.rotation*decay);
}
fn move(s:Camera,c:Cue,age:f64,u:f64)->Camera {
    if c.kind=="shake" {
        let p=shake(Cue{..c,seed:if c.seed==0f64 {1f64} else {c.seed}},age,u);
        return Camera{..s,x:s.x+p.x,y:s.y+p.y,rotation:s.rotation+p.z};
    }
    if c.kind=="sprite-flash" {return Camera{..s,sprite:r.max(s.sprite,c.amount*(1f64-r.smooth(u)))};}
    let w=timing.ease(u,c.easing,[]);
    if c.kind=="pan" {return Camera{..s,x:s.x+w*c.amount*c.x,y:s.y+w*c.amount*c.y};}
    if c.kind=="zoom" {
        let t=if c.hold {w} else {js.sin(u*r.pi())*js.exp(-u*2f64)};
        return Camera{..s,scale:s.scale*(1f64+c.amount*t)};
    }
    if c.kind=="letterbox" {
        let t=if c.hold {w} else {js.sin(u*r.pi())};
        return Camera{..s,letterbox:r.max(s.letterbox,c.amount*t)};
    }
    return s;
}
fn overlay(c:Cue,i:u32,age:f64,u:f64)->Overlay {
    if c.kind=="impact" {return Overlay{index:i,opacity:c.amount,blend:"difference"};}
    if c.kind=="fade" {return Overlay{index:i,opacity:c.amount*timing.ease(u,c.easing,[]),blend:"over"};}
    let k=if c.lightning {js.sin(r.min(1f64,age/0.48f64)*r.pi())*js.exp(-age*3f64)} else {1f64-r.smooth(u)};
    return Overlay{index:i,opacity:c.amount*k,blend:"screen"};
}
pub fn present(cues:List<Cue>,time:f64)->Presentation {
    var s:Camera=Camera{x:0f64,y:0f64,rotation:0f64,scale:1f64,sprite:0f64,letterbox:0f64};
    var layers:Buffer<Overlay>=Buffer.empty();
    var i:u32=0;
    for c in cues {
        let age=time-c.time;
        if age>=0f64&&(c.hold||age<c.duration) {
            let u=r.sat(age/c.duration);
            if c.kind=="flash"||c.kind=="impact"||c.kind=="fade" {
                layers=layers.push(overlay(c,i,age,u));
            } else {s=move(s,c,age,u);}
        }
        i=i+1;
    }
    return Presentation{camera:s,overlays:layers.freeze()};
}
record Layer {color:r.Point,opacity:f64,blend:String,}
fn tint(start:f64,rgb:f64,a:f64,mode:String)->f64 {
    let c=rgb/255f64;
    if mode=="screen" {return 1f64-(1f64-start)*(1f64-c*a);}
    return r.mix(start,if mode=="difference" {m.abs(start-c)} else {c},a);
}
pub fn grade(color:u32,layers:List<Layer>)->r.Point {
    var x:f64=f64_from_u32(wrapping_shr(color,16)&255)/255f64;
    var y:f64=f64_from_u32(wrapping_shr(color,8)&255)/255f64;
    var z:f64=f64_from_u32(color&255)/255f64;
    for layer in layers {
        let a=r.sat(layer.opacity);
        x=tint(x,layer.color.x,a,layer.blend);
        y=tint(y,layer.color.y,a,layer.blend);
        z=tint(z,layer.color.z,a,layer.blend);
    }
    return r.point(x,y,z);
}
pub fn kick(right:r.Point,x:f64,y:f64,unit:f64)->r.Point {
    return r.point(right.x*x*unit,-y*unit,right.z*x*unit);
}
pub fn decay(value:f64,dt:f64,rate:f64)->f64 {return value*js.exp(-dt*rate);}
pub fn noise(clock:f64,rate:f64,frequency:f64,phase:f64,value:f64)->f64 {
    return js.sin(floor(clock*rate)*frequency+phase)*value;
}

record Spec {kind:String,duration:f64,amount:f64,}
fn effect(kind:String,duration:f64,amount:f64)->Spec {
    return Spec{kind:kind,duration:duration,amount:amount};
}
pub fn preset(name:String)->List<Spec> {
    if name=="heavy-impact" {
        return [effect("freeze",0.075f64,0f64),effect("shake",0.3f64,12f64),
            effect("flash",0.18f64,0.75f64),effect("zoom",0.25f64,0.1f64)];
    }
    if name=="contact-impact" {
        return [effect("freeze",0.045f64,0f64),effect("shake",0.075f64,2f64),
            effect("sprite-flash",0.18f64,0.85f64)];
    }
    if name=="lightning" {return [effect("flash",0.48f64,0.45f64),effect("shake",0.25f64,3f64)];}
    if name=="discovery" {return [effect("flash",0.22f64,0.35f64),effect("zoom",0.6f64,0.08f64)];}
    return [effect("slow",0.5f64,0.2f64),effect("zoom",0.5f64,0.08f64)];
}
pub fn palette(colors:List<u32>,held:List<Bool>,layers:List<Layer>)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for color in colors {
        let rgb=if held.at_or(i,false) {grade(color,[])} else {grade(color,layers)};
        result=result.push(rgb.x).push(rgb.y).push(rgb.z);
        i=i+1;
    }
    return result.freeze();
}
pub fn impulse(a:f64,b:f64,mode:String)->f64 {
    if mode=="add" {return a+b;}
    if mode=="max" {return r.max(a,b);}
    return b;
}
record Oscillator {frequency:f64,phase:f64,}
pub fn offset(channels:List<Oscillator>,clock:f64,rate:f64,value:f64)->List<f64> {
    return channels.map(fn(c)=>noise(clock,rate,c.frequency,c.phase,value));
}

record Authored {id:String,enabled:Bool,profile:String,cue:Cue,color:r.Point,}
record State {time:f64,animTime:f64,camera:Camera,overlays:List<Layer>,}
record World {kick:Option<r.Point>,zoom:Option<f64>,bars:Option<f64>,grade:Option<List<f32>>,}
record Options {unit:f64,right:r.Point,hold:List<u32>,}
pub fn defaults()->Options {return Options{unit:0.02f64,right:r.point(1f64,0f64,0f64),hold:[0]};}
fn authored(name:String,time:f64,i:u32,s:Spec)->Authored {
    let profile=if name=="contact-impact" {"contact"} else {if name=="lightning" {"lightning"} else {""}};
    let id=string_concat(name,["-0","-1","-2","-3"].at_or(i,""));
    let cue=Cue{kind:s.kind,time:time,duration:s.duration,amount:s.amount,hold:false,easing:"out-cubic",lightning:profile=="lightning",
        seed:1f64,frequency:28f64,damping:4f64,x:1f64,y:1f64,rotation:1.5f64};
    return Authored{id:id,enabled:true,profile:profile,cue:cue,color:r.point(255f64,227f64,173f64)};
}
pub fn presetAt(name:String,time:f64)->List<Authored> {
    return preset(name).map_indexed(fn(i)=>fn(s)=>authored(name,time,i,s));
}
pub fn intervals(cues:List<Authored>)->List<Interval> {
    let changes=cues.filter(fn(v)=>v.enabled&&(v.cue.kind=="slow"||v.cue.kind=="freeze"));
    return changes.map(fn(v)=>Interval{start:v.cue.time,end:v.cue.time+v.cue.duration,rate:if v.cue.kind=="freeze" {0f64} else {v.cue.amount}});
}
pub fn state(cues:List<Authored>,time:f64,clock:Timeline)->State {
    let active=cues.filter(fn(v)=>v.enabled);
    let view=present(active.map(fn(v)=>v.cue),time);
    let colors=active.map(fn(v)=>v.color);
    let layers=view.overlays.map(fn(v)=>Layer{color:colors.at_or(v.index,r.zero()),blend:v.blend,opacity:v.opacity});
    return State{time:time,animTime:elapsed(clock,time),camera:view.camera,overlays:layers};
}
pub fn show(s:State,colors:List<u32>,options:Options)->World {
    let cam=s.camera;
    let moved=cam.x!=0f64||cam.y!=0f64;
    let held=colors.map_indexed(fn(i)=>fn(v)=>foldl(options.hold,false,fn(id)=>fn(hit)=>hit||id==i));
    let grade:Option<List<f32>>=if length(colors)==0||length(s.overlays)==0 {None} else {Some(palette(colors,held,s.overlays).map(fn(v)=>f32_from_f64(v)))};
    return World{kick:if moved {Some(kick(options.right,cam.x,cam.y,options.unit))} else {None},
        zoom:if cam.scale==1f64 {None} else {Some(cam.scale)},bars:if cam.letterbox>0f64 {Some(cam.letterbox)} else {None},grade:grade};
}
