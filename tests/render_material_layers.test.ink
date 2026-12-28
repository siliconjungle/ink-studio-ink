module Studio.RenderMaterialLayersTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material_surface.ink" as surface;
import "../src/render_material_stacks.ink" as stack;
import "../src/pixel_values.ink" as v;
import "../src/render_field_query.ink" as query;

// ee23e527 surface-look.js merge(), applied both to layer settings and
// to the immutable materialOverrides retained for subsequent edits.
fn lookup()->j.Json {
    let empty:Buffer<j.Json>=Buffer.empty();
    let data=repeat(24,empty,fn(i)=>fn(a)=>a.push(query.scalar(f64_from_u32(i)/23f64)));
    let contract=f.set("input",j.text("display-p3-linear"));
    return j.object([f.n("size","2"),f.member("data",j.array(data.freeze())),f.member("color",contract)]);
}
fn field(kind:String,key:String,raw:j.Json)->j.Json {
    return j.object([f.text("type",kind),f.member(key,raw)]);
}
fn film(rows:List<j.Json>)->j.Json {
    return j.object([f.text("name","Film"),f.member("steps",j.array(rows))]);
}
fn normalized()->j.Json {
    let table=lookup();
    let tone=field("colorLut","lut",table);
    let paint=field("colorStack","stack",film([field("lut","lut",table)]));
    let layers=j.object([f.member("tone",tone),f.member("paint",paint),f.member("silk",f.silk())]);
    let result=surface.normalize(f.set("layers",layers)).fold(fn(doc)=>doc,fn(error)=>j.null());
    return f.at(result,"layers");
}
fn lut(layers:j.Json)->j.Json {return f.at(f.at(layers,"tone"),"lut");}
fn test_a_lut_keeps_its_data_and_fills_the_red_fastest_table_defaults()->Bool {
    let raw=lut(normalized());
    return f.at(raw,"data")==f.at(lookup(),"data") && f.at(raw,"format")==j.text("ink-studio/lut") &&
        f.number(raw,"version")==1f64 && f.at(raw,"interpolation")==j.text("tetrahedral") &&
        f.channels(f.at(raw,"domainMin"))==[0f64,0f64,0f64] && f.channels(f.at(raw,"domainMax"))==[1f64,1f64,1f64];
}
fn test_lut_contract_canonicalizes_the_primaries_and_default_output()->Bool {
    let contract=f.at(lut(normalized()),"color");
    let front=f.at(contract,"input");
    let back=f.at(contract,"output");
    return f.at(front,"space")==j.text("display-p3-linear") && f.at(back,"space")==j.text("srgb") &&
        f.at(front,"outOfRange")==j.text("preserve") && f.at(front,"range")==f.at(back,"range") &&
        f.channels(f.at(f.at(front,"range"),"max"))==[1f64,1f64,1f64];
}
fn test_stack_and_direct_tables_agree_without_touching_the_authored_sheen()->Bool {
    let layers=normalized();
    let filmStack=f.at(f.at(layers,"paint"),"stack");
    let step=v.items(f.at(filmStack,"steps")).at_or(0,j.null());
    return f.at(step,"lut")==lut(layers) && f.at(layers,"silk")==f.silk() &&
        surface.normalize(layers)==Ok(layers);
}
fn failed(raw:j.Json)->Bool {return surface.normalize(raw).fold(fn(doc)=>false,fn(error)=>true);}
fn test_reject_invalid_table_or_step_while_preserving_a_disabled_stack()->Bool {
    let disabled=field("colorStack","stack",j.boolean(false));
    return failed(field("colorLut","lut",f.num("size","3"))) &&
        failed(field("colorStack","stack",film([f.set("type",j.text("missing"))]))) &&
        surface.normalize(disabled)==Ok(disabled);
}
fn baked(index:String)->j.Json {
    let errors=j.object([f.text("mode","exact"),f.n("maxChannelError","0"),f.n("rmse","0")]);
    let source=film([field("lut","lut",lookup())]);
    let roles=f.set("leaf",j.array([j.number(index)]));
    let data=j.object([f.member("palette",f.pair("0","255")),f.member("source",source),
        f.member("roles",roles),f.member("error",errors)]);
    let map=f.set("type",j.text("paletteRemap"));
    return j.object([f.text("name","Spring"),f.member("steps",j.array([map])),f.member("baked",data)]);
}
fn test_baked_palette_roles_require_valid_swatches_and_keep_the_editable_source()->Bool {
    let good=stack.stack(baked("1")).fold(fn(doc)=>doc,fn(issue)=>j.null());
    let source=f.at(f.at(good,"baked"),"source");
    let item=v.items(f.at(source,"steps")).at_or(0,j.null());
    return f.at(f.at(item,"lut"),"format")==j.text("ink-studio/lut") &&
        stack.stack(baked("2")).fold(fn(doc)=>false,fn(issue)=>true);
}
