module Studio.AnimationSkeletonTests;
import "../src/animation_skeleton.ink" as a;
import "../src/rig.ink" as r;
import "../src/actor_performance.ink" as performance;
import "../src/geometry_math.ink" as m;

fn channel(id:u32,t:r.Point,q:r.Matrix)->a.Channel {return a.Channel{part:id,axes:q,translation:t};}
// k1-stage.js, KIT.rig.fromGroups, set, child, at and apply, plus
// SplatFootprints.carryFrame from ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn hierarchy(s:a.Skeleton)->Bool {
    let j=r.point(1f64,2f64,3f64);
    let shell=a.Joint{part:1,parent:0,origin:r.point(0.2f64,0.5f64,0.1f64)};
    let foot=a.Joint{part:2,parent:1,origin:j};
    let cycle=a.hierarchy(s,[foot,a.Joint{..shell,parent:2}]).fold(fn(v)=>false,fn(e)=>e=="Joint cycle");
    let h=a.hierarchy(s,[foot,shell]).fold(fn(v)=>v,fn(e)=>a.Hierarchy{joints:[],order:[]});
    let parent=channel(1,r.point(-0.1f64,0.6f64,0.7f64),m.rot(r.identity().y,0.6f64));
    let child=channel(2,r.point(0.4f64,-0.5f64,0.3f64),m.rot(r.identity().x,-0.3f64));
    let q=a.pose(s,h,[child,parent]);
    let base=a.stage([1.0,2.0,-1.0,0.7,2.0,1.0,3.0,55.0,4.0,2.0,6.0,77.0,8.0,9.0,10.0,11.0],
        [2.0,-1.0,3.0,1.0,0.0,2.0]);
    let live=a.Stage{..base,data:buffer(base.data).set(7,99.0).freeze()};
    let next=a.apply(q,base,live,[],[]).fold(fn(v)=>v,fn(e)=>a.Live{skeleton:s,stage:live});
    let expected:List<f32>=[0.7395644188,0.9179192781,-0.3903900087,0.7,5.2553548813,2.7710437775,2.1878490448,99.0,
        5.3039498329,0.7883639932,1.4406963587,77.0,8.0,9.0,10.0,11.0];
    let frames:List<f32>=[3.43580532,-0.068775862,1.480038166,1.904182792,0.591040432,1.012304068];
    return cycle && a.part(q,"foot")==2 && q.palette.dirty==[0,1,1] && next.skeleton.palette.dirty==[0,0,0] &&
        a.at(q,2,j)==r.point(2.897258758544922f64,2.100000113248825f64,2.763502985239029f64) &&
        next.stage.rows==[1] && next.stage.data==expected && next.stage.brush==frames;
}
fn test_parent_space_is_rounded_before_child_attachment()->Bool {
    return a.bind(1,[a.range("shell",0,0),a.range("foot",0,1)]).fold(fn(s)=>hierarchy(s),fn(e)=>false);
}
fn ownership(s:a.Skeleton)->Bool {
    let q=a.assignGroup(s,a.Group{name:"toe",indices:[512,512]}).fold(fn(v)=>v,fn(e)=>s);
    let t=a.set(q,a.joint(1,r.identity(),r.zero(),r.point(2f64,1f64,3f64)));
    let base=a.stage(buffer_fill(513*16,0.0).freeze(),[]);
    let result=a.apply(t,base,base,[true],[false,true]).fold(fn(v)=>v,fn(e)=>a.Live{skeleton:s,stage:base});
    let bounds=a.box(t,base.data,1,fn(i)=>i>0);
    return q.binding.lists==[[],[0,1,2],[512]] && bounds.n==2 && bounds.c==r.zero() &&
        result.stage.rows==[1,1] && result.stage.data.at_or(0,1.0)==0.0 && result.stage.data.at_or(16,1.0)==0.0 &&
        result.stage.data.at_or(32,0.0)==2.0 && a.assign(q,0,[513]).fold(fn(v)=>false,fn(e)=>e=="Invalid rig splat index");
}
fn test_range_reassignment_skips_free_and_external_owners()->Bool {
    return a.bind(513,[a.range("leg",0,3),a.Group{name:"leg",indices:[512]}]).fold(fn(s)=>ownership(s),fn(e)=>false);
}

// Original kc-data.partMotion with a parent bob, a looped linear squash,
// explicit child socket displacement, and a noncommuting Euler overlay.
fn animated(s:a.Skeleton)->Bool {
    let root=a.Joint{part:1,parent:0,origin:r.point(0.5f64,0.25f64,0.2f64)};
    let arm=a.Joint{part:2,parent:1,origin:r.point(0.4f64,1f64,0.3f64)};
    let h=a.hierarchy(s,[root,arm]).fold(fn(q)=>q,fn(e)=>a.Hierarchy{joints:[],order:[]});
    let keys=[m.Key{time:0f64,value:0f64,curve:""},m.Key{time:0.5f64,value:0.21f64,curve:"linear"},m.Key{time:1f64,value:0f64,curve:""}];
    let tracks=[a.Track{..a.track(1,"bob"),amount:0.25f64,period:2f64},
        a.Track{..a.track(1,"turn"),axis:r.point(0f64,2f64,0f64),amount:0.5f64,period:1.6f64,phase:0.1f64},
        a.Track{..a.track(2,"spin"),speed:-0.6f64,axis:r.identity().x},a.Track{..a.track(2,"squash"),keys:keys},
        a.Track{..a.track(2,"bob"),amount:99f64}];
    let extra=a.Override{part:2,orientation:m.rot(r.identity().y,0.4f64),translation:r.point(0.4f64,-0.2f64,0.3f64),
        rotation:r.point(-0.2f64,0.6f64,0.25f64),scale:1.1f64};
    let result=a.perform(s,h,1.25f64,tracks,[extra]);
    let expected:List<f32>=[1.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,
        0.9429544806,0.0,-0.3329217434,0.0,1.0,0.0,0.3329217434,0.0,0.9429544806,0.0951071158,-0.1767766923,-0.1550517529,
        0.830560565,-0.632412493,0.185719222,0.0625734925,0.546729565,1.05696368,-0.6334638,-0.775176287,
        0.347910941,0.894190133,-0.265624762,1.60124683];
    return result.palette.matrices==expected;
}
fn test_motion_and_pose_order_matches_authoring()->Bool {
    return a.bind(0,[a.range("root",0,0),a.range("arm",0,0)]).fold(fn(s)=>animated(s),fn(e)=>false);
}

// KIT.performanceMotion.stride(.65,2,.5,.3,.04) driving a named joint.
// The planted sample must rebase on the original heel, with no residual
// roll or accumulated translation from the previous swing.
fn heel(s:a.Skeleton)->Bool {
    let data:Buffer<f32>=buffer_fill(48,0.0);
    let base=a.stage(data.set(16,3.0).set(17,2.0).set(18,1.0).set(32,7.0).freeze(),[]);
    let origin=r.point(3f64,2f64,1f64);
    let f=performance.stride(0.65f64,2f64,0.5f64,0.3f64,0.04f64);
    let high=a.joint(1,m.rot(r.identity().x,f.roll),origin,r.add(origin,r.point(0f64,f.height,f.z)));
    let prior=a.Live{skeleton:s,stage:base};
    let raised=a.apply(a.set(s,high),base,base,[],[]).fold(fn(v)=>v,fn(e)=>prior);
    let planted=performance.stride(1f64,2f64,0.5f64,0.3f64,0.04f64);
    let flat=a.joint(1,r.identity(),origin,r.add(origin,r.point(0f64,planted.height,planted.z)));
    let down=a.apply(a.set(raised.skeleton,flat),base,raised.stage,[],[]).fold(fn(v)=>v,fn(e)=>prior);
    return m.abs(f.roll-0.3528846320116372f64)<1e-12f64 &&
        m.abs(f64_from_f32(raised.stage.data.at_or(17,0.0))-2.2402095395609895f64)<1e-6f64 &&
        m.abs(f64_from_f32(raised.stage.data.at_or(18,0.0))-0.592f64)<1e-6f64 &&
        down.stage.data==buffer(base.data).set(18,1.5).freeze();
}
fn test_named_heel_rebases_after_swing_inside_a_larger_stage()->Bool {
    return a.bind(3,[a.range("heel",1,1)]).fold(fn(s)=>heel(s),fn(e)=>false);
}
