module Studio.AnimationRetargetClipTests;
import "../src/animation_retarget_profile.ink" as p;
import "../src/rig.ink" as r;
import "../src/animation_playback.ink" as play;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_pose.ink" as live;
import "../src/deform_splats.ink" as d;
import "../src/geometry_math.ink" as m;
import "../src/animation_retarget_clip.ink" as ret;
import "../src/animation_motion_layers.ink" as motion;
import "../src/animation_clip.ink" as clip;
import "../src/animation_timing.ink" as timing;
fn rig(other:Bool)->p.Spec {
    let shin=if other {r.point(2f64,0f64,0f64)} else {r.point(0f64,-1f64,0f64)};
    let names=["hips","leftThigh","leftShin","rightThigh","rightShin"];
    let parts=names.map_indexed(fn(i)=>fn(name)=>p.Part{name:name,pivot:if i==2 || i==4 {shin} else {r.zero()}});
    return p.Spec{..p.spec(parts),forward:if other {r.identity().x} else {r.identity().z}};
}
fn test_bind()->Bool {
    return p.profile("biped").fold(fn(a)=>p.readRig(a,rig(false)).fold(fn(b)=>length(b.missing)==14,fn(e)=>false),fn(e)=>false);
}
// ee23e527 kh-animate + phh-motion-retarget with the biped pivots above.
fn key(time:f64,values:List<f64>)->timing.Key {return timing.Key{..timing.key(time,values),curve:"linear"};}
fn plan(travel:String)->Result<ret.Plan,String> {
    let a=p.profile("biped")?;
    let zero=key(0f64,[0f64,0f64,0f64]);
    let pos=clip.Track{part:0,channel:"pos",keys:[zero,key(1f64,[1f64,2f64,3f64])]};
    let rot=clip.Track{part:1,channel:"rot",keys:[zero,key(1f64,[0f64,0f64,240f64])]};
    let scale=clip.Track{part:1,channel:"scale",keys:[key(0f64,[2f64,3f64,4f64])]};
    let show=clip.Track{part:0,channel:"show",keys:[timing.Key{..key(0f64,[1f64]),curve:"step"},key(0.7f64,[0f64])]};
    let c=clip.clip("cross",1f64,false,[pos,rot,scale,show]);
    return ret.create(motion.source(c),a,rig(false),rig(true),travel);
}
fn sample(travel:String,expected:List<f64>)->Result<Bool,String> {
    let a=plan(travel)?;
    let v=ret.sample(a,0.5f64)?;
    let y=clip.get(v,1,"rot",[]).at_or(1,0f64);
    return Ok(a.status=="ready" && clip.get(v,0,"pos",[])==expected && clip.get(v,1,"scale",[])==[3f64,4f64,2f64] &&
        y>59.999999f64 && y<60.000001f64 && clip.get(v,0,"show",[])==[1f64]);
}
fn test_scaled()->Bool {return sample("scaled",[3f64,2f64,-1f64]).fold(fn(v)=>v,fn(e)=>false);}
fn test_unscaled()->Bool {return sample("unscaled",[1.5f64,1f64,-0.5f64]).fold(fn(v)=>v,fn(e)=>false);}
fn test_in_place()->Bool {return sample("in-place",[0f64,2f64,0f64]).fold(fn(v)=>v,fn(e)=>false);}
fn baked()->Result<Bool,String> {
    let a=plan("scaled")?;
    let b=ret.bake(a,2f64)?;
    let turn=clip.get(clip.sample(b.clip,1f64),1,"rot",[]).at_or(1,0f64);
    let show=clip.get(clip.sample(b.clip,0.7f64),0,"show",[]);
    return Ok(b.frames==7 && b.clip.tracks.map(fn(t)=>length(t.keys))==[7,7,7,1] && turn>239.99999f64 &&
        turn<240.00001f64 && show==[0f64] && clip.get(clip.sample(b.clip,0.6999999f64),0,"show",[])==[1f64]);
}
fn test_baked_continuity()->Bool {return baked().fold(fn(x)=>x,fn(e)=>false);}
fn parts(other:Bool)->Result<List<play.Part>,String> {
    let spec=rig(other);
    let w=d.World{data:buffer_fill(80,0.0).freeze(),frames:[],rows:[]};
    let o=skin.slices(1);
    let shin=spec.parts.at_or(2,p.Part{name:"",pivot:r.zero()}).pivot;
    let root=play.part(w,[0],o,5,Some(r.zero()),None)?;
    let left=play.part(w,[1],o,0,Some(r.zero()),None)?;
    let knee=play.part(w,[2],o,1,Some(shin),None)?;
    let right=play.part(w,[3],o,0,Some(r.zero()),None)?;
    let end=play.part(w,[4],o,3,Some(shin),None)?;
    return Ok([root,left,knee,right,end]);
}
fn landmarks()->Result<Bool,String> {
    let a=plan("scaled")?;
    let from=parts(false)?;
    let to=parts(true)?;
    let points=ret.landmarks(a,0.5f64,from,to)?;
    let none=ret.Marker{role:0,point:r.zero()};
    let u=points.source.at_or(2,none).point;
    let v=points.dest.at_or(2,none).point;
    return Ok(m.dist(u,r.point(3.098076211353316f64,2.5f64,1.5f64))<1e-10f64 &&
        m.dist(v,r.point(0f64,2f64,-6.196152422706632f64))<1e-10f64 &&
        points.dest.at_or(4,none).point==r.point(5f64,2f64,-1f64));
}
fn test_puppet_landmarks()->Bool {return landmarks().fold(fn(v)=>v,fn(e)=>false);}
fn rejected()->Result<Bool,String> {
    let s=rig(false);
    let a=p.profile("biped")?;
    let c=motion.source(clip.clip("missing",1f64,false,[clip.Track{part:0,channel:"stretch",keys:[key(0f64,[1f64])]}]));
    let partial=ret.create(c,a,s,s,"scaled")?;
    let absent=ret.create(c,a,s,p.Spec{..s,roles:Some([])},"scaled")?;
    let alias=p.Spec{..s,roles:Some([p.entry("hips","hips"),p.entry("leftThigh","hips")])};
    let badUnit=ret.create(c,a,s,p.Spec{..s,unit:Some(2f64)},"scaled");
    let mirror=clip.Value{part:0,channel:"turn",v:[-1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64]};
    return Ok(partial.status=="partial" && partial.skipped.map(fn(v)=>v.reason)==["unsupported-channel"] &&
        absent.status=="unsupported" && badUnit.fold(fn(v)=>false,fn(e)=>true) &&
        p.readRig(a,alias).fold(fn(v)=>false,fn(e)=>true) && ret.convert(partial,[mirror],[]).fold(fn(v)=>false,fn(e)=>true) &&
        ret.bake(partial,241f64).fold(fn(v)=>false,fn(e)=>true));
}
fn test_report_and_invalid_inputs()->Bool {return rejected().fold(fn(v)=>v,fn(e)=>false);}
fn test_builtin_roles()->Bool {
    return ["biped","avian","quadruped","serpentine"].map(fn(id)=>p.profile(id).fold(fn(a)=>length(a.roles),fn(e)=>0))==[19,18,22,6];
}
fn rendered()->Result<Bool,String> {
    let a=plan("scaled")?;
    let b=ret.bake(a,2f64)?;
    let to=parts(true)?;
    var data:Buffer<f32>=buffer_fill(80,0.0);
    for i in 0..5 {
        let q=i*16;
        let x=if i==2 || i==4 {2.0} else {0.0};
        data=data.set(q,x).set(q+3,1.0).set(q+4,1.0).set(q+8,1.0).set(q+10,1.0);
    }
    let actor=play.create(d.World{data:data.freeze(),frames:[],rows:[]},to,false)?;
    let frame=play.update(actor,b.clip,0.5f64,0.5f64,[])?;
    let rows=live.posed(frame.draw.display);
    return Ok(rows.at_or(34,0.0)== -6.196152 && rows.at_or(64,0.0)==5.0);
}
fn test_baked_puppet_skin()->Bool {return rendered().fold(fn(v)=>v,fn(e)=>false);}
