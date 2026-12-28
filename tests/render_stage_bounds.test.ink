module Studio.RenderStageBoundsTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as tables;
import "../src/render_stage_scene.ink" as scene;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_stage_driver.ink" as driver;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_stack.ink" as look;
import "../src/render_shadow_art.ink" as art;
import "../src/render_color_stages.ink" as c;

// Pinned color-stages.js create().upload with one 0x604080 splat.
// A table refusing red > 0.01 rejects cell 1 of a frame or lit lookup.
// Invalid material colors reject the authored point itself. As in the
// original, neither case may silently produce black or a partial page.
fn entry(stage:String,dark:Bool,weight:String)->json.Json {
    let key=if dark {"domainMin"} else {"domainMax"};
    let limit=if dark {tables.numbers(["0.1","0","0"])} else {tables.numbers(["0.01","1","1"])};
    let doc=tables.document([tables.key("domainPolicy","error"),f.pair(key,limit)]);
    let op=json.object([tables.key("type","lut"),f.pair("lut",doc)]);
    let stack=json.object([tables.key("name","Bounded"),f.pair("steps",json.array([op]))]);
    return json.object([tables.key("stage",stage),f.pair("stack",stack),f.pair("weight",f.number(weight))]);
}
fn display(stage:String,dark:Bool,weight:String,gate:String)->Result<look.Source,String> {
    let rows=json.array([entry(stage,dark,weight)]);
    let plan=scene.prepare(rows,settings.resources(),None)?;
    let data:Buffer<f32>=buffer_fill(16,0.0);
    let w=mat.world(1,data.set(7,6307968.0).freeze());
    return driver.display(plan,w,art.unnamed(),c.Upload{..c.defaults(),stage:gate},1,1);
}
fn fails(s:look.Source)->Bool {return look.bake(s).fold(fn(page)=>false,fn(e)=>true);}
fn test_black_stability_checks_honor_the_input_domain()->Bool {
    return display("frame",true,"1","").fold(fn(s)=>false,fn(e)=>true);
}
fn test_invalid_material_sample_prevents_the_surface_upload()->Bool {
    return display("material",false,"1","").fold(fn(s)=>false,fn(e)=>true);
}
fn test_frame_table_cannot_install_the_prefix_before_an_error()->Bool {
    return display("frame",false,"1","").fold(fn(s)=>fails(s),fn(e)=>false);
}
fn test_lit_texture_does_not_hide_an_out_of_domain_color()->Bool {
    return display("lit",false,"1","").fold(fn(s)=>fails(s),fn(e)=>false);
}
fn pages(s:look.Source,jobs:List<c.LookupTable>)->Bool {
    let t=jobs.at_or(0,c.LookupTable{offset:0,rules:[],continuous:false});
    let first=look.checkedPage(s.book,t,0,1);
    let pair=look.checkedPage(s.book,t,0,2);
    let outside=look.checkedPage(s.book,t,15625,1);
    return length(jobs)==1 && first.fold(fn(p)=>p.words==[0xff0a2000],fn(e)=>false) &&
        pair.fold(fn(p)=>false,fn(e)=>true) && outside.fold(fn(p)=>length(p.words)==0,fn(e)=>false);
}
fn test_sampling_valid_cells_and_empty_slices_succeeds_on_the_same_plan()->Bool {
    return display("frame",false,"1","").fold(fn(s)=>c.stream(s.stages).fold(
        fn(spec)=>pages(s,spec.frame),fn(e)=>false),fn(e)=>false);
}
fn clear(plan:Result<look.Source,String>)->Bool {
    return plan.fold(fn(s)=> !s.stages.surfaces.used && !fails(s),fn(e)=>false);
}
fn test_unselected_lighting_and_a_disabled_frame_do_not_sample_the_table()->Bool {
    return clear(display("lit",false,"1","material")) && clear(display("frame",false,"1","off"));
}
fn test_a_zero_weight_material_does_not_check_a_color_it_will_never_transform()->Bool {
    return clear(display("material",false,"0",""));
}
