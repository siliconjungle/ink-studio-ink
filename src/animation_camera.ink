module StudioAnimationCamera;
import "animation_raised.ink" as raised;
import "js_math.ink" as math;
import "rig.ink" as r;

record Clock {time:f64,compensation:f64,}
record Camera {eye:r.Point,axes:r.Matrix,}
record Falloff {enabled:Bool,inner:f64,outer:f64,power:f64,}
record Impulse {
    time:f64,duration:f64,translation:r.Point,rotation:r.Point,space:String,
    directed:Bool,direction:r.Point,located:Bool,source:r.Point,falloff:Falloff,
    propagationSpeed:f64,frequency:f64,damping:f64,attack:f64,release:f64,
    profile:String,weight:f64,seed:f64,lever:r.Point,angularGain:f64,enabled:Bool,
}
record Handheld {
    time:f64,translation:r.Point,rotation:r.Point,space:String,frequency:f64,
    octaves:u32,persistence:f64,weight:f64,seed:f64,fadeIn:f64,enabled:Bool,
}
record Pending {index:u32,arrival:f64,delay:f64,distance:f64,gain:f64,}
record Motion {
    index:u32,handheld:Bool,age:f64,arrival:f64,delay:f64,distance:f64,
    gain:f64,wave:f64,translation:r.Point,rotation:r.Point,
}
record Frame {
    translation:r.Point,rotation:r.Point,contributions:List<Motion>,pending:List<Pending>,
    translationScale:f64,rotationScale:f64,
}

// Camera IDs are validated as ASCII at the host boundary, so a byte here
// equals one code unit in the original per-ID seed.
fn hash_step(value:u32,text:String,index:u32)->u32 {
    let ch=string_byte_at(text,index).fold(fn(n)=>n,fn(unit)=>0);
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(value^ch)*16777619);
}
pub fn seed_for(seed:u32,id:String)->u32 {
    return repeat_until(string_byte_len(id),seed,fn(h)=>false,fn(i)=>fn(h)=>hash_step(h,id,i));
}
pub fn advance(clock:Clock,dt:f64)->Clock {
    let delta=dt-clock.compensation;
    let next=clock.time+delta;
    return Clock{time:next,compensation:next-clock.time-delta};
}
pub fn valid_compensation(time:f64,correction:f64)->Bool {
    return is_finite(correction)&&math.abs(correction)<=2.220446049250313e-16f64*math.max(1f64,time)*4f64;
}
pub fn keep(e:Impulse,before:f64)->Bool {
    if e.propagationSpeed>0f64&&!e.falloff.enabled {return true;}
    let delay=if e.propagationSpeed>0f64 {e.falloff.outer/e.propagationSpeed} else {0f64};
    return e.time+e.duration+delay>before;
}
fn size(p:r.Point)->f64 {return math.hypot_all([p.x,p.y,p.z]);}
fn unit(p:r.Point,fallback:r.Point)->r.Point {
    let n=size(p);
    return if n>1e-10f64 {r.scale(p,1f64/n)} else {fallback};
}
pub fn direction(v:r.Point)->r.Point {return unit(v,r.point(0f64,0f64,1f64));}
pub fn valid_direction(v:r.Point)->Bool {return size(v)>1e-8f64;}
fn normalized(v:r.Point)->Bool {return math.abs(size(v)-1f64)<1e-4f64;}
pub fn valid_basis(b:r.Matrix)->Bool {
    return normalized(b.x)&&normalized(b.y)&&normalized(b.z)&&
        math.abs(r.dot(b.x,b.y))<1e-4f64&&math.abs(r.dot(b.x,b.z))<1e-4f64&&
        math.abs(r.dot(b.y,b.z))<1e-4f64&&r.dot(r.cross(b.x,b.y),b.z)>0.9999f64;
}
fn axes(e:Impulse,c:Camera)->r.Matrix {
    if e.space=="world" {return r.identity();}
    if e.space=="camera" {return c.axes;}
    let back=if e.directed {e.direction} else {unit(r.sub(c.eye,e.source),c.axes.z)};
    let up=if math.abs(back.y)>0.97f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let right=direction(r.cross(up,back));
    return r.axes(right,r.cross(back,right),back);
}
fn transform(b:r.Matrix,p:r.Point)->r.Point {return r.apply(r.transpose(b),p);}
fn attenuation(f:Falloff,distance:f64)->f64 {
    if !f.enabled {return 1f64;}
    let t=(f.outer-distance)/(f.outer-f.inner);
    return math.pow(r.sat(t),f.power);
}
fn envelope(e:Impulse,age:f64)->f64 {
    let tail=1f64-r.smooth((age-(e.duration-e.release))/e.release);
    let attack=if e.attack==0f64 {1f64} else {r.smooth(age/e.attack)};
    let damp=tail*math.exp(-age*e.damping);
    if e.profile=="spring" {return math.sin(r.tau()*e.frequency*age)*damp*attack;}
    if e.profile=="pulse" {
        let w=1f64-age/e.duration;
        return attack*(w*w)*tail;
    }
    return attack*damp;
}
fn axis_gain(e:Impulse,age:f64,axis:f64,shift:f64)->f64 {
    if e.profile!="shake" {return 1f64;}
    return raised.camera_noise(age*e.frequency*(1f64+axis*0.13f64),e.seed+shift+axis*231f64);
}
fn modulate(p:r.Point,e:Impulse,age:f64,wave:f64,gain:f64,shift:f64)->r.Point {
    return r.point(p.x*wave*gain*axis_gain(e,age,0f64,shift),
        p.y*wave*gain*axis_gain(e,age,1f64,shift),p.z*wave*gain*axis_gain(e,age,2f64,shift));
}
fn impulse(e:Impulse,c:Camera,p:Pending,age:f64)->Motion {
    let wave=envelope(e,age);
    let b=axes(e,c);
    let linear=transform(b,modulate(e.translation,e,age,wave,p.gain,11f64));
    let angular=transform(b,modulate(e.rotation,e,age,wave,p.gain,397f64));
    let torque=r.scale(r.cross(transform(c.axes,e.lever),linear),e.angularGain);
    return Motion{index:p.index,handheld:false,age:age,arrival:p.arrival,delay:p.delay,distance:p.distance,
        gain:p.gain,wave:wave,translation:linear,rotation:if e.angularGain>0f64 {r.add(angular,torque)} else {angular}};
}
fn channel(l:Handheld,age:f64,axis:f64,shift:f64,gain:f64)->f64 {
    var accumulated:f64=0f64;
    var norm:f64=0f64;
    var weight:f64=1f64;
    var scale:f64=1f64;
    for o in 0..5 {
        if o<l.octaves {
            let t=age*l.frequency*(1f64+axis*0.17f64)*scale;
            let seed=l.seed+shift+axis*307f64+f64_from_u32(o)*647f64;
            accumulated=accumulated+raised.camera_noise(t,seed)*weight;
            norm=norm+weight;
            weight=weight*l.persistence;
            scale=scale*2f64;
        }
    }
    return accumulated/norm*gain;
}
fn handheld(p:r.Point,l:Handheld,age:f64,shift:f64,gain:f64)->r.Point {
    return r.point(p.x*channel(l,age,0f64,shift,gain),
        p.y*channel(l,age,1f64,shift,gain),p.z*channel(l,age,2f64,shift,gain));
}
fn limit(v:r.Point,maximum:f64)->f64 {
    let n=size(v);
    return if n==0f64 {1f64} else {math.min(1f64,maximum/n)};
}

record Batch {linear:r.Point,angular:r.Point,pending:Buffer<Pending>,active:Buffer<Motion>,index:u32,}
fn skip(state:Batch)->Batch {return Batch{..state,index:state.index+1};}
fn include(state:Batch,motion:Motion)->Batch {
    return Batch{linear:r.add(state.linear,motion.translation),angular:r.add(state.angular,motion.rotation),
        pending:state.pending,active:state.active.push(motion),index:state.index+1};
}
fn add_event(e:Impulse,c:Camera,time:f64,state:Batch)->Batch {
    if !e.enabled {return skip(state);}
    let distance=if e.located {size(r.sub(c.eye,e.source))} else {0f64};
    let delay=if e.propagationSpeed>0f64 {distance/e.propagationSpeed} else {0f64};
    let age=time-e.time-delay;
    let gain=e.weight*attenuation(e.falloff,distance);
    if gain==0f64||age>=e.duration {return skip(state);}
    let p=Pending{index:state.index,arrival:e.time+delay,delay:delay,distance:distance,gain:gain};
    if age<0f64 {return Batch{..state,pending:state.pending.push(p),index:state.index+1};}
    return include(state,impulse(e,c,p,age));
}
fn add_layer(layer:Handheld,c:Camera,time:f64,state:Batch)->Batch {
    if !layer.enabled||time<layer.time {return skip(state);}
    let age=time-layer.time;
    let gain=layer.weight*(if layer.fadeIn>0f64 {r.smooth(age/layer.fadeIn)} else {1f64});
    if gain==0f64 {return skip(state);}
    let b=if layer.space=="world" {r.identity()} else {c.axes};
    let t=transform(b,handheld(layer.translation,layer,age,0f64,gain));
    let a=transform(b,handheld(layer.rotation,layer,age,991f64,gain));
    let motion=Motion{index:state.index,handheld:true,age:age,arrival:0f64,delay:0f64,distance:0f64,
        gain:gain,wave:0f64,translation:t,rotation:a};
    return include(state,motion);
}
pub fn sample(events:List<Impulse>,layers:List<Handheld>,camera:Camera,time:f64,
            translationLimit:f64,rotationLimit:f64)->Frame {
    let empty=Batch{linear:r.zero(),angular:r.zero(),pending:Buffer.empty(),active:Buffer.empty(),index:0};
    let waves=foldl(events,empty,fn(e)=>fn(s)=>add_event(e,camera,time,s));
    let batch=foldl(layers,Batch{..waves,index:0},fn(l)=>fn(s)=>add_layer(l,camera,time,s));
    let ts=limit(batch.linear,translationLimit);
    let rs=limit(batch.angular,rotationLimit);
    return Frame{translation:r.scale(batch.linear,ts),rotation:r.scale(batch.angular,rs),
        translationScale:ts,rotationScale:rs,contributions:batch.active.freeze(),pending:batch.pending.freeze()};
}
