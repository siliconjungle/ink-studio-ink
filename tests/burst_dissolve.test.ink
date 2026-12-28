module Studio.BurstDissolveTests;
import "../src/animation_raised.ink" as fx;
import "../src/animation_deform.ink" as d;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// The companion tests/rebirth-deform-reference.mjs drives the same
// samples through Studio ee23e527 and SlateEnemyHurt e1d8ce65.
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn matches(q:List<f64>,x:f64,y:f64,z:f64,w:f64)->Bool {
    return near(q.at_or(0,90f64),x) && near(q.at_or(1,90f64),y) &&
        near(q.at_or(2,90f64),z) && near(q.at_or(3,90f64),w);
}
fn test_dissolve_overwrites_four_values_preserving_the_paint_tail()->Bool {
    let q=fx.dissolveAt(42f64,0.125f64,0f64,1f64,[1f64,2f64,3f64,4f64,34f64,45f64]);
    return matches(q,-0.11501011779501354f64,0.25196920991584193f64,0.07714236738994053f64,0.8309123242602837f64)
        && q.drop(4)==[34f64,45f64] && fx.dissolveAt(0f64,0f64,0f64,0f64,[3f64])==[0f64,0f64,0f64,1f64];
}
fn test_dissolve_fractional_indices_and_pre_roll_use_unclamped_normals_and_clock()->Bool {
    let a=fx.dissolve(42f64,-0.125f64,0f64,1f64);
    let b=fx.dissolve(4.5f64,0.3f64,-2f64,0.58f64);
    return matches(a,0.11501011779501354f64,-0.5332192099158419f64,-0.07714236738994053f64,1.1690876757397164f64)
        && matches(b,-0.9646040099147863f64,-0.12909299738472324f64,0.3999655873231264f64,0.5213763528196023f64);
}
fn test_the_last_of_830_flecks_and_a_large_range_still_use_their_own_seeds()->Bool {
    let end=fx.dissolve(871f64,0.18f64,0.523f64,-0.772f64);
    let distant=fx.dissolve(908371f64,0.733f64,-0.86f64,0.25f64);
    return matches(end,0.08406760006771297f64,0.2074593907737639f64,0.008878059571951155f64,0.6904621005605895f64)
        && matches(distant,-0.5517217102230961f64,-3.258901994224053f64,0.8827555082202624f64,0f64);
}
fn test_the_binary_eighth_sample_recovers_the_exact_launch_even_for_a_skipped_paint_row()->Bool {
    let a=fx.dissolveLaunch(43f64,m.sin(2.39996f64),m.cos(2.39996f64));
    let b=fx.dissolve(43f64,0.125f64,m.sin(2.39996f64),m.cos(2.39996f64));
    return near(a.vx,-0.24598180515005275f64) && near(a.vy,3.853706657388102f64) &&
        near(a.vz,-2.2581721220704942f64) && b.at_or(0,9f64)*8f64==a.vx &&
        b.at_or(1,9f64)*8f64+1.125f64==a.vy && b.at_or(2,9f64)*8f64==a.vz;
}
fn field(crystal:Bool)->d.BurstMap {
    let centers=[r.point(5.666666666666667f64,1.4444444444444444f64,-3.4444444444444446f64),
        r.point(5.444444444444445f64,1.6666666666666667f64,-3.2222222222222223f64),
        r.point(5.222222222222222f64,1.8888888888888888f64,-3.6666666666666665f64)];
    let origin=r.point(5.222222222222222f64,1.43f64,-3.6666666666666665f64);
    let o=d.Launch{speed:choose(crystal,4.12f64,2.65f64)*1.02f64,up:choose(crystal,1.55f64,0.87f64),
        gravity:-5.2f64,drag:2.4f64,shrink:0.2f64,life:0.73f64,vary:0.85f64};
    return d.burstMap(centers,Some(origin),o);
}
fn center(s:d.BurstMap,i:u32,t:f64,expected:r.Point,w:f64)->Bool {
    return d.piece(s,i,t).fold(fn(v)=>m.dist(v.point,expected)<1e-9f64 && near(v.scale,w),fn(issue)=>false);
}
fn test_a_winged_eye_cell_keeps_its_radial_seed_when_directly_above_the_target()->Bool {
    let s=field(false);
    let t=0.327f64;
    let w=0.7601568464560118f64;
    return center(s,0,t,r.point(6.107039455147393f64,1.6071111200100963f64,-3.224258050204082f64),w) &&
        center(s,1,t,r.point(5.661164318347432f64,1.8593948163953264f64,-2.7887824744162466f64),w) &&
        center(s,2,t,r.point(5.528460402353951f64,1.9607014568356385f64,-3.825450846303622f64),w);
}
fn test_frozen_crystal_spread_uses_the_same_centres_and_drag()->Bool {
    let s=field(true);
    let samples=d.centersAt(s,d.burstFrame(s,0.327f64));
    let expected=r.point(5.566916410929611f64,2.2686571588649525f64,-3.845390246972641f64);
    return center(s,0,0.327f64,r.point(6.159164289990924f64,2.033700339629947f64,-3.1981956327823164f64),0.7601568464560118f64) &&
        m.dist(samples.at_or(2,r.zero()),expected)<1e-9f64;
}
fn radial(dx:f64)->d.BurstMap {
    return d.burstMap([r.point(dx,2f64,0f64)],Some(r.zero()),d.Launch{..d.burstDefaults(),
        speed:2f64,up:0f64,gravity:0f64,vary:0f64,drag:-3f64,shrink:1.24f64,life:0.4f64});
}
fn test_the_radial_fallback_uses_a_strict_micrometre_cutoff_and_negative_drag_is_linear()->Bool {
    let w=1.1964370128056319f64;
    return center(radial(1e-6f64),0,0.35f64,r.point(-0.6263269200965329f64,2f64,-0.31259132506765297f64),w) &&
        center(radial(1.00001e-6f64),0,0.35f64,r.point(0.70000100001f64,2f64,0f64),w);
}
fn test_an_empty_map_is_valid_before_release_and_rejected_on_the_first_live_sample()->Bool {
    let b=d.burstMap([],None,d.burstDefaults());
    let p=r.point(1f64,2f64,3f64);
    return d.checkedBurstPoint(b,p,0f64).fold(fn(q)=>q==p,fn(issue)=>false) &&
        d.checkedBurstPoint(b,p,0.1f64).fold(fn(q)=>false,fn(issue)=>true) &&
        d.piece(b,0,0f64).fold(fn(q)=>false,fn(issue)=>true);
}
fn test_zero_and_nan_lifetimes_take_the_default_one_second_lifetime()->Bool {
    let option=d.burstDefaults();
    let points=[r.point(6f64,-2f64,1f64)];
    let a=d.burstMap(points,None,d.Launch{..option,life:0f64});
    let b=d.burstMap(points,None,d.Launch{..option,life:f64_from_bits(9221120237041090560)});
    return a==b && center(b,0,0.3f64,r.point(5.696628134356475f64,-1.8987607882319428f64,0.8485914320167309f64),0.8356832327484502f64);
}
fn test_a_non_real_scale_does_not_move_an_indexed_cell_off_its_finite_path()->Bool {
    let a=d.burstMap([r.zero()],None,d.Launch{..d.burstDefaults(),life:-0.3f64});
    let expected=r.point(-0.3033718656435248f64,0.10123921176805706f64,-0.15140856798326907f64);
    return d.piece(a,0,0.3f64).fold(fn(v)=>is_nan(v.scale) && m.dist(v.point,expected)<1e-9f64,fn(issue)=>false);
}
