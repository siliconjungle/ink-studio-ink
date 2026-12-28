module StudioAnimationActs;
import "animation_raised.ink" as raised;
import "animation_pose.ink" as poses;
import "animation_reactions.ink" as reactions;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

// The JS source uses x/y in screen pixels, a clockwise degree angle, and
// normalized key times. Move through the generated private row table once
// per clip. Caller-owned cue, parent and extra-track objects stay outside.
record Key {at:f64,x:f64,y:f64,sx:f64,sy:f64,r:f64,}
record Channels {at:f64,pos:r.Point,rot:r.Point,stretch:f64,scale:r.Point,}
record VectorKey {at:f64,value:r.Point,}
record Idle {positions:List<VectorKey>,rotations:List<VectorKey>,}

fn key(row:List<f64>,d:f64)->Key {
    return Key{at:row.at_or(5,0f64),x:row.at_or(0,0f64)*d,y:row.at_or(1,0f64),
        sx:row.at_or(2,1f64),sy:row.at_or(3,1f64),r:row.at_or(4,0f64)*d};
}
pub fn frames(kind:String,d:f64)->List<Key> {
    return raised.act_rows(kind).map(fn(row)=>key(row,d));
}
fn channels(f:Key,duration:f64,unit:f64,along:r.Point,axis:r.Point,keep:Bool,gain:f64)->Channels {
    let offset=r.point(along.x*f.x*unit,-f.y*unit,along.z*f.x*unit);
    let spin=r.scale(axis,-f.r);
    let stretch=if keep {math.pow(sqrt(f.sy/f.sx),gain)} else {1f64};
    return Channels{at:f.at*duration,pos:offset,rot:spin,stretch:stretch,scale:r.point(f.sx,f.sy,f.sx)};
}
pub fn tracks(kind:String,d:f64,duration:f64,unit:f64,along:r.Point,keep:Bool,gain:f64)->List<Channels> {
    let axis=m.norm(r.cross(along,r.point(0f64,1f64,0f64)),r.point(0f64,0f64,1f64));
    return frames(kind,d).map(fn(f)=>channels(f,duration,unit,along,axis,keep,gain));
}
pub fn spin(duration:f64,bob:f64)->Idle {
    var keys:Buffer<VectorKey>=Buffer.empty();
    for i in 0..33 {
        let t=f64_from_u32(i)/32f64;
        let p=r.point(0f64,bob*math.sin(t*r.pi()*4f64),0f64);
        keys=keys.push(VectorKey{at:t*duration,value:p});
    }
    return Idle{positions:keys.freeze(),rotations:[
        VectorKey{at:0f64,value:r.point(16f64,0f64,12f64)},
        VectorKey{at:duration,value:r.point(376f64,720f64,372f64)}
    ]};
}

record Leaf {life:f64,vx:f64,vz:f64,phase:f64,size:f64,}
pub fn leaf_init(direction:f64,seed:f64)->Leaf {
    return Leaf{life:3.5f64+raised.act_hash(seed,1f64,0f64),
        vx:direction*(0.15f64+raised.act_hash(seed,2f64,0f64)*0.22f64),
        vz:(raised.act_hash(seed,3f64,0f64)-0.5f64)*0.14f64,
        phase:raised.act_hash(seed,4f64,0f64)*r.pi()*2f64,
        size:0.9f64+raised.act_hash(seed,5f64,0f64)*0.65f64};
}

// KIT.acts.SEQUENCES use normalized times. Authored sequences need not be
// sorted: stop at the first future key, keeping the last equal-time pose.
record Hold {at:f64,name:String,}
pub fn hold(at:f64,name:String)->Hold {return Hold{at:at,name:name};}
pub fn sequence(kind:String)->List<Hold> {
    if kind=="windup" {
        return [hold(0f64,"idle"),hold(0.16f64,"anticipate"),hold(0.42f64,"windup"),
            hold(0.76f64,"anticipate"),hold(1f64,"idle")];
    }
    if kind=="attack" {
        return [hold(0f64,"windup"),hold(0.12f64,"attack"),hold(0.27f64,"reach"),hold(0.43f64,"attack"),
            hold(0.58f64,"recover"),hold(0.82f64,"anticipate"),hold(1f64,"idle")];
    }
    if kind=="hurt" {
        return [hold(0f64,"hurt"),hold(0.25f64,"recoil"),hold(0.43f64,"hurt"),
            hold(0.58f64,"recoil"),hold(0.79f64,"recover"),hold(1f64,"idle")];
    }
    if kind=="defeat" {return [hold(0f64,"hurt"),hold(0.25f64,"recoil"),hold(0.5f64,"defeat"),hold(1f64,"defeat")];}
    if kind=="dodge" {return [hold(0f64,"anticipate"),hold(0.25f64,"windup"),hold(0.65f64,"recover"),hold(1f64,"idle")];}
    if kind=="victory" {return [hold(0f64,"anticipate"),hold(0.2f64,"victory"),hold(1f64,"victory")];}
    return [];
}
pub fn poseAt(keys:List<Hold>,progress:f64)->Result<String,String> {
    if length(keys)==0 {return Err("Expected a non-empty pose sequence");}
    let count=poses.solo(keys.map(fn(q)=>q.at),progress);
    let index=if count==0 {0} else {count-1};
    return Ok(keys.at_or(index,hold(0f64,"")).name);
}

// Work timing is independent of the dense body clip's authored duration.
// The returned clock owns the preset so subsequent ticks cannot mix kinds.
record Clock {kind:String,duration:f64,contact:f64,state:reactions.State,}
record Step {clock:Clock,events:List<String>,}
fn start(kind:String,duration:f64,contact:f64,progress:f64)->Clock {
    return Clock{kind:kind,duration:duration,contact:contact,state:reactions.clock(duration,progress,contact,0.39f64)};
}
pub fn clock(kind:String,progress:f64)->Result<Clock,String> {
    if kind==""||kind=="work" {return Ok(start("work",3.4f64,0.515f64,progress));}
    if kind=="shoot" {return Ok(start(kind,2.4f64,0.58f64,progress));}
    if kind=="till" {return Ok(start(kind,2.4f64,0.52f64,progress));}
    if kind=="fight" {return Ok(start(kind,1.7f64,0.515f64,progress));}
    if kind=="chop" {return Ok(start(kind,2.5f64,0.515f64,progress));}
    if kind=="mine" {return Ok(start(kind,2.7f64,0.515f64,progress));}
    if kind=="harvest" {return Ok(start(kind,2.6f64,0.55f64,progress));}
    return Err(string_concat("unknown action ",kind));
}
pub fn phase(c:Clock)->f64 {return reactions.phase(c.state.time,c.duration);}
pub fn advance(c:Clock,dt:f64)->Step {
    let moved=reactions.tick(c.state,dt,c.duration,c.contact,0.39f64,0.045f64);
    return Step{clock:Clock{..c,state:moved.state},events:moved.events};
}
pub fn swingFollow(progress:f64,kind:String)->raised.Shape_swing_follow_0 {
    // The original indexes the follow table itself, including its two
    // numeric tuning fields. Kinds without an entry have no deflection.
    let extra=choose(kind=="delay",0.012f64,choose(kind=="decay",24f64,0f64));
    let gain=if kind==""||kind=="work" {1f64} else {
        choose(kind=="chop",0.82f64,choose(kind=="mine",0.58f64,choose(kind=="fight",0.55f64,extra)))
    };
    return raised.swing_follow(progress,kind,0.012f64,gain,24f64);
}
pub fn gait(cycle:f64,leg:f64)->raised.Shape_gait_0 {
    return raised.gait(cycle,leg,0.44f64);
}
