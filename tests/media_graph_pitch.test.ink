module Studio.MediaGraphPitchTests;
import "../src/media_graph_pitch.ink" as p;
import "../src/portmedia_core.ink" as core;
import "../src/js_math.ink" as m;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn scratch(n:u32)->List<f64> {return buffer_fill(n,17f64).freeze();}
fn cycle()->List<f64> {
    return [77f64,12f64].concat(core.indices(48).map(fn(i)=>[1f64,-1f64,0f64,2f64].at_or(word_and(i,3),0f64)));
}
fn test_offset_window_retains_unused_scratch_and_estimates_at_last_lag()->Bool {
    let guess=p.yinPitchLag(cycle(),2,20,2,4,0.1f64,scratch(8));
    return guess.diff==[1f64,1f64,4f64/3f64,0.75f64,0f64,1f64,17f64,17f64] &&
        guess.value==Some(core.Pitch{period:3.9285714285714284f64,confidence:1f64});
}
fn test_fractional_period_wins_over_its_multiple()->Bool {
    let sine=core.indices(128).map(fn(i)=>m.sin(6.283185307179586f64*f64_from_u32(i)/11.32f64));
    let guess=p.yinPitchLag(sine,5,57,2,29,0.18f64,scratch(31));
    let found=guess.value.fold(fn(x)=>x,fn(u)=>core.Pitch{period:0f64,confidence:0f64});
    return near(found.period,11.281013217164974f64) && near(found.confidence,0.9953496508056461f64) &&
        near(guess.diff.at_or(11,0f64),0.015353693416569728f64) && near(guess.diff.at_or(30,0f64),1.469368580743573f64);
}
fn synthetic(i:u32)->f64 {
    let phase=6.283185307179586f64*f64_from_u32(i);
    return m.sin(phase*3f64/9f64)+0.2f64*m.sin(phase*2f64/9f64);
}
fn test_clearer_nearby_dip_replaces_shallow_estimate()->Bool {
    let guess=p.yinPitchLag(core.indices(128).map(fn(i)=>synthetic(i)),0,80,4,10,0.3f64,scratch(12));
    let found=guess.value.fold(fn(x)=>x,fn(u)=>core.Pitch{period:0f64,confidence:0f64});
    return near(guess.diff.at_or(6,0f64),0.057469286538181404f64) &&
        near(found.period,8.9777415825681f64) && found.confidence==1f64;
}
fn test_strict_threshold_no_neighbor_and_incomplete_or_silent_windows()->Bool {
    let short=p.yinPitchLag(cycle(),2,20,2,4,0.1f64,scratch(5));
    let missing=p.yinPitchLag(cycle(),47,4,2,5,0.18f64,scratch(7));
    return short.value==None && length(short.diff)==5 && short.diff.at_or(4,1f64)==0f64 &&
        missing.value==None && missing.diff==buffer_fill(7,1f64).freeze() &&
        p.yinPitchLag(cycle(),2,20,4,4,0f64,scratch(6)).value==None &&
        p.yinPitchLag(cycle(),2,20,5,7,0.18f64,scratch(9)).value==None &&
        p.yinPitchLag(cycle(),2,0,2,5,0.18f64,scratch(7)).value==None &&
        p.yinPitchLag(scratch(60),0,36,2,21,0.18f64,scratch(23)).value==None;
}
