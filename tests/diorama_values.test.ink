module Studio.DioramaValuesTest;
import "../src/diorama_values.ink" as v;
import "../src/diorama_schema.ink" as schema;
import "../src/diorama_data.ink" as data;
import "../src/portauthor_data_text.ink" as text;
import "std:json" as j;

fn read(s:String)->j.Json {return text.parse(s).fold(fn(raw)=>raw,fn(e)=>j.null());}
fn test_schema_distinguishes_solid_operands_from_modifier_tools_and_fence_endpoints()->Bool {
    let join=schema.solid("join").need;
    let tool=schema.operation("join",true).need;
    return length(schema.kinds())==28 && length(schema.modifiers())==10 &&
        join.map(fn(f)=>f.key)==["how","a","b"] && tool.map(fn(f)=>f.key)==["how","shape"] &&
        schema.solid("fence").need.map(fn(f)=>f.kind)==["vec3","vec3"] &&
        schema.operation("warp",true).may.at_or(2,schema.field("","")).kind=="vec2";
}
fn test_suggestions_keep_the_first_tie_and_require_fewer_than_three_edits()->Bool {
    return v.suggest("blal",schema.kinds(),"none")=="did you mean \"ball\"?" &&
        v.suggest("kit",["sit","fit"],"none")=="did you mean \"sit\"?" &&
        v.suggest("aaa",["bbb"],"none")=="none" && v.suggest("extru",["extrude"],"none")=="did you mean \"extrude\"?";
}
fn test_bad_profile_reports_the_complete_union_and_serialized_value()->Bool {
    let msg="this should be a number or two numbers or a list of [height 0..1, radius] pairs";
    return v.value(read("[[0,1],[1,2]]"),"num|vec2|profile","r")==[] &&
        v.value(read("[[0,1],[1,\"x\"]]"),"num|vec2|profile","r")==[data.error("r",msg,"it is [[0,1],[1,\"x\"]]")] &&
        v.value(read("[1,2,3]"),"num|vec2","r")==[data.error("r","this should be a number or two numbers","it is [1,2,3]")];
}
fn test_material_ramp_override_and_model_channel_ranges()->Bool {
    let roles=read("{\"stone\":[0,1]}");
    let valid=read("{\"ramp\":[1,0],\"model\":{\"color\":[1,0.7,0],\"emission\":[0,5,1],\"masks\":{\"edge-0\":1}}}");
    let invalid=read("{\"role\":\"stone\",\"model\":{\"color\":[1.01,0,0],\"normal\":[0,0,0],\"masks\":{\"bad key\":1}}}");
    let errors=v.material(invalid,"m",roles,2);
    return v.material(valid,"m",roles,2)==[] && errors.map(fn(p)=>p.path)==["m.model.color","m.model.normal","m.model.masks"] &&
        v.material(read("{\"ramp\":[0,2]}"),"m",roles,2)==[data.error("m.ramp","a ramp is a list of palette numbers (0 to 1)","")];
}
fn test_palette_bounds_and_role_errors_follow_declaration_order()->Bool {
    let ramp=read("{\"red\":[0,47],\"wrong\":[-1,48],\"empty\":[]}");
    let two=v.palette(j.array(buffer_fill(48,j.number("1")).freeze()),ramp);
    return two.map(fn(p)=>p.path)==["roles.wrong","roles.wrong","roles.empty"] &&
        length(v.palette(j.array(buffer_fill(49,j.number("1")).freeze()),j.object([])))==1;
}
