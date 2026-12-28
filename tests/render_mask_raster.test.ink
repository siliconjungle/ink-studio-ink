module Studio.RenderMaskRasterTests;

import "std:json" as json;
import "../src/js_math.ink" as math;
import "render_look_fixture.ink" as f;
import "../src/render_driven_mask.ink" as driven;
import "../src/render_stage_material.ink" as mat;
import "../src/render_color_stages.ink" as c;
import "../src/render_field_query.ink" as query;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 splat-effects.prepareMask,
// sampled as 255 * mask({position,worldPosition,time}). The world
// samples use [9,9,9] as rest, outside the entire painted ribbon.
fn numbers(values:List<String>)->json.Json {return json.array(values.map(fn(x)=>f.number(x)));}
fn key(name:String,value:String)->json.Member {return f.pair(name,json.text(value));}
fn raw(kind:String,raster:json.Json,opts:List<json.Member>)->json.Json {
    return json.object([key("type",kind),key("interpolation","linear"),f.pair("raster",raster)].concat(opts));
}
fn sample(x:f64,y:f64,z:f64,time:f64,world:Bool)->c.Source {
    let p=c.Point{x:x,y:y,z:z};
    let rest=if world {c.Point{x:9f64,y:9f64,z:9f64}} else {p};
    let tap=c.Sample{position:rest,worldPosition:p,normal:[],time:time};
    return c.Source{packed:0,color:c.rgb(0f64,0f64,0f64),albedo:[],cacheKey:0,sample:[tap]};
}
fn taps(mask:json.Json,points:List<c.Source>)->List<f64> {
    let ready=driven.prepare(Some(mask),None);
    let surface=ready.fold(fn(b)=>b.surface,fn(e)=>None);
    return surface.fold(fn(m)=>points.map(fn(s)=>255f64*mat.coverageWith(m,s,fn(a)=>query.unavailable())),fn(unit)=>[]);
}
fn bad(mask:json.Json)->Bool {
    return driven.prepare(Some(mask),None).fold(fn(b)=>false,fn(e)=>true);
}
fn stroke(slot:json.Json,rect:List<String>)->json.Json {
    let shape=json.object([key("type","rect"),f.pair("rect",numbers(rect))]);
    return json.object([f.pair("slot",slot),f.pair("shape",shape)]);
}
fn painted(extra:List<json.Member>)->json.Json {
    let rows=json.array([json.text(".1.."),json.text("22..")]);
    let strokes=json.array([stroke(f.number("0"),["0","0","3","1"]),stroke(json.null(),["1","0","1","1"])]);
    let alpha=numbers(["127","255","192","63","0","95","73","255"]);
    return json.object([f.pair("width",f.number("4")),f.pair("height",f.number("2")),f.pair("rows",rows),
        f.pair("strokes",strokes),f.pair("alpha",alpha)].concat(extra));
}
fn edge(z:f64)->List<c.Source> {
    let u=[0f64,0.25f64,0.5f64,0.75f64,1f64];
    return u.map(fn(x)=>sample(x,0f64,z,0f64,false));
}
fn test_top_left_rows_keep_zero_as_paint_and_erase_only_the_second_stroke()->Bool {
    let mask=raw("indexed",painted([]),[]);
    return taps(mask,edge(0f64).concat(edge(0.5f64)))==
        [0f64,95f64,0f64,0f64,0f64,127f64,0f64,192f64,0f64,0f64];
}
fn one(items:List<json.Member>)->json.Json {
    return json.object([f.pair("width",f.number("1")),f.pair("height",f.number("1"))].concat(items));
}
fn strip(once:Bool)->json.Json {
    let slot=f.pair("slots",numbers(["0"]));
    let a=json.object([slot,f.pair("duration",f.number("0.25")),f.pair("alpha",numbers(["192"]))]);
    let b=f.obj("duration",f.number("0.5"));
    let d=json.object([slot,f.pair("alpha",numbers(["64"]))]);
    let animation=one([f.pair("frames",json.array([a,b,d])),f.pair("fps",f.number("4")),
        f.pair("phase",f.number("-0.125")),key("playback",if once {"once"} else {"loop"})]);
    return raw("indexed",animation,[]);
}
fn clock()->List<c.Source> {
    let times=[-0.125f64,0f64,0.125f64,0.25f64,0.375f64,0.625f64,0.875f64,1f64,1.125f64];
    return times.map(fn(t)=>sample(0.5f64,0.25f64,0.5f64,t,false));
}
fn test_negative_phase_wraps_through_a_blank_cel_and_the_default_duration()->Bool {
    return taps(strip(false),clock())==[64f64,64f64,192f64,192f64,0f64,0f64,64f64,64f64,192f64];
}
fn test_once_holds_the_first_and_last_authored_frame()->Bool {
    return taps(strip(true),clock())==[192f64,192f64,192f64,192f64,0f64,0f64,64f64,64f64,64f64];
}
fn red(projection:json.Json,opts:List<json.Member>)->json.Json {
    let a=numbers(["20","0","0","70","0","0","120","0","0","240","0","0"]);
    let b=numbers(["4","0","0","92","0","0","27","0","0","226","0","0"]);
    let image=json.object([f.pair("width",f.number("4")),f.pair("height",f.number("1")),f.pair("fps",f.number("4")),
        f.pair("channels",f.number("3")),f.pair("repeat",json.boolean(true)),f.pair("frames",json.array([a,b]))]);
    return raw("texture",image,[key("channel","red"),f.pair("projection",projection)].concat(opts));
}
fn cylinder(radius:String)->json.Json {
    return json.object([key("type","cylinder"),f.pair("origin",numbers(["1","0","2"])),f.pair("radius",f.number(radius))]);
}
fn test_a_translated_cylinder_reads_four_quadrants_and_repeats_rgb_at_four_hertz()->Bool {
    let mask=red(cylinder("1"),[f.pair("scale",numbers(["6.283185307179586","1"]))]);
    let quadrants=[sample(2f64,0.25f64,1f64,0f64,false),sample(0f64,0.25f64,1f64,0f64,false),
        sample(0f64,0.25f64,3f64,0f64,false),sample(2f64,0.25f64,3f64,0f64,false)];
    let times=[0.25f64,0.5f64,-0.25f64];
    let repeated=times.map(fn(t)=>sample(2f64,0.25f64,1f64,t,false));
    let path=quadrants.concat(repeated).concat([sample(2f64,1f64,1f64,0f64,false)]);
    return taps(mask,path)==[20f64,70f64,120f64,240f64,4f64,20f64,20f64,0f64];
}
fn path(points:List<json.Json>)->json.Json {
    return json.object([key("type","ribbon"),f.pair("points",json.array(points))]);
}
fn ribbon(extra:List<json.Member>)->json.Json {
    let along=path([numbers(["0","0","0"]),numbers(["2","0","0"]),numbers(["2","0","2"])]);
    return red(along,[f.pair("scale",numbers(["4","1"])),f.pair("offset",numbers(["0","-0.5"])),
        key("space","world")].concat(extra));
}
fn trail()->List<c.Source> {
    let times=[-0.25f64,0.25f64,1.25f64,2.25f64,3.25f64,4.25f64];
    return times.map(fn(t)=>if t<2f64 {sample(t,0.2f64,0f64,0f64,true)}
        else {sample(2f64,0.2f64,t-2f64,0f64,true)});
}
fn test_a_world_ribbon_uses_arc_length_across_the_bend_and_rejects_both_ends()->Bool {
    return taps(ribbon([]),trail())==[0f64,20f64,70f64,120f64,240f64,0f64];
}
fn test_range_and_invert_apply_after_the_projected_texel_lookup()->Bool {
    let mask=ribbon([f.pair("range",numbers(["0.1","0.9"])),f.pair("invert",json.boolean(true))]);
    let values=taps(mask,trail());
    let expected=[255f64,255f64,199.375f64,136.875f64,0f64,255f64];
    return length(values)==6 && repeat_until(6,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        math.abs(values.at_or(i,-1f64)-expected.at_or(i,0f64))<1e-10f64);
}
fn test_hidden_palette_overflow_is_rejected_before_skipping_zero_alpha()->Bool {
    let a=one([f.pair("slots",numbers(["1"])),f.pair("alpha",numbers(["0"])),
        f.pair("palette",json.array([json.text("#112233")]))]);
    return bad(raw("indexed",a,[]));
}
fn test_invalid_strokes_and_mixed_rows_do_not_create_an_empty_reader()->Bool {
    let outside=stroke(f.number("16777214"),["0","0","1","1"]);
    let raster=one([f.pair("strokes",json.array([outside]))]);
    return bad(raw("indexed",raster,[])) && bad(raw("indexed",painted([f.pair("slots",json.array([]))]),[]));
}
fn test_malformed_rgba_bytes_and_singular_projections_are_rejected()->Bool {
    let frames=json.array([numbers(["0","0","256","255"])]);
    let vertical=path([numbers(["1","0","0"]),numbers(["1","1","0"])]);
    return bad(raw("texture",one([f.pair("frames",frames)]),[])) &&
        bad(red(vertical,[])) && bad(red(cylinder("0"),[]));
}
