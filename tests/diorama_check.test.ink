module Studio.DioramaCheckTest;
import "../src/diorama_check.ink" as scene;
import "../src/diorama_data.ink" as data;
import "../src/portauthor_data_text.ink" as parser;
import "std:json" as j;

fn read(s:String)->j.Json {return parser.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn paths(problems:List<data.Problem>)->List<String> {return problems.map(fn(p)=>p.path);}
fn messages(problems:List<data.Problem>)->List<String> {return problems.map(fn(p)=>p.problem);}
fn test_unknown_style_short_circuits_after_document_keys_and_id()->Bool {
    let v=read("{\"id\":\"Bad\",\"solid\":[],\"style\":\"missing\"}");
    let problems=scene.check(v);
    return problems==[data.error("solid","nothing is called \"solid\" here","did you mean \"solids\"?"),
        data.error("id","a diorama needs an id of small letters, digits and dashes","for example \"old-shrine\""),
        data.error("style","there is no style called \"missing\"","styles: slate, moss, ember")];
}
fn test_nested_ids_registered_before_parent_including_disabled_modifier_shapes()->Bool {
    let v=read("{\"id\":\"test\",\"solids\":[{\"kind\":\"join\",\"how\":\"union\",\"id\":\"a\",\"a\":{\"kind\":\"ball\",\"id\":\"a\",\"at\":[0,0,0],\"r\":1},\"b\":{\"kind\":\"ball\",\"id\":\"a\",\"at\":[0,0,0],\"r\":1},\"size\":\"x\",\"modifiers\":[{\"id\":\"m\",\"kind\":\"mask\",\"mode\":\"keep\",\"enabled\":false,\"shape\":{\"kind\":\"ball\",\"id\":\"a\",\"at\":[1,0,1],\"r\":0.5}}]}]}");
    let issues=scene.check(v);
    return paths(issues)==["solids[0].b.id","solids[0].size","solids[0].modifiers[0].shape.id","solids[0].id"] &&
        messages(issues).at_or(3,"")=="two solids are called \"a\"";
}
fn test_misspelled_fields_are_reported_before_missing_fields_and_options()->Bool {
    let v=read("{\"id\":\"test\",\"solids\":[{\"kind\":\"box\",\"halff\":[1,2,3],\"group\":\"stone\"}]}");
    let problems=scene.check(v);
    return paths(problems)==["solids[0].halff","solids[0].at","solids[0].half","solids[0].group"] &&
        problems.at_or(0,data.error("","","")).hint=="did you mean \"half\"?" &&
        problems.at_or(1,data.error("","","")).hint=="a box needs: at, half";
}
fn test_valid_groups_parts_socket_warp_and_timeline_keys()->Bool {
    let v=read("{\"id\":\"part-2\",\"groups\":{\"fused\":{\"blend\":0.1}},\"solids\":[{\"kind\":\"ball\",\"at\":[0,0,0],\"r\":1,\"id\":\"host\",\"mat\":\"stone\",\"sockets\":{\"_tip\":{\"p\":[0,1,0],\"dir\":[0,1,0]}},\"group\":\"fused\",\"part\":\"top\",\"modifiers\":[{\"id\":\"warp\",\"kind\":\"warp\",\"stretch\":[0.02,20,1]}]}],\"parts\":{\"top\":{\"joint\":[0,0,0]}},\"motion\":[{\"do\":\"bob\",\"part\":\"top\",\"keys\":[0,0,1,1],\"loop\":1}],\"effects\":[{\"do\":\"lamp\",\"at\":[0,1,2],\"follow\":\"top\"}]}");
    return scene.check(v)==[];
}
fn test_modifier_order_and_error_paths_for_clips_masks_and_stretch()->Bool {
    let v=read("{\"id\":\"check\",\"solids\":[{\"kind\":\"ball\",\"at\":[0,0,0],\"r\":2,\"modifiers\":[{\"kind\":\"clip-plane\",\"id\":\"one\",\"normal\":[0,0,0],\"at\":[0,0,0]},{\"kind\":\"warp\",\"id\":\"one\",\"stretch\":[0.01,1,1]},{\"id\":\"cap\",\"kind\":\"mask\",\"mode\":\"cut\",\"shape\":{\"kind\":\"ground\"},\"cutSurface\":{\"material\":\"stoen\"}}]}]}");
    let output=scene.check(v);
    return paths(output)==["solids[0].modifiers[0].normal","solids[0].modifiers[1].id","solids[0].modifiers[1].stretch","solids[0].modifiers[2].cutSurface.material"] &&
        messages(output).at_or(0,"")=="a clip plane needs a nonzero normal";
}
fn test_motion_references_and_part_cycles_resolve_declared_members_only()->Bool {
    let v=read("{\"id\":\"sample\",\"solids\":[{\"kind\":\"ball\",\"at\":[0,0,0],\"r\":1,\"part\":\"head\"},{\"kind\":\"ball\",\"at\":[0,0,0],\"r\":1,\"part\":\"tail\"}],\"parts\":{\"tail\":{\"parent\":\"head\"},\"head\":{\"parent\":\"tail\"}},\"motion\":[{\"do\":\"bob\",\"part\":\"heads\",\"keys\":[]}],\"effects\":[{\"do\":\"rain\",\"rate\":-1}]}");
    let problems=scene.check(v);
    return paths(problems)==["parts.tail.parent","motion[0].part","motion[0].keys","effects[0].box","effects[0].rate"] &&
        problems.at_or(1,data.error("","","")).hint=="did you mean \"head\"?";
}
fn test_missing_geometry_shape_and_drawing_validators_both_run()->Bool {
    let v=read("{\"id\":\"test\",\"solids\":[{\"kind\":\"sweep\"},{\"kind\":\"stroke\"},{\"kind\":\"fill\"}]}");
    let issues=scene.check(v);
    return paths(issues)==["solids[0].brush","solids[0].poses","solids[0]","solids[1].points","solids[1]","solids[2].rings","solids[2]"] &&
        messages(issues).at_or(2,"")=="A sweep needs 1–1024 poses" && messages(issues).at_or(4,"")=="A stroke needs finite points in its drawing space";
}
fn test_camera_lens_and_environment_binding_check_independent_inputs()->Bool {
    let v=read("{\"id\":\"test\",\"solids\":[],\"camera\":{\"fov\":0,\"projection\":\"panorama\"},\"environmentPreset\":{}}");
    let rows=scene.check(v);
    return paths(rows)==["environmentPreset","camera.fov","camera","camera.projection"] &&
        messages(rows).at_or(2,"")=="Camera lens: vertical field of view must be in (0, pi)";
}
fn test_resolution_and_scaled_area_warnings_do_not_block_build()->Bool {
    let v=read("{\"id\":\"test\",\"solids\":[{\"kind\":\"ball\",\"at\":[1,1,1],\"r\":1,\"res\":0.005,\"transform\":{\"scale\":2}}]}");
    let rows=scene.check(v);
    return paths(rows)==["solids[0].res","solids"] && messages(rows).at_or(1,"")=="about 2016,000 splats by a rough count: heavy on a phone" &&
        scene.buildError(v,rows)=="";
}
fn test_custom_style_and_supplied_mesh_are_resolved_in_an_explicit_environment()->Bool {
    let v=read("{\"id\":\"assets\",\"style\":\"chalk\",\"solids\":[{\"kind\":\"mesh\",\"asset\":\"figure\",\"mat\":\"paper\"}]}");
    let registry=read("{\"chalk\":{\"roles\":{\"paper\":[0,1]},\"palette\":[0,1]}}");
    let missing=scene.checkWith(v,registry,j.object([]));
    return paths(missing)==["solids[0].asset"] && scene.checkWith(v,registry,read("{\"figure\":{}}"))==[];
}
