module StudioAnimationBlockingTests;
import "../src/animation_blocking.ink" as b;
import "../src/animation_clip.ink" as c;
fn channel(name:String,v:List<f64>)->c.Value {return c.Value{part:0,channel:name,v:v};}
fn shelf()->List<b.Asset> {
    let plant=[channel("rot",[0f64,170f64,0f64]),channel("scale",[2f64])];
    let lift=[channel("rot",[0f64,-170f64,0f64]),channel("scale",[1f64,2f64,3f64]),channel("pos",[4f64,0f64,0f64])];
    return [b.Asset{id:"plant",name:"plant",values:plant},b.Asset{id:"lift",name:"lift",values:lift}];
}
fn story()->Result<b.Story,String> {
    let keys=[b.storyPose(2f64,"lift"),b.breakdown(1f64,0.25f64),b.storyPose(0f64,"plant"),b.breakdown(1.5f64,0.75f64)];
    return b.create(shelf(),keys,None,30f64);
}
fn check(s:b.Story)->Bool {
    let v=c.sampleAt(s.motion,1.25f64,true,false);
    let step=c.sampleAt(s.stepped,1.25f64,true,false);
    return s.markers.map(fn(k)=>k.name)==[Some("plant"),Some("Breakdown"),Some("Breakdown"),Some("lift")]&&
        c.get(v,0,"rot",[])==[0f64,180f64,0f64]&&c.get(v,0,"scale",[])==[1.5f64,2f64,2.5f64]&&
        c.get(v,0,"pos",[])==[2f64,0f64,0f64]&&c.get(step,0,"rot",[])==[0f64,175f64,0f64]&&c.get(step,0,"scale",[])==[1.75f64,2f64,2.25f64];
}
fn test_story()->Bool {return story().fold(fn(s)=>check(s),fn(e)=>false);}
fn hold(s:b.Story)->Bool {
    let h=b.heldClip(c.Clip{..s.motion,loop:true});
    let frame=b.sample(h,1.99f64,[channel("show",[1f64])]);
    return c.get(frame,0,"rot",[])==[0f64,185f64,0f64]&&c.get(frame,0,"show",[])==[1f64]&&
        c.get(b.sample(h,2f64,[]),0,"rot",[])==[0f64,190f64,0f64]&&c.get(b.sample(h,-1f64,[]),0,"pos",[])==[0f64,0f64,0f64];
}
fn test_held_source_time()->Bool {return story().fold(fn(s)=>hold(s),fn(e)=>false);}
fn test_reject()->Bool {
    let a=b.storyPose(1f64,"plant");
    return b.create(shelf(),[a,a],None,30f64)==Err("Duplicate time or unbounded breakdown")&&
        b.create(shelf(),[b.breakdown(0f64,0.5f64),a],None,30f64)==Err("Duplicate time or unbounded breakdown")&&
        b.create(shelf(),[a],Some(0.5f64),30f64)==Err("Invalid pose, landmark or duration");
}
fn poseShelf()->Result<Bool,String> {
    let s=b.shelf([],[b.Pair{left:1,right:0}])?;
    let rows=[channel("pos",[2f64,3f64,4f64]),channel("rot",[1f64,10f64,30f64]),channel("twist",[4f64])];
    let saved=b.save(s,b.Asset{id:"reach",name:"Reach",values:rows})?;
    let base=[c.Value{part:1,channel:"rot",v:[1f64,-20f64,0f64]},c.Value{part:2,channel:"show",v:[1f64]}];
    let pose=b.apply(saved,"reach",base,Some([1]),0.5f64,true)?;
    return Ok(c.get(pose,1,"pos",[])==[-1f64,1.5f64,2f64]&&c.get(pose,1,"rot",[])==[1f64,-15f64,-15f64]&&
        c.get(pose,1,"twist",[])==[-2f64]&&c.get(pose,2,"show",[])==[1f64]&&b.remove(saved,"reach")==s&&
        b.apply(saved,"reach",base,Some([0]),0f64,true)==Err("Unknown pose part"));
}
fn test_pose_shelf()->Bool {return poseShelf()==Ok(true);}
