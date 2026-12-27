module Studio.ActorPerformanceTests;

import "../src/actor_performance.ink" as p;
import "../src/animation_motion.ink" as motion;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
// actors/performance.js and the pumpkin roll spring at e1d8ce65,
// sampled against Studio k2-performance.js at ee23e527.
fn wobble(s:p.Style,prior:p.Spring,roll:f64,recoil:f64,dt:f64)->p.Spring {
    let limit=p.limitFor(s,"roll").fold(fn(v)=>v,fn(unit)=>0f64);
    return p.step(prior,roll-0.18f64*recoil,dt,4.62f64/s.weight,0.96f64-0.40f64*s.elasticity,limit);
}
fn test_pumpkin_style_preserves_above_unit_gains_and_bounded_follow_through()->Bool {
    let s=p.style(1.43f64,1.34f64,1.14f64,1.19f64,1.29f64,[p.Limit{name:"roll",value:0.38f64}]);
    let a=wobble(s,p.spring(0f64),0.195f64,0.44f64,0.016f64);
    let b=wobble(s,a,-0.27f64,0.1f64,0.032f64);
    let c=wobble(s,b,0.9f64,0f64,0.06f64);
    let d=wobble(s,c,0f64,0f64,0.06f64);
    let e=wobble(s,d,0f64,0f64,0.016f64);
    return s.exaggeration==1.43f64 && s.anticipation==1.19f64 && s.followThrough==1.29f64 &&
        near(a.at,0.006151430976418848f64) && near(b.at,-0.03317510653635186f64) &&
        near(c.at,0.3680307720228966f64) && d.at==0.38f64 && near(d.v,-4.853951167316649f64) &&
        near(e.at,0.29556853517803144f64);
}
fn test_limits_follow_the_named_channels_of_each_actor()->Bool {
    let s=p.style(1.32f64,1.1f64,0.91f64,1.22f64,1.26f64,[
        p.Limit{name:"knee",value:0.23f64},p.Limit{name:"bank",value:0.206f64},p.Limit{name:"drop",value:0.081f64}]);
    return p.limitFor(s,"bank")==Some(0.206f64) && p.limitFor(s,"drop")==Some(0.081f64) &&
        p.limitFor(s,"roll").fold(fn(value)=>false,fn(unit)=>true);
}
fn test_pulse()->Bool {
    return p.pulse(-1f64,0f64,2f64,6f64)==0f64 && p.pulse(1f64,0f64,2f64,6f64)==0.5f64 &&
        p.pulse(2f64,0f64,2f64,6f64)==1f64 && p.pulse(4f64,0f64,2f64,6f64)==0.5f64 &&
        p.pulse(7f64,0f64,2f64,6f64)==0f64;
}
fn test_accent_holds_contacts()->Bool {
    return near(p.accent(0.5f64,0.35f64,2f64),0.5f64) &&
        near(p.accent(0.125f64,2f64,2f64),0.125f64-0.92f64/(2f64*r.tau())) &&
        near(p.accent(0.125f64,-2f64,2f64),0.125f64+0.92f64/(2f64*r.tau()));
}
fn test_spring_hertz_and_hold()->Bool {
    let q=p.step(p.spring(0f64),1f64,0.25f64,1f64,0f64,9f64);
    let hold=p.step(q,10f64,0f64,1f64,0.75f64,0.25f64);
    let reverse=p.step(q,0f64,-0.5f64,1f64,0.75f64,0.25f64);
    return near(q.at,1f64) && near(q.v,r.tau()) && hold.at==q.at && hold.v==q.v &&
        reverse.at==q.at && reverse.v==q.v && p.spring(q.at).v==0f64;
}
fn test_spring_stops_only_outward_motion()->Bool {
    let a=p.step(p.spring(0f64),1f64,0.25f64,1f64,0f64,0.5f64);
    let b=p.step(p.spring(0f64),-1f64,0.25f64,1f64,0f64,0.5f64);
    let c=p.step(p.spring(0f64),1f64,0.75f64,1f64,0f64,0.5f64);
    return a.at==0.5f64 && a.v==0f64 && b.at== -0.5f64 && b.v==0f64 &&
        c.at==0.5f64 && near(c.v,-r.tau());
}
fn test_spring_critical()->Bool {
    let q=p.step(p.spring(0f64),1f64,1f64/r.tau(),1f64,1f64,1f64);
    return near(q.at,0.26424111765711533f64) && near(q.v,r.tau()/2.718281828459045f64);
}

// SlatePerformance.loose is measured in seconds from the arrow release.
fn test_release_overshoot()->Bool {
    let keys=[p.key(0f64,0f64,"smooth"),p.key(0.037f64,1f64,"smooth"),
        p.key(0.068f64,0.68f64,"smooth"),p.key(0.143f64,-0.196f64,"smooth"),
        p.key(0.207f64,0.052f64,"smooth"),p.key(0.25f64,0f64,"")];
    return p.curve(keys,false).fold(fn(c)=>p.sample(c,-1f64)==0f64 && near(p.sample(c,0.0185f64),0.5f64) &&
        p.sample(c,0.037f64)==1f64 && near(p.sample(c,0.1055f64),0.242f64) &&
        p.sample(c,0.143f64)== -0.196f64 && p.sample(c,0.35f64)==0f64,fn(issue)=>false);
}
fn test_curve_outgoing_ease()->Bool {
    let keys=[p.key(0f64,1f64,"in-quad"),p.key(1f64,3f64,""),p.key(2f64,5f64,"linear")];
    return p.curve(keys,false).fold(fn(c)=>p.sample(c,-1f64)==1f64 && near(p.sample(c,0.5f64),1.5f64) &&
        near(p.sample(c,1.25f64),3.3125f64) && p.sample(c,3f64)==5f64,fn(issue)=>false);
}
fn test_curve_bezier_controls()->Bool {
    let a=p.Key{at:0f64,value:0f64,ease:"bezier",bezier:[0f64,0f64,1f64,0f64]};
    // At the midpoint of this symmetric time curve the value is t cubed.
    return p.curve([a,p.key(1f64,1f64,"")],false).fold(
        fn(c)=>m.abs(p.sample(c,0.5f64)-0.125f64)<1e-6f64,fn(issue)=>false);
}
fn test_curve_wraps_relative_to_first_key()->Bool {
    let keys=[p.key(2f64,-1f64,"linear"),p.key(3f64,2f64,"out-cubic"),p.key(6f64,-1f64,"")];
    return p.curve(keys,true).fold(fn(c)=>near(p.sample(c,-1.5f64),0.5f64) &&
        near(p.sample(c,6.5f64),0.5f64) && p.sample(c,6f64)== -1f64 &&
        near(p.sample(c,4.5f64),-0.625f64),fn(issue)=>false);
}
fn invalid(keys:List<p.Key>,loop:Bool)->Bool {
    return p.curve(keys,loop).fold(fn(c)=>false,fn(issue)=>true);
}
fn test_invalid_curves()->Bool {
    let a=p.key(0f64,0f64,"");
    let b=p.key(1f64,1f64,"");
    return invalid([],false) && invalid([a],false) && invalid([a,a],false) &&
        invalid([a,b,a],false) && invalid([a,b],true) &&
        invalid([a,p.key(f64_from_bits(9218868437227405312),0f64,"")],false) &&
        invalid([a,p.key(1f64,f64_from_bits(9221120237041090560),"")],false);
}

fn foot(t:f64,curl:f64)->p.Stride {return p.stride(t,2f64,0.5f64,0.3f64,curl);}
fn test_stride_contact_and_liftoff()->Bool {
    let start=foot(1f64,0.04f64);
    let planted=foot(-0.875f64,0.04f64);
    let lift=foot(0.5f64,0.04f64);
    return start.z==0.5f64 && planted.z==0.25f64 && planted.swing<0f64 &&
        planted.height==0f64 && planted.roll==0f64 && lift.z== -0.5f64 && lift.swing==0f64;
}
fn test_stride_heel_curl_and_arch()->Bool {
    let mid=foot(0.75f64,0f64);
    return near(foot(0.65f64,0f64).z-foot(0.65f64,0.04f64).z,0.04f64) &&
        near(mid.height,0.3f64) && near(mid.roll,0.21f64) && near(mid.z,0f64) &&
        near(mid.swing,0.5f64) && foot(0.625f64,0f64).height>foot(0.875f64,0f64).height;
}
fn test_reach_and_drop_limits()->Bool {
    return near(p.reach(0.05f64,0.05f64,0f64),0.099f64) &&
        p.drop(r.point(1f64,1f64,0f64),r.zero(),0.3f64,0.08f64)==0.08f64 &&
        p.drop(r.point(0f64,0.2f64,0f64),r.zero(),0.5f64,0.08f64)==0f64 &&
        near(p.drop(r.point(0f64,0.45f64,0.3f64),r.zero(),0.5f64,0.08f64),0.05f64);
}
fn test_hip_before_two_bone_ik()->Bool {
    let span=p.reach(0.5f64,0.5f64,r.pi()/3f64);
    let hip=r.point(0f64,1f64,0f64);
    let delta=p.drop(hip,r.zero(),span,0.2f64);
    let root=r.point(0f64,hip.y-delta,0f64);
    let leg=motion.ik2(root,r.zero(),0.5f64,0.5f64,r.point(0f64,0f64,1f64));
    return near(root.y,sqrt(0.75f64)) && !leg.clamped && near(leg.mid.z,0.25f64) &&
        near(m.dist(root,leg.mid),0.5f64) && near(m.dist(leg.mid,leg.tip),0.5f64);
}
fn test_bow_grip_scales_both_segments_before_ik()->Bool {
    let shoulder=r.zero();
    let wrist=r.point(0f64,0f64,0.3f64);
    let destination=m.lerp(wrist,r.point(0f64,0f64,0.7f64),0.5f64);
    let extension=r.min(1.144f64,r.max(1f64,m.dist(shoulder,destination)/(0.21f64+0.2f64-0.004f64)));
    let pole=r.point(0.91f64,-0.691f64+0.284f64,-0.118f64);
    let arm=motion.ik2(shoulder,destination,0.21f64*extension,0.2f64*extension,pole);
    return arm.clamped && arm.mid.x>0f64 && arm.mid.y<0f64 &&
        near(m.dist(shoulder,arm.mid),0.24024f64) && near(m.dist(arm.mid,arm.tip),0.2288f64) &&
        near(arm.tip.z,0.46804f64);
}
// SlateHexMotion's open right hand uses these two rest lengths. The
// original KIT.ik2 works in rig units before applying Hex's 1.87 scale.
fn glove(goal:r.Point)->motion.Limb {
    let span=0.234241781089f64;
    let forearm=0.104808118038f64;
    let hand=motion.ik2(r.zero(),r.scale(goal,span),span-forearm,forearm,r.point(-0.42f64,-1f64,-0.32f64));
    return motion.Limb{..hand,mid:r.scale(hand.mid,1.87f64),tip:r.scale(hand.tip,1.87f64)};
}
fn test_dash_glove_and_counterbalance_follow_the_same_elbow_pole()->Bool {
    let run=glove(r.point(-0.59f64,-0.14f64,0.73f64));
    let perch=glove(r.point(0.216f64,-0.416f64,0.781f64));
    return !run.clamped && !perch.clamped &&
        m.dist(run.tip,r.point(-0.2584389570754937f64,-0.061324498289100214f64,0.31976345536459394f64))<1e-10f64 &&
        m.dist(run.mid,r.point(-0.1638640638836756f64,-0.09409363368126006f64,0.15125732411780055f64))<1e-10f64 &&
        m.dist(perch.tip,r.point(0.09461494021746888f64,-0.1822213663447549f64,0.34210309402705186f64))<1e-10f64 &&
        m.dist(perch.mid,r.point(0.018303567113371125f64,-0.17925768020055807f64,0.16160286182841754f64))<1e-10f64;
}
fn test_riding_the_slope_clamps_the_open_wrist_inside_its_physical_span()->Bool {
    let surf=glove(r.point(-0.649f64,-0.614f64,-0.604f64));
    let folded=glove(r.zero());
    return surf.clamped && folded.clamped &&
        m.dist(surf.tip,r.point(-0.2624825084867514f64,-0.24832705733569402f64,-0.2442826427211061f64))<1e-10f64 &&
        m.dist(surf.mid,r.point(-0.13817173663023014f64,-0.15377473089678298f64,-0.1258798028489962f64))<1e-10f64 &&
        near(folded.tip.y,-0.04791976917431003f64);
}
