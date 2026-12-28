module Studio.RenderEffectRegistryTests;

import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_context.ink" as ctx;
import "../src/render_effect_field.ink" as field;
import "../src/render_spatial_grade.ink" as grade;
import "../src/splats_effects.ink" as fx;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "std:json" as j;
import "render_effect_fixture.ink" as scene;
import "render_field_fixture.ink" as site;

// kit/pam-splat-effects.js context + splat-effects.js coordinates.
// The seven-point chart and the volume are the same real samples
// exercised in render_effect_context.test.ink, captured here together.
fn ready()->Result<reg.Registry,String> {
    let f=scene.populated()?;
    let c=site.context(f)?;
    return reg.context(c,["fade","andGlow"]);
}
fn known(c:reg.Registry)->Bool {
    return reg.registered(c,"fade") && !reg.registered(c,"Fade") &&
        reg.available(c,"ash",["frost","warm"]) && !reg.available(c,"ash",["mist"]) &&
        reg.available(c,"cloud",["mist"]) && !reg.available(c,"",["fire"]);
}
fn test_shader_and_field_names_are_checked_in_their_own_namespaces()->Bool {
    return ready().fold(fn(c)=>known(c),fn(err)=>false);
}
fn test_duplicate_shader_names_are_rejected()->Bool {
    return reg.context(reg.empty().fields,["fade","fade"]).fold(fn(c)=>false,fn(err)=>true);
}
fn test_an_unknown_field_cannot_silently_erase_a_reveal()->Bool {
    return reg.capture(reg.empty(),["absent"],0f64).fold(fn(f)=>false,fn(err)=>true);
}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<0.0000001f64;}
fn gaze(f:reg.Frame)->Result<Bool,String> {
    let a=reg.values(f,"cloud",r.point(-0.5f64,-0.5f64,-0.5f64),fx.UV{u:31f64,v:31f64})?;
    return Ok(close(reg.at(a,"mist"),0.2828427255153656f64) && close(reg.at(a,"fire"),0.6f64));
}
fn replay()->Result<Bool,String> {
    let c=ready()?;
    let first=reg.capture(c,["cloud","cloud"],1f64)?;
    let second=reg.capture(first.next,["cloud"],1f64)?;
    let zero=reg.capture(second.next,["cloud"],0f64)?;
    let again=reg.capture(zero.next,["cloud"],1f64)?;
    let visible=gaze(again)?;
    return Ok(first.reads==2 && first.updates==1 && second.updates==0 && zero.updates==1 &&
        visible && again.sheets==first.sheets && again.sheets!=zero.sheets);
}
fn test_two_materials_share_one_volume_capture_before_and_after_rewind()->Bool {
    return replay().fold(fn(ok)=>ok,fn(e)=>false);
}
fn warm(f:reg.Frame)->Result<f64,String> {
    let v=reg.values(f,"ash",r.point(31f64,31f64,31f64),fx.UV{u:0.25f64,v:0f64})?;
    return Ok(reg.at(v,"warm"));
}
fn edited()->Result<Bool,String> {
    let c=ready()?;
    let old=reg.capture(c,["ash","cloud"],0f64)?;
    let f=scene.populated()?;
    let next=field.stamp(f,field.event(0.25f64,0f64,0f64,field.brush([field.value("warm",0.7f64)])))?;
    let changed=reg.replace(old.next,ctx.paint("ash",next))?;
    let fresh=reg.capture(changed,["ash","cloud"],0f64)?;
    let now=warm(fresh)?;
    let original=warm(old)?;
    return Ok(old.reads==5 && old.updates==2 && fresh.reads==5 && fresh.updates==1 &&
        close(original,0.049247998744249344f64) && close(now,0.7492480278015137f64));
}
fn test_same_time_edits_preserve_the_old_frame_and_the_unedited_volume()->Bool {
    return edited().fold(fn(ok)=>ok,fn(e)=>false);
}
fn prior(q:grade.Query)->Option<grade.Reply> {
    if q.name=="gate" {return Some(grade.Reply{status:"ok",value:[grade.Value{name:"warm",amount:q.point.x}]});}
    return None;
}
fn test_query_probes_reach_the_caller_when_no_baked_grade_owns_the_address()->Bool {
    let q=grade.Query{name:"gate",point:r.point(0.8f64,0f64,0f64),args:j.null()};
    let answer=reg.probe(reg.empty(),q,fn(x)=>prior(x));
    return answer.reply==grade.Reply{status:"ok",value:[grade.Value{name:"warm",amount:0.8f64}]};
}


fn supplied(n:String,revision:u32)->reg.Input {
    return reg.Input{name:"heat",channels:["light","shade"],volume:true,revision:revision,data:j.number(n)};
}
fn addressed(f:reg.Frame,n:String,t:f64)->Result<Bool,String> {
    let p=r.point(3f64,6f64,-5f64);
    let q=reg.plan(f,"heat",p,fx.UV{u:13f64,v:20f64})?;
    let a=reg.answer(q,[Ok(0.4f64),Ok(0.7f64)])?;
    let valid=foldl(q.requests,true,fn(req)=>fn(ok)=>ok && req.position==p && req.time==t && req.source.data==j.number(n));
    return Ok(valid && length(q.requests)==2 && reg.at(a,"light")==0.4f64 && reg.at(a,"shade")==0.7f64);
}
fn external()->Result<Bool,String> {
    let c=reg.supplied(reg.empty(),supplied("123",1))?;
    let old=reg.capture(c,["heat"],1.5f64)?;
    let changed=reg.supplied(old.next,supplied("456",2))?;
    let fresh=reg.capture(changed,["heat"],1.5f64)?;
    let first=addressed(old,"123",1.5f64)?;
    let second=addressed(fresh,"456",1.5f64)?;
    return Ok(first && second);
}
fn test_custom_volume_keeps_xyz_time_and_independent_source_data_in_each_capture()->Bool {
    return external().fold(fn(ok)=>ok,fn(e)=>false);
}
