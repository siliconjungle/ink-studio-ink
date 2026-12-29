module Studio.PaletteRecipeTests;
import "../src/portcolor_palette_recipe.ink" as p;
import "../src/portcolor_palette_path.ink" as path;
import "../src/portcolor_palette_roles.ink" as roles;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_raster.ink" as raster;
import "../src/js_math.ink" as math;

fn test_default_duotone_places_exact_anchors_at_center()->Bool {
    let cyan=p.duotone(c.rgb(0x4caaa7),c.rgb(0xedaa67),p.defaults());
    let primary=cyan.map(fn(v)=>p.ramp(v.ramps,"primary"));
    let accent=cyan.map(fn(v)=>p.ramp(v.ramps,"accent"));
    let words:List<u32>=[0x000101,0x000c09,0x0b302a,0x347d77,0x4caaa7,0x78bbbb,0xbfdcdd,0xe3edee,
        0x140501,0x452713,0xaf7848,0xedaa67,0xeebc88,0xefdbc2,0xf1eae1];
    return primary.map(fn(v)=>v.at_or(3,0))==Ok(0x4caaa7) && accent.map(fn(v)=>v.at_or(3,0))==Ok(0xedaa67) &&
        cyan.map(fn(v)=>v.palette)==Ok(words) && cyan.map(fn(v)=>v.rgb)==Ok(c.palette(words)) &&
        cyan.map(fn(v)=>roles.indices(v.roles,"background"))==Ok([0]) &&
        cyan.fold(fn(v)=>p.sampleRole(v,"background",0.5f64),fn(e)=>Err(e))==Ok(c.rgb(0x000101));
}
fn test_duotone_named_slots_and_independent_lightness_curve()->Bool {
    let curve=path.curve([0f64,1f64],[0.55f64,0.98f64],"linear");
    let style=p.Style{..p.style("accent"),curves:path.Channels{..path.channels(),lightness:Some(curve)}};
    let settings=p.Options{roles:Some([p.role("stone","primary"),p.shaped("glow",style,3)]),background:None};
    let a=p.duotone(c.rgb(0x4caaa7),c.rgb(0xedaa67),settings);
    let glow=a.map(fn(v)=>roles.indices(v.roles,"glow"));
    let stone=a.map(fn(v)=>roles.indices(v.roles,"stone"));
    let selected=a.map(fn(v)=>roles.indices(v.roles,"stone").map(fn(i)=>v.palette.at_or(i,0)));
    return glow==Ok([8,9,10]) && stone==Ok([1,2,3,4,5,6,7]) && a.map(fn(v)=>length(v.palette))==Ok(11) &&
        a.map(fn(v)=>roles.indices(v.roles,"background"))==Ok([0]) && selected==a.map(fn(v)=>p.ramp(v.ramps,"stone")) &&
        a.map(fn(v)=>p.ramp(v.ramps,"glow"))==Ok([0x836c60,0xe5a360,0xfef7ee]);
}
fn test_extracted_reference_to_compiled_role_and_snapshot()->Bool {
    let image=raster.indexed(6,1,[18,36,58,114,170,170,250,240,205],[1,3,2],[]);
    let swatches=raster.extract(image,3,"visible").fold(fn(report)=>c.parsePalette(report.palette),fn(e)=>Err(e));
    let source=swatches.fold(fn(rows)=>path.colors(rows),fn(e)=>path.words([]));
    let profile=path.transfer(source,c.rgb(0x9b7ecd),path.defaults());
    let saved=profile.fold(fn(v)=>path.snapshot(v),fn(e)=>path.words([]));
    let rows=[p.pathRole("stone",saved,9),p.fixed("lamp",c.rgb(0xffde9c))];
    let recipe=p.recipe(p.definition([p.anchor("a",c.rgb(0x7ab4bb))],rows));
    let copy=recipe.fold(fn(v)=>p.recipe(p.snapshot(v)),fn(e)=>Err(e));
    let lamp=recipe.map(fn(v)=>roles.indices(v.roles,"lamp"));
    return recipe.map(fn(v)=>v.palette)==copy.map(fn(v)=>v.palette) && lamp==Ok([10]) &&
        recipe.map(fn(v)=>v.palette)==Ok([0x000101,0x3f001e,0x5b1e46,0x743b71,0x8a5b9f,0x9b7ecd,
            0x91a0ed,0x87c3ff,0x95e2ff,0xb3fdff,0xffde9c]) &&
        recipe.fold(fn(v)=>p.sampleRole(v,"stone",0.33f64),fn(e)=>Err(e))==profile.fold(fn(v)=>path.sample(v,0.33f64),fn(e)=>Err(e)) &&
        recipe.fold(fn(v)=>p.sampleRole(v,"lamp",1f64),fn(e)=>Err(e))==Ok(c.rgb(0xffde9c));
}
fn test_default_reference_role_and_constant_inspection()->Bool {
    let source=path.words([0x10202b,0x42717c,0xd9d9b9]);
    let sources=[p.reference("stone","primary",source,7),p.fixed("ink",c.rgb(0x123456))];
    let a=p.recipe(p.definition([p.anchor("primary",c.rgb(0x9f85ca))],sources));
    let stone=a.fold(fn(v)=>p.inspectRole(v,"stone",0.5f64),fn(e)=>Err(e));
    let ink=a.fold(fn(v)=>p.inspectRole(v,"ink", -1f64),fn(e)=>Err(e));
    let copy=a.fold(fn(v)=>p.recipe(p.snapshot(v)),fn(e)=>Err(e));
    return stone.map(fn(v)=>v.hex)==Ok(0x9f85ca) && stone.map(fn(v)=>v.role)==Ok("stone") &&
        ink.map(fn(v)=>v.rgb)==Ok(c.rgb(0x123456)) && ink.map(fn(v)=>v.requested==v.mapped && !v.gamutMapped && v.shade==0f64)==Ok(true) &&
        a.map(fn(v)=>v.palette)==Ok([0x010103,0x3d233e,0x5f4168,0x806197,0x9f85ca,0x90adeb,0x89d3f7,0xa0f5f2,0x123456]) &&
        copy.map(fn(v)=>v.palette)==a.map(fn(v)=>v.palette);
}
fn test_single_shade_and_continuous_colors_share_only_the_quantized_table()->Bool {
    let raw=[0.223f64,0.542f64,0.172f64];
    let coat=p.shaped("coat",p.style("main"),1);
    let a=p.anchor("main",[0.036f64,0.588f64,0.932f64]);
    let def=p.Definition{anchors:[a],roles:[coat,p.fixed("lamp",raw)],background:Some([0.172f64,0.523f64,0.002f64])};
    let value=p.recipe(def);
    let background=value.fold(fn(v)=>p.inspectRole(v,"background",2f64),fn(e)=>Err(e));
    let midpoint=value.fold(fn(v)=>p.sampleRole(v,"coat",0.5f64),fn(e)=>Err(e));
    return value.map(fn(v)=>v.palette)==Ok([0x2c8501,0x0996ee,0x398a2c]) && midpoint.map(fn(v)=>c.packed(v))==Ok(0x0996ee) &&
        value.fold(fn(v)=>p.sampleRole(v,"lamp",0.33f64),fn(e)=>Err(e))==Ok(raw) &&
        value.map(fn(v)=>v.rgb.at_or(2,[]))==Ok(c.bytes(raw)) && background.map(fn(v)=>v.shade)==Ok(1f64) &&
        background.map(fn(v)=>v.rgb)==Ok(c.rgb(0x2c8501)) &&
        value.fold(fn(v)=>p.inspectRole(v,"unknown",1f64),fn(e)=>Err(e))==Err("Unknown palette role") &&
        value.fold(fn(v)=>p.sampleRole(v,"coat",math.nan()),fn(e)=>Err(e))==Err("Shade must be finite");
}
fn test_role_and_slot_budget_includes_background()->Bool {
    let a=p.anchor("a",c.rgb(0x123456));
    let first=p.shaped("a",p.style("a"),32);
    let second=p.shaped("b",p.Style{..p.style("a"),lightness:[0.48f64,0.48f64]},15);
    let full=p.recipe(p.definition([a],[first,second]));
    let overflow=p.recipe(p.definition([a],[first,p.Role{..second,steps:32}]));
    let unknown=p.recipe(p.definition([a],[p.role("oops","missing")]));
    return overflow==Err("Recipes allow up to 48 slots including background") && unknown==Err("Unknown role anchor") &&
        full.map(fn(v)=>length(v.palette))==Ok(48) && full.map(fn(v)=>roles.indices(v.roles,"b").at_or(14,0))==Ok(47) &&
        p.recipe(p.definition([a],[p.Role{..first,steps:33}]))==Err("Role steps must be in [1, 32]") &&
        p.recipe(p.definition([a],[p.Role{..first,steps:0}]))==Err("Role steps must be in [1, 32]");
}
fn test_invalid_role_sources_names_and_style_bounds()->Bool {
    let a=p.anchor("a",c.rgb(0x234567));
    let role=p.role("paint","a");
    let fixed=p.fixed("pin",c.rgb(0xff3322));
    let invalidStyles=[p.Style{..p.style("a"),lightness:[0.7f64,0.6f64]},p.Style{..p.style("a"),hueShift:[361f64,1f64]},
        p.Style{..p.style("a"),chromaScale:[1f64,8.1f64,1f64]},p.Style{..p.style("a"),chromaScale:[1f64,1f64]}];
    let bad=invalidStyles.map(fn(s)=>p.shaped("paint",s,4)).concat([p.Role{..fixed,steps:2},p.role("background","a"),
        p.role("constructor","a"),p.pathRole("empty",path.words([]),2),p.fixed("raw",[0f64,1.2f64,0f64])]);
    let errors=bad.map(fn(item)=>p.recipe(p.definition([a],[item])).fold(fn(v)=>false,fn(e)=>true));
    let rejected=[p.definition([a,a],[role]),p.definition([a],[role,role]),p.definition([a],[]),p.definition([],[fixed]),
        p.definition([p.anchor("__proto__",a.color)],[fixed]),p.definition([p.anchor("",a.color)],[fixed])];
    return errors==buffer_fill(length(bad),true).freeze() &&
        rejected.filter(fn(def)=>p.recipe(def).fold(fn(v)=>true,fn(e)=>false))==[] &&
        p.duotone(a.color,[0f64,0f64],p.defaults())==Err("Use 1 to 32 named anchors and normalized RGB") &&
        p.duotone(a.color,a.color,p.Options{..p.defaults(),roles:Some([])})==Err("Invalid roles or reserved background name");
}
fn test_authored_name_length_and_role_count_limits()->Bool {
    let label=repeat_until(64,"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,"🌙"));
    let long=string_concat(label,"a");
    let anchors=c.series(32).map(fn(i)=>p.anchor(c.hex(i),c.rgb(i)));
    let paint=c.series(32).map(fn(i)=>p.fixed(c.hex(i),c.rgb(i)));
    let full=p.recipe(p.definition(anchors,paint));
    let names=p.recipe(p.definition([p.anchor(label,c.rgb(0xffcc33))],[p.shaped(label,p.style(label),1)]));
    let extra=p.definition(anchors,paint.concat([p.fixed("extra",c.rgb(0))]));
    let tooMany=p.definition(anchors.concat([p.anchor("extra",c.rgb(0))]),paint);
    return full.map(fn(v)=>length(v.palette))==Ok(33) && names.map(fn(v)=>p.ramp(v.ramps,label))==Ok([0xffcc33]) &&
        p.recipe(p.definition(anchors,[p.fixed(long,c.rgb(0))]))==Err("Invalid roles or reserved background name") &&
        p.recipe(extra)==Err("Invalid roles or reserved background name") &&
        p.recipe(tooMany)==Err("Use 1 to 32 named anchors and normalized RGB");
}
