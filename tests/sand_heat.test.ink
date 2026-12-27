module Studio.SandHeatTests;
import "../src/sand_heat.ink" as heat;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/rig.ink" as r;

// Extracted the heat block inside the live sandbox closure at ee23e527.
// Seeded an empty 5x5x5 field, then wrote the centre and its N6 lanes
// after tone generation. Numbers below include both t and the stored T.
fn setup(seed:f64)->Result<g.Spec,String> {
    let room=g.grid(r.zero(),r.point(3f64,3f64,3f64),1f64,None)?;
    return g.spec(g.Grid{..room,seed:seed,names:["air","wall","water","fire","steam","stone"]},None,[],[]);
}
fn mixed(spec:g.Spec,m:u32)->heat.Heat {
    let s=st.create(spec);
    let material=s.material.set(62,m).set(57,4).set(67,3).set(37,5).set(87,2);
    let temp=s.temp.set(62,g.single(89.1f64)).set(61,49f64).set(63,50f64)
        .set(57,-10f64).set(67,23f64).set(37,g.single(957.8f64)).set(87,g.single(40.7f64));
    return heat.conduct(st.Live{..s,material:material,temp:temp},62);
}
fn result(q:heat.Heat,t:f64,stored:f64)->Bool {
    return q.t==t && q.s.temp.at_or(62,0f64)==stored && q.warm && q.s.rng==1861296995;
}
fn roomHeat(spec:g.Spec)->Bool {
    return result(mixed(spec,0),99.98069811630249f64,99.98069763183594f64) &&
        result(mixed(spec,1),101.8725420261383f64,101.87254333496094f64) &&
        result(mixed(spec,5),109.14976623858642f64,109.14976501464844f64);
}
fn pool(spec:g.Spec)->Bool {
    return result(mixed(spec,2),113.46550761852241f64,113.46550750732422f64) &&
        result(mixed(spec,3),950f64,950f64) &&
        result(mixed(spec,4),108.32729803039551f64,108.32730102539062f64);
}
fn test_interior_air_wall_stone()->Bool {
    return setup(1f64).fold(fn(spec)=>roomHeat(spec),fn(e)=>false);
}
fn test_liquid_airy_attenuation_fire_hold_gas_relaxation()->Bool {
    return setup(1f64).fold(fn(spec)=>pool(spec),fn(e)=>false);
}

// The first roll succeeds. The rising value loses 1.02 degrees, but
// this cell reports no change because the exchange zeroed its dt.
fn rise(spec:g.Spec)->Bool {
    let q=heat.conduct(st.heat(st.create(spec),62,360f64),62);
    if q.warm || q.t!=20f64 || q.s.temp.at_or(62,0f64)!=20f64 || q.s.rng!=422683533 {return false;}
    if q.s.temp.at_or(87,0f64)!=358.9800109863281f64 || q.s.changed.len()!=0 {return false;}
    let above=heat.conduct(q.s,87);
    return above.warm && above.t==351.86143091725353f64 &&
        above.s.temp.at_or(87,0f64)==351.8614196777344f64 && above.s.rng==422683533;
}
fn stay(spec:g.Spec)->Bool {
    let q=heat.conduct(st.heat(st.create(spec),62,360f64),62);
    return q.warm && q.t==358.98f64 && q.s.rng==3224419330 &&
        q.s.temp.at_or(62,0f64)==358.9800109863281f64 && q.s.temp.at_or(87,0f64)==20f64;
}
fn test_rise_then_upper_cell_reads_float32()->Bool {
    return setup(1f64).fold(fn(spec)=>rise(spec),fn(e)=>false);
}
fn test_failed_exchange_consumes_one_roll()->Bool {
    return setup(2f64).fold(fn(spec)=>stay(spec),fn(e)=>false);
}
fn noRoll(spec:g.Spec,t:f64,upper:u32,cool:f64,expected:f64,warm:Bool)->Bool {
    let s=st.create(spec);
    let body=st.Live{..s,material:s.material.set(87,upper),temp:s.temp.set(62,t).set(87,cool)};
    let q=heat.conduct(body,62);
    return q.s.rng==1861296995 && q.warm==warm && q.t==expected &&
        q.s.temp.at_or(62,0f64)==g.single(expected) && q.s.temp.at_or(87,0f64)==cool;
}
fn boundaries(spec:g.Spec)->Bool {
    return noRoll(spec,60f64,0,20f64,59.88f64,false) &&
        noRoll(spec,80f64,0,70f64,79.64000000476837f64,false) &&
        noRoll(spec,120f64,5,10f64,117.7200000524521f64,true) &&
        noRoll(spec,-280f64,0,20f64,-279.1f64,true);
}
fn test_strict_exchange_thresholds_and_cold_air()->Bool {
    return setup(1f64).fold(fn(spec)=>boundaries(spec),fn(e)=>false);
}
