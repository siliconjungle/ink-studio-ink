module Studio.RenderSplatStorageTests;
import "std:json" as j;
import "../src/render_splat_settings.ink" as s;
import "../src/render_splat_fields.ink" as fx;
import "render_splat_fixture.ink" as f;

// ee23e527 K.splatFields.compile, write(out,1,.25) into 7 rows initially
// filled with 123. Base test asset plus an embers preset with an oblique
// fixed axis, different start color, no glow and the original end color.
fn custom()->j.Json {
    let shape=[f.item("size",f.point("0")),f.item("at",f.xyz("1","2","3"))];
    let axis=f.item("axis",f.xyz("1","2","0"));
    let style=[f.number("color","1122867"),axis,f.item("emissive",j.boolean(false))];
    let life=f.life("2","0.75").concat([f.number("fadeIn","0"),f.number("fadeOut","0")]);
    let motion=j.object([f.item("velocity",f.xyz("0","1","0"))]);
    return j.object([f.label("id","🌫️Mïst"),f.label("preset","embers"),f.item("shape",j.object(shape)),
        f.item("style",j.object(style)),f.item("life",j.object(life)),f.item("motion",motion)]);
}
fn plan()->Result<s.Plan,String> {
    return s.compile(f.raw([f.testAsset(f.box(),f.noFade("1"),[]),custom()]));
}
fn marked(words:u32,ids:u32)->fx.Frame {
    let initial:f32=123.0;
    let markers:Buffer<f64>=buffer_fill(ids,-17f64);
    return fx.Frame{data:buffer_fill(words,initial).freeze(),birthIds:Some(markers.freeze())};
}
fn write(p:s.Plan)->Result<fx.Frame,String> {
    return fx.write(p,1,0.25f64,marked(112,7),fn(q)=>fx.Wind{dx:q.time-q.birth,dz:0f64});
}
fn check(a:fx.Frame)->Bool {
    let row:List<f32>=[1.0296258926391602,2.0954432487487793,3.1204686164855957,0.699999988079071,
        0.0010197106748819351,0.0005594349349848926,0.0,2764118.0,0.0018588630482554436,0.0,0.0007399932947009802,16.0,0.0,0.0,0.0,0.0];
    let zero:f32=0.0;
    let untouched=marked(16,0).data;
    return length(a.data)==112 && a.data.take(16)==untouched && a.data.drop(96)==untouched &&
        a.data.drop(32).take(16)==buffer_fill(16,zero).freeze() && a.data.drop(48).take(16)==row &&
        a.data.drop(64).take(32)==buffer_fill(32,zero).freeze();
}
fn test_only_reserved_slots_are_cleared_and_the_second_field_uses_its_own_axis_and_color()->Bool {
    return plan().fold(fn(p)=>write(p).fold(fn(a)=>check(a),fn(e)=>false),fn(e)=>false);
}
fn sidecar(a:fx.Frame)->Bool {
    let ids=a.birthIds.fold(fn(q)=>q,fn(e)=>[]);
    return length(ids)==7 && ids.at_or(0,0f64)== -17f64 && ids.at_or(6,0f64)== -17f64 &&
        ids.at_or(1,-1f64)==0f64 && ids.at_or(3,-1f64)==0f64 && !is_finite(ids.at_or(2,0f64)) &&
        !is_finite(ids.at_or(4,0f64)) && !is_finite(ids.at_or(5,0f64));
}
fn test_inactive_ids_reset_to_nan_but_the_world_prefix_and_suffix_ids_survive()->Bool {
    return plan().fold(fn(p)=>write(p).fold(fn(a)=>sidecar(a),fn(e)=>false),fn(e)=>false);
}
fn rejected(p:s.Plan,at:u32,t:f64,words:u32,ids:u32)->Bool {
    return fx.write(p,at,t,marked(words,ids),fn(q)=>fx.still()).fold(fn(a)=>false,fn(e)=>true);
}
fn errors(p:s.Plan)->Bool {
    return !rejected(p,1,0f64,96,6) && rejected(p,1,0f64,95,6) && rejected(p,1,0f64,96,5) &&
        rejected(p,4294967295,0f64,96,6) && rejected(p,1,1000000001f64,96,6) &&
        rejected(p,1,f64_from_bits(9221120237041090560),96,6);
}
fn test_short_targets_bad_times_and_wrapping_offsets_are_rejected_before_writing()->Bool {
    return plan().fold(fn(p)=>errors(p),fn(e)=>false);
}
fn high()->Result<fx.Frame,String> {
    let life=f.life("2048","0.001").concat([f.number("fadeIn","0"),f.number("fadeOut","0")]);
    let p=s.compile(f.raw([f.testAsset(f.box(),life,[])]))?;
    return fx.write(p,0,1e9f64,fx.blank(p,true),fn(q)=>fx.still());
}
fn large(a:fx.Frame)->Bool {
    let ids=a.birthIds.fold(fn(q)=>q,fn(e)=>[]);
    return length(ids)==4 && ids.at_or(0,0f64)==2048000000000f64 && !is_finite(ids.at_or(1,0f64)) &&
        ids.at_or(2,0f64)==2047999999998f64 && ids.at_or(3,0f64)==2047999999999f64 && a.data.at_or(4,0.0)==0.03411218896508217;
}
fn test_large_birth_serials_keep_order_and_dice_above_the_32_bit_limit()->Bool {
    return high().fold(fn(a)=>large(a),fn(e)=>false);
}
