module Studio.AnimationRigTests;
import "../src/animation_rig.ink" as rig;
import "../src/geometry_quaternion.ink" as quat;
import "../src/geometry_math.ink" as m;

// SlateHexMotion.keySpan and blendQuat from e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
// JogToFlip keys 16 and 17 carry seconds, unwrapped pitch and a spare channel.
fn test_original_nonuniform_clip_span_preserves_the_pitch_channel()->Bool {
    let data:List<u32>=[0,0,0,1052389004,1070346204,0,1053151604,1071885266,0,1065353216,1086918619,0];
    let frame=rig.keySpan(data,3,0.376f64);
    return frame.index==1 && frame.first==3 && frame.last==6 &&
        m.abs(frame.amount-0.5440000419617099f64)<1e-14f64 &&
        m.abs(rig.channel(data,frame,1)-1.6950185051657765f64)<1e-14f64 &&
        rig.channel(data,frame,2)==0f64 && rig.keySpan(data,3,2f64).amount==1f64 &&
        rig.keySpan(data,3,-2f64).amount==0f64;
}
fn test_sampling_clamps_singletons_and_uses_the_last_key_at_a_cut()->Bool {
    let one:List<u32>=[0,1065353216];
    let data:List<u32>=[0,0,1056964608,0,1056964608,1065353216,1065353216,0];
    let cut=rig.keySpan(data,2,0.5f64);
    return rig.channel(one,rig.keySpan(one,2,0.85f64),1)==1f64 &&
        rig.keySpan([],3,0f64)==rig.keySpan(data,0,0f64) && cut.index==2 &&
        rig.channel(data,cut,1)==1f64 && rig.channel(data,rig.keySpan(data,2,0.75f64),1)==0.5f64;
}
fn test_rotation_rounds_once_at_the_typed_pose_boundary()->Bool {
    let a=quat.Q{x:0.023769157007336617f64,y:-0.10600064694881439f64,z:-0.0032437278423458338f64,w:0.994076669216156f64};
    let b=quat.Q{x:0.013574968092143536f64,y:-0.10461366921663284f64,z:-0.0032617738470435143f64,w:0.9944149255752563f64};
    let q=rig.blendRotation(a,b,0.5440000419617099f64);
    let opposite=quat.Q{x:-b.x,y:-b.y,z:-b.z,w:-b.w};
    return q==quat.Q{x:0.018223756924271584f64,y:-0.10524751245975494f64,z:-0.003253587521612644f64,w:0.9942737221717834f64} &&
        rig.blendRotation(a,opposite,0.5440000419617099f64)==q;
}
