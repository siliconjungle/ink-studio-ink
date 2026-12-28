module Studio.AnimationTrackTests;
import "../src/geometry_math.ink" as m;
import "../src/animation_motion.ink" as motion;
import "../src/animation_timing.ink" as timing;

// k0-math.js and k2-motion.js, sampled with actors/inkling.js and
// world/decks.js from e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn test_clipped_wash_and_loop_wrap()->Bool {
    let start=m.Key{time:0f64,value:0f64,curve:"smooth"};
    let keys=[m.Key{..start,time:0.51f64,value:0.234f64},m.Key{..start,time:0.74f64,value:0.396f64},
        m.Key{..start,time:1.36f64,value:0.895f64},m.Key{..start,time:2.17f64,value:1f64}];
    return near(motion.clip(0.3f64,2.17f64,false,start,keys),0.14764909423977204f64) &&
        near(motion.clip(-1.27f64,2.17f64,true,start,keys),0.47854412406431474f64) &&
        near(motion.clip(3f64,1.51f64,false,start,keys),0.9044688309708886f64);
}
fn test_kf_uses_destination_curve_and_holds_after_last_key()->Bool {
    let first=m.Key{time:0f64,value:0f64,curve:"step"};
    let keys=[m.Key{time:1f64,value:2f64,curve:"linear"}];
    return motion.clip(0.25f64,2f64,false,first,keys)==0.5f64 &&
        motion.clip(1.8f64,2f64,false,first,keys)==2f64;
}
fn test_scalar_kick_and_mixed_cadence_match_kit_spring()->Bool {
    let zero=m.Spring{x:0f64,v:0f64};
    let a=m.spring_scalar(zero,-1.76f64,-0.038f64,92f64,0.45f64,1f64/60f64);
    let b=m.spring_scalar(a,0f64,-0.038f64,92f64,0.45f64,1f64/30f64);
    let c=m.spring_scalar(b,0f64,-0.038f64,92f64,0.45f64,1f64/120f64);
    let vector=m.spring([0f64],[-1.76f64],[-0.038f64],92f64,0.45f64,1f64/60f64);
    return a==vector.at_or(0,zero) && near(a.x,-0.027130990931578735f64) &&
        near(b.v,-1.1361150323137623f64) && near(c.x,-0.0795004985948834f64) && near(c.v,-1.0295074919588287f64);
}

// kh-animate.js A.keys returns the first key at the start, then the
// last coincident key at interior cuts. Vector values share one ease.
fn test_vector_boundary_cut_and_no_implicit_loop()->Bool {
    let b=timing.key(0f64,[3f64,4f64]);
    let c=timing.key(1f64,[11f64,22f64]);
    let track=[timing.key(0f64,[1f64,2f64]),timing.Key{..b,curve:"linear"},
        timing.key(1f64,[7f64,9f64]),timing.Key{..c,curve:"in"},timing.key(2f64,[31f64,42f64])];
    return timing.keys(track,0f64,[])==[1f64,2f64] && timing.keys(track,0.25f64,[])==[4f64,5.25f64] &&
        timing.keys(track,1f64,[])==c.value && timing.keys(track,1.25f64,[])==[11.3125f64,22.3125f64] &&
        timing.keys(track,3f64,[])==[31f64,42f64];
}
fn sample(curve:String)->f64 {
    let a=timing.Key{..timing.key(0f64,[1f64]),curve:curve};
    return timing.keys([a,timing.key(1f64,[3f64])],0.25f64,[]).at_or(0,0f64);
}
fn test_missing_track_singleton_and_outgoing_curve()->Bool {
    let a=timing.key(0.6f64,[0.3f64]);
    return timing.keys([],0.1f64,[7f64])==[7f64] && timing.keys([a],-1f64,[])==a.value &&
        near(sample(""),1.3125f64) && near(sample("bezier"),1.8170210553336523f64) &&
        near(sample("back"),2.634819375f64) && near(sample("step-start"),3f64) && near(sample("unlisted"),1.5f64);
}

// world/farmer.js spring(...,'lag',-0.8,dt,19,.623) and the default
// .76 damping on sway. Both velocities survive a cadence change.
fn fieldStep(state:List<f64>,goal:f64,hz:f64,damp:f64,dt:f64)->List<f64> {
    return timing.spring(state.at_or(0,0f64),state.at_or(1,0f64),goal,dt,hz,damp);
}
fn test_farmer_lag_and_sway_use_closed_form_anim_spring()->Bool {
    var lag:List<f64>=[0.3f64,-0.4f64];
    var sway:List<f64>=[0.2f64,0.18f64];
    for dt in [1f64/60f64,1f64/30f64,1f64/120f64] {
        lag=fieldStep(lag,-0.8f64,19f64,0.623f64,dt);
        sway=fieldStep(sway,0.56f64,18f64,0.76f64,dt);
    }
    return near(lag.at_or(0,0f64),-0.11856957560745596f64) && near(lag.at_or(1,0f64),-10.219843360108285f64) &&
        near(sway.at_or(0,0f64),0.3190512559560685f64) && near(sway.at_or(1,0f64),2.834189822541904f64);
}

// KIT.spring([1,-2], 0), one vector impulse and three unequal spans.
// The second call crosses the eight millisecond subdivision boundary.
fn vectorRun(damp:Option<f64>)->m.VectorSpring {
    let start=m.vector_spring([1f64,-2f64],0f64,damp);
    let impulse=m.vector_kick(start,[2f64,-1f64]);
    let goal=[4f64,-3f64];
    let a=m.vector_step(impulse,goal,0.008f64);
    let b=m.vector_step(a,goal,0.00801f64);
    return m.vector_step(b,goal,0.033f64);
}
fn test_vector_spring_defaults_and_zero_damping()->Bool {
    let q=vectorRun(None);
    let free=vectorRun(Some(0f64));
    return near(q.x.at_or(0,0f64),1.293697822843453f64)&&near(q.v.at_or(1,0f64),-3.0670672088845925f64)&&
        near(free.x.at_or(1,0f64),-2.128257887149414f64)&&near(free.v.at_or(0,0f64),10.491309638678056f64)&&
        m.vector_step(q,[0f64,0f64],0f64)==q && m.spring([],[],[],0f64,0.5f64,0f64)==[];
}
