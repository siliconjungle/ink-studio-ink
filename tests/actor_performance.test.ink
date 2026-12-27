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

fn test_delayed_track_crosses_loop_independently_and_respects_steps()->Bool {
    let c=p.Curve{loop:true,keys:[p.key(2f64,0f64,"step"),p.key(3f64,1f64,"smooth"),p.key(4f64,0f64,"")]};
    let wrap=p.samplePair(c,2.02f64,0.27f64);
    let back=p.samplePair(c,-1f64,0.01f64);
    let end=p.samplePair(p.Curve{..c,loop:false},5f64,4f64);
    return near(wrap.current,0f64) && near(wrap.delayed,0.15625f64) &&
        back.current==1f64 && back.delayed==0f64 && end.current==0f64 && end.delayed==0f64;
}
// editor/objects.js jack and actors/deformation.js pumpkin at e1d8ce65.
// Two successive 16 ms spring steps with the second track running at 132%.
fn test_attack_replaces_primary_track_only()->Bool {
    let c=p.Curve{loop:true,keys:[p.key(0f64,1f64,"smooth"),p.key(0.53f64,1.03f64,"smooth"),
        p.key(0.70f64,0.985f64,"smooth"),p.key(0.88f64,1.13f64,"smooth"),p.key(3.15f64,1f64,"smooth")]};
    let a=p.samplePair(c,0.6907614057734608f64,0.083f64);
    let b=p.samplePair(c,0.7118814057734608f64,0.083f64);
    let t=p.Follow{hz:2.98f64,damping:0.54f64,limit:0.36f64,turn:0.65f64,rebound:0.44f64,base:0.88f64,tip:0.17f64};
    let first=p.follow(p.spring(0f64),0.13338f64,0.016f64,t);
    let second=p.follow(first,0.26f64,0.016f64,t);
    let q=p.bands(t,first,0.13338f64,p.Samples{..a,current:0.70683f64});
    let r2=p.bands(t,second,0.26f64,p.Samples{..b,current:1.31f64});
    return near(a.current,0.985384256491567f64) && near(a.delayed,1.0103671997294854f64) &&
        near(b.current,0.9868119050276094f64) && near(b.delayed,1.002037265356195f64) &&
        near(first.at,0.005349587323375704f64) && near(second.v,1.635196355720093f64) &&
        near(q.bend,-0.21677613612077934f64) && near(q.tipDelta,0.0017624239540125197f64) &&
        near(q.baseDelta,-0.2579896f64) && near(r2.bend,-0.017868551061100912f64) &&
        near(r2.tipDelta,0.00034633511055316425f64) && near(r2.baseDelta,0.2728f64);
}

// EnemyHurt.bend with a .43 m pivot, sampled at a point on the crown.
// This uses the unquantized reference transform for the expected point.
fn test_secondary_parent_turn_preserves_tip_and_cavity_direction()->Bool {
    let word=p.packTilt(0.975295461063655f64,0.220904421930918f64,0.374f64,
        0.156476190476f64+1.1604015097616f64,0.43f64);
    let t=p.readTilt(word);
    let q=r.point(0.025f64,0.89f64-t.height,-0.02f64);
    let at=r.apply(m.rot(t.axis,t.angle),q);
    let back=r.apply(m.rot(t.axis,-t.angle),at);
    return word==1453890425 && near(t.height,0.43f64) &&
        m.dist(at,r.point(0.4446407347782709f64,0.088712364528705f64,-0.08396269025921935f64))<0.0004f64 &&
        m.dist(back,q)<1e-9f64;
}
fn test_secondary_turn_axes_and_independent_deformation_lanes()->Bool {
    let b=p.Bands{bend:-0.21677613612077934f64,tipDelta:0.0017624239540125197f64,baseDelta:-0.2579896f64};
    let word=p.packBands(b);
    let q=p.readBands(word);
    var ok:Bool=true;
    for i in 0..4096 {
        let pose=p.readTilt(i|2097152);
        ok=ok && p.packTilt(-pose.axis.z,pose.axis.x,0f64,pose.angle,0f64)==(i|2097152);
    }
    return ok && word==3186642500 && m.abs(q.bend-b.bend)<0.000245f64 &&
        m.abs(q.tipDelta-b.tipDelta)<0.000245f64 && m.abs(q.baseDelta-b.baseDelta)<0.000123f64 &&
        p.packTilt(0f64,0f64,1f64,0.2f64,0.43f64)==0 &&
        p.packTilt(0f64,1f64,0f64,-0.25f64,0f64)==2099200 &&
        p.packTilt(0f64,1f64,0f64,0.25f64,0f64)==2097152;
}

// SlatePortraits.kine at e1d8ce65. Reference points use the original
// nested Z then X rotations and linear skin weights from SlateFormRig.
fn tail(point:r.Point,t:f64,pace:f64,run:f64,phase:f64)->r.Point {
    let x=p.overlay(p.wave(0.075f64,t*2.01f64),p.wave(0.081f64*run,r.tau()*phase));
    let z=p.wave(0.108f64+0.167f64*r.max(0f64,m.sin(t*1.35f64)),t*3.92f64);
    return p.wavePoint(point,r.point(0.029f64,0.69f64,-0.467f64),r.point(0.008f64,-0.09f64,-0.025f64),
        6,5f64*r.sat((0.713f64-point.y)/0.491f64),0.54f64,x,z,0.108f64*pace);
}
fn test_wave_chain_at_rest_and_between_running_joints()->Bool {
    let tuft=tail(r.point(0.069f64,0.213f64,-0.6f64),2.022680800571107f64,0f64,0f64,0f64);
    let mid=tail(r.point(0.061f64,0.352f64,-0.568f64),1.48f64,1f64,1f64,0.375f64);
    let tip=tail(r.point(0.069f64,0.222f64,-0.614f64),5.35f64,0.7f64,0.4f64,0.2f64);
    return m.dist(tuft,r.point(0.21853261124666276f64,0.2503913567126593f64,-0.5867119721479703f64))<1e-9f64 &&
        m.dist(mid,r.point(-0.0690676777971126f64,0.4782528688419742f64,-0.7013050286990072f64))<1e-9f64 &&
        m.dist(tip,r.point(0.2947892323807386f64,0.36164409292608435f64,-0.682206684230183f64))<1e-9f64;
}

// SlateSporeWalk.bindFeet and SlateCorsair.rig, in their respective
// local units. Both targets lie past the solver's reserved straight leg.
fn test_support_drop_retains_the_loaded_side()->Bool {
    let hip=r.point(0.114f64,0.215f64,-0.008f64);
    let ankle=r.point(0.14f64,0.048f64,0.056f64);
    let a=p.supportDrop(0f64,hip,ankle,0.08969392398596461f64,0.08670063436907484f64,0.19f64,0.048f64,1f64);
    let b=p.supportDrop(a,hip,ankle,0.08969392398596461f64,0.08670063436907484f64,0.19f64,0.048f64,0.5f64);
    let peg=p.supportDrop(0f64,r.point(0.081f64,0.293f64,0.024f64),r.point(0.105f64,0.125f64,0.079f64),
        0.11635291143757426f64,0.06159545437773797f64,0.094f64,0.049f64,1f64);
    return near(a,0.005781976502131303f64) && b==a && near(peg,0.0015376193708934172f64);
}
fn test_spore_stride_preserves_two_contacts_and_delays_each_wrist()->Bool {
    return near(p.accent(0.125f64,0.21f64,2f64)*r.tau(),0.6803981633974483f64) &&
        near(p.accent(0.305f64,0.21f64,2f64)*r.tau(),1.9833010376133862f64) &&
        near(p.accent(0.805f64,0.21f64,2f64)*r.tau(),5.12489369120318f64);
}
// SlateGreenhood.pivot on Pip's inclined sole (rebirth-support-drop.mjs).
fn test_sole_roll_switches_between_flexible_toe_and_heel()->Bool {
    let foot=r.point(0.069f64,0.058f64,-0.038f64);
    let a=p.rolledAnkle(foot,0.058f64,0.048f64,0.107f64,0.07f64,0.47f64,0.778f64,0.16f64,0.121f64,0.43f64);
    let b=p.rolledAnkle(foot,0.058f64,0.048f64,0.107f64,0.07f64,0.47f64,0.778f64,0.16f64,0.121f64,-0.19f64);
    return near(a.x,0.072061304430f64) && near(a.y,0.084382432445f64) && near(a.z,-0.012823556684f64) &&
        near(b.x,0.067746032065f64) && near(b.y,0.067801777449f64) && near(b.z,-0.048312745220f64);
}
fn test_straight_boot_pressure_eases_after_the_limit()->Bool {
    return p.softenDrop(0.021f64,0.041f64,0.014f64)==0.021f64 &&
        p.softenDrop(0.098f64,0.041f64,0f64)==0.041f64 &&
        near(p.softenDrop(0.098f64,0.032f64,0.014f64),0.045874472244395885f64);
}
