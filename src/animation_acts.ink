module StudioAnimationActs;
import "animation_raised.ink" as raised;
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
