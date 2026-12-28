module Studio.RenderStageDriverTests;

import "std:json" as json;
import "render_driven_fixture.ink" as fixture;
import "render_look_fixture.ink" as f;
import "../src/render_look_templates.ink" as doc;
import "../src/render_look_inputs.ink" as inputs;
import "../src/render_stage_driver.ink" as driven;
import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_material.ink" as mat;
import "../src/render_shadow_art.ink" as art;
import "../src/render_color_stages.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// Pinned render-stages.prepare and trace. Start from packed #305070,
// x=.125 at rest. Apply a .9 weighted mask then a .6 frame rule with
// the same look inputs but an explicit false mask override.
fn world()->mat.World {
    let rest:Buffer<f32>=buffer_fill(16,0.0);
    let words=rest.set(0,0.125).set(7,7360560.0);
    return mat.world(1,words.freeze());
}
fn rules()->List<driven.Entry> {
    let paint=driven.Entry{..driven.entry("material",0,fixture.paint()),weight:0.9f64};
    let frame=driven.Entry{..driven.entry("frame",0,fixture.frame()),weight:0.6f64};
    return [paint,frame];
}
fn close(a:c.RGB,b:c.RGB)->Bool {
    return g.abs(a.r-b.r)<1e-9f64 && g.abs(a.g-b.g)<1e-9f64 && g.abs(a.b-b.b)<1e-9f64;
}
record Pair {color:c.RGB,frame:c.RGB,weight:f64,}
fn pair(p:driven.Plan)->Result<Pair,String> {
    let prepared=driven.surfaces(p,world(),art.unnamed(),[],c.defaults())?;
    let u=mat.emit(prepared);
    let source=look.prepare(p.book,u,1,1)?;
    let surface=u.surfaces.at_or(0,c.Surface{packed:0,painted:false,paint:c.black(),shade:[]});
    let output=look.trace(source,r.zero(),surface.paint);
    let weight=foldl(output.contributions,0f64,fn(rule)=>fn(n)=>n+rule.effectiveWeight);
    return Ok(Pair{color:surface.paint,frame:output.rgb,weight:weight});
}
fn matchPair(time:f64,a:c.RGB,b:c.RGB)->Bool {
    return combined(time).fold(fn(values)=>close(values.color,a) && close(values.frame,b) &&
        g.abs(values.weight-0.36f64)<1e-12f64,fn(err)=>false);
}
fn combined(time:f64)->Result<Pair,String> {
    let state=f.scene(time)?;
    let plan=driven.prepare(rules(),state,None)?;
    return pair(plan);
}
fn test_a_single_uniform_input_snapshot_reaches_material_and_frame_color()->Bool {
    return matchPair(0.75f64,c.rgb(0.19825207482020316f64,0.3313584969934897f64,0.46446491916677624f64),
        c.rgb(0.22637476321529668f64,0.3810237682649993f64,0.535672773314702f64));
}
fn test_reversing_time_recomputes_exposure_and_the_uninverted_mask_edge()->Bool {
    return matchPair(2.5f64,c.rgb(0.21828563622531538f64,0.3666245105883122f64,0.5149633849513091f64),
        c.rgb(0.24923087099696345f64,0.4215776214833143f64,0.5939243719696653f64)) &&
        matchPair(0.5f64,c.rgb(0.18787529411764706f64,0.31378901960784317f64,0.4397027450980392f64),
            c.rgb(0.18691205411764705f64,0.31395900313725494f64,0.4410059521568627f64));
}

// tests/look-inputs.test.js:22 and :101 use the same [0,0], [2,1]
// track. The steel rule interpolates continuously. The optical palette
// switches on at weight .5, including the exact keyframe sample time.
fn timeline(time:f64)->Result<inputs.Session,String> {
    let keys=[inputs.key(0f64,0f64),inputs.key(2f64,1f64)];
    let binding=inputs.binding(0f64,[f.pair("red",f.number("1"))]);
    let b=inputs.Binding{..binding,control:Some(inputs.keyed(f.time(),keys,false))};
    let plan=inputs.session(time,[b])?;
    return Ok(inputs.local(plan));
}
fn heat()->doc.Layout {
    let z=json.number("0");
    let zero=json.array([z,z,z]);
    let offset=json.array([f.param("red"),z,z]);
    let op=json.object([f.pair("type",json.text("channelMix")),f.pair("matrix",json.array([zero,zero,zero])),f.pair("offset",offset)]);
    let stack=json.object([f.pair("name",json.text("Steel heat")),f.pair("steps",json.array([op]))]);
    return doc.Layout{..doc.empty(),stack:Some(stack)};
}
fn steel()->driven.Entry {
    let select=art.Rule{fields:[art.text("object","steel")]};
    return driven.Entry{..driven.entry("lit",0,heat()),selector:Some(select)};
}
fn steelMetadata(name:String)->art.Metadata {
    return art.Metadata{..art.unnamed(),objects:[art.Label.Text(""),art.Label.Text(name)],objectIds:[1]};
}
fn steelColor(time:f64,name:String)->Result<c.RGB,String> {
    let s=timeline(time)?;
    let p=driven.prepare([steel()],s,None)?;
    let display=driven.display(p,world(),steelMetadata(name),c.defaults(),1,1)?;
    return Ok(look.previewLit(display,1,c.black()));
}
fn lit(time:f64,name:String)->u32 {
    return steelColor(time,name).fold(fn(v)=>c.litWord(v),fn(e)=>0);
}
fn test_original_steel_heat_reuses_the_same_geometry_in_any_frame_order()->Bool {
    let hot=lit(2f64,"steel");
    let cold=lit(0f64,"steel");
    let warm=lit(1f64,"steel");
    return hot==0xff0000ff && cold==0xff000000 && warm==0xff000080 && lit(2f64,"steel")==hot;
}
fn test_steel_only_drives_the_selected_surface()->Bool {
    return lit(0.8f64,"steel")==0xff000066 && lit(2f64,"wood")==0xff000000;
}
fn red()->doc.Layout {
    return doc.Layout{..doc.empty(),swatches:Some(json.array([json.text("#ff0000")]))};
}
fn waterEntry()->driven.Entry {
    let where=art.Rule{fields:[art.text("medium","pool")]};
    return driven.Entry{..driven.entry("palette",0,red()),selector:Some(where)};
}
fn wet()->c.Upload {
    let pool=c.Pool{..c.dry(),wet:true,linked:true};
    return c.Upload{..c.defaults(),pool:pool,planned:true,optics:true};
}
fn optics(time:f64,medium:String,u:c.Upload)->Result<c.Pool,String> {
    let s=timeline(time)?;
    let o=driven.optics([waterEntry()],s)?;
    let applied=driven.water(o,medium,u);
    let out=look.prepare(o.plan.book,applied,1,1)?;
    return Ok(c.bindPoolOptics(out.stages,true).pool);
}
fn colored(time:f64,medium:String,want:c.RGB)->Bool {
    return optics(time,medium,wet()).fold(fn(pool)=>pool.tint==want && pool.deepTint==want &&
        pool.surface==want,fn(e)=>false);
}
fn test_the_optical_palette_switches_on_at_half_strength_and_only_in_its_medium()->Bool {
    return colored(0.8f64,"pool",c.black()) && colored(1f64,"pool",c.rgb(1f64,0f64,0f64)) &&
        colored(2f64,"brook",c.black());
}
fn test_an_inactive_optical_or_filtered_pass_cannot_recolor_the_pool()->Bool {
    let a=c.Upload{..wet(),optics:false};
    let b=c.Upload{..wet(),stage:"frame"};
    return optics(2f64,"pool",a).fold(fn(pool)=>pool.tint==c.black(),fn(e)=>false) &&
        optics(2f64,"pool",b).fold(fn(pool)=>pool.tint==c.black(),fn(e)=>false);
}
fn paletteCount(s:inputs.Session)->Result<u32,String> {
    let p=driven.prepare([driven.entry("palette",0,red())],s,None)?;
    let display=driven.display(p,mat.world(0,[]),art.unnamed(),c.defaults(),1,1)?;
    return Ok(length(display.stages.palettes));
}
fn postCount(time:f64)->u32 {
    return timeline(time).fold(fn(s)=>paletteCount(s).fold(fn(n)=>n,fn(err)=>9),fn(e)=>9);
}
fn test_post_palette_uses_the_same_binary_threshold_as_the_optical_palette()->Bool {
    return postCount(0.8f64)==0 && postCount(1f64)==1;
}
fn test_a_palette_with_no_strength_driver_preserves_the_authored_rule_weight()->Bool {
    let b=inputs.binding(0.2f64,[]);
    return inputs.session(0f64,[b]).fold(fn(plan)=>paletteCount(inputs.local(plan)).fold(fn(n)=>n==1,fn(e)=>false),fn(e)=>false);
}
fn invalid(s:inputs.Session,entry:driven.Entry)->Bool {
    return driven.prepare([entry],s,None).fold(fn(out)=>false,fn(e)=>true);
}
fn rejects(s:inputs.Session)->Bool {
    let e=steel();
    return invalid(s,driven.Entry{..e,binding:1}) && invalid(s,driven.Entry{..e,weight:1.1f64}) &&
        invalid(s,driven.Entry{..e,order:0.25f64}) && invalid(s,driven.Entry{..e,stage:"palette"});
}
fn test_unknown_bindings_invalid_weights_and_conflicting_stages_fail_before_upload()->Bool {
    return timeline(0f64).fold(fn(s)=>rejects(s),fn(e)=>false);
}
fn test_optics_require_a_selector_and_a_uniform_rule()->Bool {
    return f.scene(1f64).fold(fn(s)=>invalidOptics(s),fn(e)=>false);
}
fn invalidOptics(s:inputs.Session)->Bool {
    let mask=driven.Entry{..steel(),layout:fixture.paint()};
    return driven.optics([mask],s).fold(fn(o)=>false,fn(e)=>true) &&
        driven.optics([driven.entry("palette",0,red())],s).fold(fn(o)=>false,fn(e)=>true);
}
