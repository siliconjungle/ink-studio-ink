module Studio.RenderEffectBirthsTests;
import "../src/render_effect_births.ink" as b;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 src/kit/pam-splat-effects.js
// [...KIT.splatEffects.births(clock,t)].map(p=>[p.serial,p.birth,p.age,
//   p.phase,p.random(),p.random()]) with the projected-effects.test.js clock.
fn clock()->b.Clock {
    return b.Clock{..b.defaults(),rate:30f64,low:0.3f64,high:0.6f64,seed:4f64};
}
fn samples(t:f64)->List<f64> {
    let q=b.births(clock(),t);
    return b.page(q,q.first).live.map(fn(p)=>p.serial);
}
fn test_lifetime_gaps_replay_independently_of_the_prior_seek()->Bool {
    let want=[0f64,2f64,3f64,4f64,5f64,6f64,7f64,8f64,9f64,10f64,11f64];
    return samples(0.39f64)==want &&
        samples(0.85f64)==[12f64,15f64,16f64,17f64,18f64,19f64,20f64,21f64,22f64,23f64,24f64,25f64] &&
        samples(0.39f64)==want;
}
fn values(p:b.Birth,birth:f64,age:f64,phase:f64,x:f64,y:f64)->Bool {
    let a=b.draw(p.random);
    let z=b.draw(a.next);
    return p.birth==birth && p.age==age && p.phase==phase && a.value==x && z.value==y;
}
fn test_random_stream_starts_after_the_lifetime_draw()->Bool {
    let q=b.births(clock(),0.39f64);
    return b.at(q,6f64).fold(fn(p)=>values(p,0.2f64,0.19f64,0.33023933752083773f64,
        0.7217359023634344f64,0.8033395220991224f64),fn(unit)=>false);
}
fn test_birth_time_is_inclusive_and_future_serials_are_absent()->Bool {
    return samples(-0.01f64)==[] && samples(0f64)==[0f64] &&
        b.at(b.births(clock(),0f64),1f64).fold(fn(p)=>false,fn(unit)=>true);
}
fn test_end_birth_is_kept_and_exactly_expired_particles_disappear()->Bool {
    let q=b.births(b.Clock{start:-0.5f64,end:0.5f64,rate:4f64,low:0.5f64,high:0.5f64,seed:-1f64},0.75f64);
    let result=b.page(q,0f64);
    return !result.more && result.live.map(fn(p)=>p.serial)==[4f64] &&
        b.at(q,4f64).fold(fn(p)=>values(p,0.5f64,0.25f64,0.5f64,0.27745971363037825f64,0.1632598373107612f64),fn(unit)=>false);
}
fn test_negative_birth_and_an_explicit_zero_seed()->Bool {
    let q=b.births(b.Clock{start:-1f64,end:0f64,rate:8f64,low:0.5f64,high:1f64,seed:0f64},0.2f64);
    return b.page(q,0f64).live.map(fn(p)=>p.serial)==[3f64,5f64,6f64,7f64,8f64] &&
        b.at(q,3f64).fold(fn(p)=>values(p,-0.625f64,0.825f64,0.8878653400503013f64,0.72881079162471f64,0.4685069143306464f64),fn(unit)=>false);
}
fn test_a_late_seek_preserves_the_whole_decimal_serial()->Bool {
    let c=b.Clock{start:-1e6f64,end:1e6f64,rate:4096f64,low:0.0005f64,high:0.0005f64,seed:9007199254740991f64};
    let q=b.births(c,1e6f64);
    return b.page(q,q.first).live.map(fn(p)=>p.serial)==[8191999998f64,8191999999f64,8192000000f64] &&
        b.at(q,q.first).fold(fn(p)=>values(p,999999.9995117188f64,0.00048828125f64,0.9765625f64,
            0.8349728500470519f64,0.4496014111209661f64),fn(unit)=>false);
}
