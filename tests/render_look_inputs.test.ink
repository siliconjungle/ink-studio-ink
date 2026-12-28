module Studio.RenderLookInputsTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "../src/render_look_inputs.ink" as inputs;
import "../src/render_field_query.ink" as q;
import "../src/pixel_values.ink" as data;
import "../src/rig.ink" as r;

fn live(s:inputs.Session)->Bool {
    return f.first(s).strength==0.75f64 && f.first(s).controlled && f.read(s,"top")==0.5f64 &&
        f.read(s,"stops")==0.5f64 && !f.flag(s,"invert") && f.read(s,"sat")==1.2f64 &&
        f.read(s,"amount")==0.125f64 && f.read(s,"required")==0.5f64;
}
fn test_the_lamp_weather_and_time_drive_one_original_binding()->Bool {
    return f.scene(0.75f64).fold(fn(s)=>live(s),fn(e)=>false);
}
fn shared(plan:inputs.Plan)->Bool {
    let s=f.capture(plan);
    let addresses=s.snapshot.samples.map(fn(row)=>row.request.address);
    return addresses==[f.lamp(),f.weather(),f.miss()] && length(s.rows)==2 &&
        s.rows.at_or(1,f.first(s))==f.first(s) && live(s);
}
fn test_distinct_paths_and_repeated_bindings_share_three_probe_reads_in_order()->Bool {
    return inputs.session(0.75f64,[f.binding(),f.binding()]).fold(fn(plan)=>shared(plan),fn(e)=>false);
}
fn test_signal_and_explicit_query_are_distinct_even_for_identical_addresses()->Bool {
    let direct=inputs.Driver{..inputs.driver(inputs.Origin.Query(f.lamp())),path:["heat"]};
    let b=inputs.Binding{..f.binding(),params:[f.named("top",direct)]};
    return inputs.session(0.75f64,[b]).fold(fn(plan)=>
        plan.requests.map(fn(row)=>row.address)==[f.lamp(),f.lamp()],fn(e)=>false);
}
fn expected(t:f64,stops:f64,flag:Bool)->Bool {
    return f.scene(t).fold(fn(s)=>f.read(s,"stops")==stops && f.flag(s,"invert")==flag,fn(e)=>false);
}
fn test_linear_endpoints_and_step_transitions_use_the_new_value_on_an_exact_key()->Bool {
    return expected(-1f64,-1f64,true) && expected(0.25f64,-0.5f64,true) &&
        expected(0.5f64,0f64,false) && expected(1f64,1f64,false) &&
        expected(1.5f64,0.75f64,false) && expected(2f64,0.5f64,true);
}
fn local(t:f64,d:inputs.Driver,raw:json.Json)->json.Json {
    return inputs.sample(d,raw,inputs.Snapshot{time:t,samples:[]});
}
fn test_time_only_input_allocates_no_queries_and_control_strength_is_clamped()->Bool {
    let b=inputs.Binding{..inputs.binding(0.25f64,[]),control:Some(f.time())};
    return inputs.session(2f64,[b]).fold(fn(plan)=>length(plan.requests)==0 && f.first(inputs.local(plan)).strength==1f64,fn(e)=>false) &&
        inputs.session(-2f64,[b]).fold(fn(plan)=>f.first(inputs.local(plan)).strength==0f64,fn(e)=>false);
}
fn test_missing_queries_keep_the_matching_fallback_without_keyframe_conversion()->Bool {
    return inputs.session(0.75f64,[f.binding()]).fold(fn(plan)=>untouched(inputs.local(plan)),fn(e)=>false);
}
fn untouched(s:inputs.Session)->Bool {
    return f.first(s).strength==0.4f64 && f.read(s,"stops")==0.5f64 && f.read(s,"top")==2f64 &&
        f.read(s,"sat")==0.25f64 && f.read(s,"amount")==1f64;
}
fn sampled(s:inputs.Session,d:inputs.Driver,raw:json.Json)->json.Json {
    return inputs.sample(d,raw,s.snapshot);
}
fn choices(s:inputs.Session)->Bool {
    let on=f.signal("enabled");
    let missing=json.number("9");
    let keys=[inputs.key(0f64,0.25f64),inputs.key(0.5f64,1f64),inputs.key(1f64,0.25f64)];
    let d=inputs.keyed(f.live("0"),keys,false);
    return sampled(s,on,missing)==missing && sampled(s,on,json.boolean(false))==json.boolean(true) &&
        data.number(sampled(s,d,missing))==0.8500000000000001f64 &&
        data.number(sampled(s,f.ramp(on,-2f64,3f64),missing))==3f64;
}
fn test_a_boolean_only_becomes_zero_or_one_for_a_keyed_input()->Bool {
    return f.scene(0f64).fold(fn(s)=>choices(s),fn(e)=>false);
}
fn test_step_keys_preserve_nested_values_and_null_has_a_distinct_type()->Bool {
    let a=json.array([json.text("night")]);
    let b=json.array([json.text("day")]);
    let keys=[inputs.Key{at:1f64,value:a},inputs.Key{at:4f64,value:b}];
    let swap=inputs.keyed(f.time(),keys,true);
    return inputs.validDriver(swap,a) && !inputs.validDriver(swap,json.null()) &&
        !inputs.validDriver(inputs.keyed(f.time(),keys,false),a) &&
        local(2f64,swap,a)==a && local(4f64,swap,a)==b;
}
fn valid(d:inputs.Driver)->Bool {return inputs.validDriver(d,json.number("1"));}
fn test_reject_recursive_look_queries_invalid_points_and_blank_signal_names()->Bool {
    let bad=q.Address{..f.weather(),field:"look/final"};
    let badPoint=q.Target.Point(r.point(0f64,data.missing_number(),0f64));
    let point=q.Address{..f.weather(),target:badPoint};
    return !valid(inputs.driver(inputs.Origin.Query(bad))) && !valid(inputs.driver(inputs.Origin.Query(point))) &&
        !valid(inputs.driver(inputs.Origin.Signal("   "))) && !valid(inputs.Driver{..f.time(),path:["x"]});
}
fn test_look_paths_stop_at_32_nonblank_keys_unlike_a_spatial_query_mask()->Bool {
    let raw:Buffer<String>=buffer_fill(32,"a");
    let keys=raw.freeze();
    return valid(inputs.Driver{..f.live("0"),path:keys}) &&
        !valid(inputs.Driver{..f.live("0"),path:keys.concat(["x"])}) && !valid(f.signal(" "));
}
fn test_duplicate_positions_overflowing_intervals_and_missing_key_values_are_rejected()->Bool {
    let a=inputs.key(0f64,1f64);
    let wide=[inputs.key(-1e308f64,1f64),inputs.key(1e308f64,2f64)];
    return !valid(inputs.keyed(f.time(),[a,a],false)) && !valid(inputs.keyed(f.time(),wide,false)) &&
        !valid(inputs.keyed(f.time(),[],true)) && !valid(inputs.keyed(f.time(),[inputs.Key{..a,value:json.null()}],true));
}
fn test_only_up_to_128_ordered_keys_and_known_parameters_are_accepted()->Bool {
    let keys:Buffer<Bool>=buffer_fill(128,false);
    let track=keys.freeze().map_indexed(fn(i)=>fn(unused)=>inputs.key(f64_from_u32(i),0f64));
    return valid(inputs.keyed(f.time(),track,false)) &&
        !valid(inputs.keyed(f.time(),track.concat([inputs.key(128f64,0f64)]),false)) &&
        !inputs.valid(inputs.Binding{..f.binding(),params:[f.named("lost",f.time())]}) &&
        inputs.session(data.missing_number(),[]).fold(fn(p)=>false,fn(e)=>true);
}
