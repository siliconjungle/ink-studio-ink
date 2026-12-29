module Studio.MediaGraphTimeTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_time.ink" as t;
import "../src/animation_timecode.ink" as tc;

fn pair(a:String,b:String)->j.Json {return j.object([v.str("numerator",a),v.str("denominator",b)]);}
fn numbers(a:f64,b:f64)->j.Json {return j.object([v.num("numerator",a),v.num("denominator",b)]);}
fn exact(x:j.Json)->tc.Ratio {return t.read(x).fold(fn(p)=>p,fn(e)=>t.number(-1f64));}
fn test_shortest_decimal_and_exponent_timecodes()->Bool {
    let fraction=pair("7500000000000001","25000000000000000");
    return t.pack(t.number(0.30000000000000004f64))==Ok(fraction) &&
        t.pack(t.number(1e-7f64))==Ok(numbers(1f64,1e7f64)) &&
        t.pack(t.number(-0.000001f64))==Ok(numbers(-1f64,1e6f64)) &&
        t.pack(t.number(1.23e22f64))==Ok(pair("12300000000000000000000","1")) &&
        t.seconds(exact(fraction))==0.30000000000000004f64;
}
fn test_stable_order_when_decimal_seconds_collide()->Bool {
    let greater=exact(pair("9007199254740993","9007199254740992"));
    let one=t.number(1f64);
    let points=[greater,one,t.number(0f64),one,greater,t.number(-1f64)];
    return t.seconds(greater)==1f64 && tc.compare(greater,one)>0f64 && t.order(points)==[5,2,1,3,0,4] &&
        t.pack(greater)==Ok(pair("9007199254740993","9007199254740992"));
}
fn test_portable_denominator_limit_and_invalid_shapes()->Bool {
    let zeros=repeat_until(7,"0",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,s));
    let denom=string_concat("1",string_slice(zeros,0,127).fold(fn(s)=>s,fn(e)=>""));
    let tiny=pair("1",denom);
    let mixed=j.object([v.whole("numerator",1),v.str("denominator","3")]);
    return t.pack(exact(tiny))==Ok(tiny) && t.seconds(exact(tiny))==1e-127f64 &&
        t.read(pair("1",string_concat(denom,"0"))).fold(fn(x)=>false,fn(e)=>true) &&
        t.read(pair("01","2")).fold(fn(x)=>false,fn(e)=>true) &&
        t.read(numbers(0f64,0f64)).fold(fn(x)=>false,fn(e)=>true) && t.read(mixed).fold(fn(x)=>false,fn(e)=>true);
}
fn test_subnormal_seconds_and_portable_precision()->Bool {
    let tiny=f64_from_bits(1);
    let point=t.number(tiny);
    return t.seconds(point)==tiny && t.pack(point)==Err("Exact timecode exceeds its portable precision");
}
fn test_billionths_reduce_only_when_exactly_roundtrippable()->Bool {
    let missed=pair("12500000000000003","100000000000000000");
    let high=pair("9999999999999999","10000000000");
    let low=pair("10000000000000003","10000000000000000000000000");
    return t.pack(t.number(1e-9f64))==Ok(numbers(1f64,1e9f64)) && t.pack(t.number(0.125f64))==Ok(numbers(1f64,8f64)) &&
        t.pack(t.number(-0.006f64))==Ok(numbers(-3f64,500f64)) && t.pack(t.number(999999.999999999f64))==Ok(numbers(999999999999999f64,1e9f64)) &&
        t.pack(t.number(0.12500000000000003f64))==Ok(missed) && t.pack(t.number(999999.9999999999f64))==Ok(high) &&
        t.pack(t.number(1.0000000000000003e-9f64))==Ok(low);
}
