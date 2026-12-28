module Studio.RenderFieldQueryTests;
import "std:json" as json;
import "../src/render_field_query.ink" as query;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_select.ink" as pick;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/pixel_look.ink" as pixel;
import "../src/rig.ink" as r;

// ee23e527 splat-effects.prepareMask and rendering/color-stages.upload.
// A probe at x<0 deliberately returns a non-ok status WITH a value.
// At x>1 the requested property is boolean, which is never a mask.
fn pair(key:String,value:json.Json)->json.Json {
    return json.object([json.Member{key:key,value:value}]);
}
fn args()->json.Json {return pair("site",json.text("well"));}
fn rain()->query.Query {
    return query.Query{..query.field("world/rain"),args:Some(args()),path:["bands","1","wet"]};
}
fn at(p:r.Point)->query.Reply {
    let wet=if p.x>1f64 {json.boolean(true)} else {query.scalar(p.x)};
    let bands=json.array([json.null(),pair("wet",wet)]);
    return query.Reply{status:if p.x<0f64 {"miss"} else {"ok"},value:pair("bands",bands)};
}
fn probe(a:query.Address)->query.Reply {
    if a.field!="world/rain" || a.args!=Some(args()) {return query.unavailable();}
    return match a.target {
        query.Target.Point(p)=>at(p),query.Target.Unset=>query.unavailable(),
        query.Target.Selector(v)=>query.unavailable(),
    };
}
fn channel(q:query.Query,world:Bool,mode:u32)->Result<mat.Mask,String> {
    let src=masks.queried(q)?;
    return mat.projected(src,world,0f64,1f64,mode,true);
}
fn input(x:f64)->c.Source {
    let rest=c.Point{x:0.25f64,y:0f64,z:0f64};
    let sample=c.Sample{position:rest,worldPosition:c.Point{x:x,y:0.5f64,z:0f64},normal:[],time:0f64};
    return c.Source{packed:0,color:c.rgb(0f64,0f64,0f64),albedo:[],cacheKey:0,sample:[sample]};
}
fn positions()->List<f64> {return [-0.25f64,0f64,0.25f64,0.5f64,0.75f64,1f64,1.25f64];}
fn readAt(m:mat.Mask,x:f64)->f64 {
    return mat.coverageWith(m,input(x),fn(a)=>probe(a));
}
fn ramp(m:mat.Mask)->List<f64> {return positions().map(fn(x)=>readAt(m,x));}
fn coverage(q:query.Query,world:Bool,mode:u32)->List<f64> {
    return channel(q,world,mode).fold(fn(m)=>ramp(m),fn(err)=>[]);
}
fn alternate()->query.Query {return query.Query{..rain(),fallback:Some(0.75f64)};}
fn test_world_query_requires_a_successful_finite_nested_number_before_inversion()->Bool {
    return coverage(rain(),true,0)==[0f64,1f64,0.84375f64,0.5f64,0.15625f64,0f64,0f64] &&
        coverage(alternate(),true,2)==[0.25f64,1f64,0.75f64,0.5f64,0.25f64,0f64,0.25f64];
}
fn test_rest_queries_use_the_rest_point_even_when_the_world_point_is_outside()->Bool {
    return coverage(rain(),false,0)==positions().map(fn(x)=>0.84375f64);
}
fn test_an_absent_query_context_has_the_same_fallback_as_a_missed_point()->Bool {
    return channel(alternate(),true,2).fold(fn(m)=>mat.coverage(m,input(0f64))==0.25f64,fn(e)=>false) &&
        channel(rain(),true,2).fold(fn(m)=>mat.coverage(m,input(0f64))==0f64,fn(e)=>false);
}
fn test_property_paths_distinguish_missing_null_length_and_noncanonical_array_indices()->Bool {
    let root=at(r.zero());
    return query.read(root,["bands","0"])==Some(json.null()) && query.read(root,["bands","01"])==None &&
        query.read(root,["bands","length"])==Some(json.number("2")) && query.read(root,["constructor"])==None &&
        query.read(query.ok(json.text("éab")),["1"])==Some(json.text("a"));
}
fn test_path_lengths_and_argument_records_are_validated_before_any_probe()->Bool {
    let paths:Buffer<String>=buffer_fill(64," ");
    let keys=paths.freeze();
    return query.valid(query.Query{..rain(),path:keys}) && !query.valid(query.Query{..rain(),path:keys.concat(["x"])}) &&
        !query.valid(query.Query{..rain(),path:[""]}) && !query.valid(query.Query{..rain(),args:Some(json.array([]))}) &&
        !query.valid(query.field("  ")) && !query.valid(query.Query{..rain(),fallback:Some(f64_from_bits(9218868437227405312))});
}
fn world()->mat.World {
    var rest:Buffer<f32>=buffer_fill(112,0.0);
    var i:u32=0;
    for x in positions() {
        rest=rest.set(i,f32_from_f64(x)).set(i+1,0.5).set(i+7,7360560.0);
        i=i+16;
    }
    let blank:Buffer<f32>=buffer_fill(112,0.0);
    return mat.World{..mat.world(7,blank.freeze()),rest:Some(rest.freeze())};
}
fn book()->look.Book {
    return look.book([[pixel.step("exposure",0.5f64)],[pixel.step("saturation",1.5f64)]]);
}
fn rules()->Result<mat.Rules,String> {
    let a=channel(rain(),true,0)?;
    let b=channel(alternate(),true,2)?;
    let m=mat.Rule{..mat.rule("material",0),stack:c.Active{id:0,weight:0.6f64,stackAmount:1f64},mask:Some(a)};
    let l=mat.Rule{..mat.rule("lit",1),stack:c.Active{id:1,weight:0.3f64,stackAmount:1f64},mask:Some(b)};
    return Ok(mat.Rules{global:[m,l],surfaces:[]});
}
fn target()->pick.Selection {
    let meta=art.Metadata{objects:[art.Label.Text(""),art.Label.Text("Fountain")],materials:[],surfaces:[],
        targets:[],objectIds:[1,1,1,1,1,1,1],materialIds:[],targetIds:[]};
    let clause=art.Rule{fields:[art.text("object","Fountain")]};
    return pick.Selection{..pick.selection(meta),selectors:[Some(clause),None]};
}
fn upload(active:mat.Plan)->c.Upload {
    return mat.emitWith(active,fn(a)=>probe(a));
}
fn sceneUpload(active:Bool)->Result<c.Upload,String> {
    let settings=rules()?;
    let configured=c.Upload{..c.defaults(),skipMasks:!active};
    let prepared=pick.prepare(world(),book(),settings,configured,target())?;
    return Ok(upload(prepared));
}
fn scene(active:Bool)->Result<look.Source,String> {
    let u=sceneUpload(active)?;
    return look.prepare(book(),u,7,1);
}
fn words()->List<u32> {
    return [0,0,0,0x3f800000,0x3d3fa000,0x3d9fa000,0x3ddf8000,0x40000000,
        0x3d21a000,0x3d86c000,0x3dbca000,0x40400000,0x3cbfa000,0x3d1fa000,0x3d5f8000,0x40800000,
        0x3bef8000,0x3c47a000,0x3c8bc000,0x3f800000,0,0,0,0,0,0,0,0x3f800000];
}
fn test_nested_query_controls_all_seven_authored_material_deltas_and_lit_slots()->Bool {
    return scene(true).fold(fn(s)=>s.stages.surfaces.rows.take(28)==words(),fn(err)=>false);
}
fn taps(s:look.Source,slot:u32)->List<u32> {
    let ids:List<u32>=[12,122,1511];
    return ids.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn lit(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==4 && taps(s,1)==[0xff000083,0xff2900f0,0xff6c1477] &&
        taps(s,2)==[0xff00008d,0xff2500ff,0xff710f7d] && taps(s,3)==[0xff000089,0xff2700fb,0xff6f117b] &&
        taps(s,4)==[0xff000087,0xff2800f6,0xff6e1279];
}
fn test_four_distinct_lighting_lookups_include_the_reused_missing_value_group()->Bool {
    return scene(true).fold(fn(s)=>lit(s),fn(err)=>false);
}
fn test_skip_masks_removes_the_selected_and_global_query_rules()->Bool {
    return scene(false).fold(fn(s)=>!s.stages.surfaces.used && length(s.stages.surfaces.groups)==0,fn(err)=>false);
}
