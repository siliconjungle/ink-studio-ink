module Studio.MediaGraphActionsTests;
import "std:json" as j;
import "../src/media_graph_actions.ink" as a;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;

fn group(bindings:List<j.Member>)->j.Json {return j.object([d.member("edit",j.object(bindings))]);}
fn contexts()->j.Json {
    let axis=j.object([v.str("input","pad:RightX"),v.num("deadZone",0.25f64),v.num("scale",-1f64)]);
    return group([v.entries("rotate",[axis,j.text("key:ArrowLeft")]),v.entries("pan",[j.text("pad:LeftX")])]);
}
fn test_axis_dead_zone_and_signed_levels()->Bool {
    let centered=j.object([v.num("pad:RightX",0.18f64),v.whole("pad:LeftX",0)]);
    let moved=j.object([v.num("pad:RightX",-0.625f64),v.num("pad:LeftX",-0.3f64)]);
    let levels=a.actions(moved,contexts(),"edit").fold(fn(x)=>x,fn(e)=>j.null());
    let expected=j.object([v.num("rotate",0.5f64),v.num("pan",-0.3f64)]);
    return levels==expected && a.actions(centered,contexts(),"edit")==Ok(j.object([v.whole("rotate",0),v.whole("pan",0)])) &&
        a.actions(j.object([v.whole("pad:LeftX",2)]),contexts(),"edit")==Err("Input values must be in [-1, 1]");
}
fn test_graph_boolean_and_equal_magnitude_keep_device_order()->Bool {
    let row=j.object([v.whole("pad:RightX",1),v.flag("key:ArrowLeft",true),d.member("pad:LeftX",j.object([])),v.whole("unused",3)]);
    let state=a.inputActions(row,contexts(),"edit").fold(fn(x)=>x.value,fn(e)=>j.null());
    let reverse=j.object([v.flag("key:ArrowLeft",true),v.whole("pad:RightX",1)]);
    return state==j.object([v.num("rotate",-1f64),v.whole("pan",0)]) &&
        a.inputActions(reverse,contexts(),"edit").fold(fn(x)=>v.value(x.value,"rotate")==1f64,fn(e)=>false) &&
        a.inputActions(row,contexts(),"missing")==Err("Unknown input context: missing");
}
fn binding(first:String,last:String)->j.Json {
    return j.object([v.str("input","key:KeyX"),v.entries("modifiers",[j.text(first),j.text(last)]),v.num("scale",0.5f64)]);
}
fn test_modifier_chords_do_not_capture_unmodified_state()->Bool {
    let edit=j.object([v.entries("focus",[binding("Shift","Alt"),j.text("mouse:Right")]),v.entries("inspect",[j.text("key:KeyX")])]);
    let menu=j.object([v.entries("confirm",[binding("Shift","Alt")])]);
    let map=j.object([d.member("edit",edit),d.member("menu",menu)]);
    let state=j.object([v.whole("key:KeyX",1)]);
    let actual=a.actions(state,map,"edit").fold(fn(x)=>x,fn(e)=>j.null());
    let expected=j.object([v.whole("focus",0),v.whole("inspect",1)]);
    let duplicate=group([v.entries("first",[binding("Alt","Shift")]),v.entries("second",[binding("Shift","Alt")])]);
    return actual==expected && a.actions(state,map,"menu")==Ok(j.object([v.whole("confirm",0)])) &&
        a.actions(state,duplicate,"edit")==Err("A control already has an action in edit: key:KeyX + Alt+Shift") &&
        a.actions(state,group([v.entries("bad",[binding("A","A")])]),"edit")==Err("Invalid input modifiers");
}
fn test_duplicate_bindings_and_profile_limits()->Bool {
    let bad=group([v.entries("select",[j.text("key:Enter")]),v.entries("undo",[j.text("key:Enter")])]);
    let malformed=group([v.entries("focus",[j.text("pad:_bad")])]);
    let tooMany=group([v.entries("focus",buffer_fill(17,j.text("key:Enter")).freeze())]);
    let dz=j.object([v.str("input","pad:0"),v.whole("deadZone",1)]);
    let state=j.object([]);
    return a.actions(state,bad,"edit").fold(fn(x)=>false,fn(e)=>true) &&
        a.actions(state,malformed,"edit")==Err("Invalid action binding") && a.actions(state,tooMany,"edit")==Err("Invalid input action") &&
        a.actions(state,group([v.entries("focus",[dz])]),"edit")==Err("Invalid action binding") &&
        a.actions(state,j.object([]),"edit")==Err("Input needs 1..16 contexts");
}
