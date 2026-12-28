module Studio.RenderStageSelectTests;
import "../src/render_stage_select.ink" as pick;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/render_shadow_art.ink" as art;
import "../src/pixel_look.ink" as pixel;
import "../src/rig.ink" as r;

// ee23e527 target-selectors.js, render-stages.js and rendering/color-stages.js.
// The fixture below was passed to plan(...).at(i), then to the original
// upload(world,"",false,false) with a recording texture driver. The
// glass bit lives in world.data. Only anim.base holds the surface paint.
fn scene()->mat.World {
    let glass:List<f32>=[0.0,0.0,256.0,0.0,0.0,256.0,256.0,256.0,0.0,256.0,0.0,0.0];
    let ids:List<f32>=[1.0,1.0,1.0,1.0,1.0,1.0,1.0,0.0,0.0,0.0,2.0,1.0];
    var data:Buffer<f32>=buffer_fill(192,0.0);
    var rest:Buffer<f32>=buffer_fill(192,0.0);
    var slots:Buffer<f32>=buffer_fill(96,0.0);
    for i in 0..12 {
        data=data.set(16*i+11,glass.at_or(i,0.0));
        rest=rest.set(16*i+7,7360560.0);
        slots=slots.set(8*i,ids.at_or(i,0.0)).set(8*i+1,99.0);
    }
    let w=mat.World{..mat.world(12,data.freeze()),rest:Some(rest.freeze())};
    return pick.bindSurfaces(w,slots.freeze());
}
fn metadata()->art.Metadata {
    let none=art.Label.Text("");
    let rim=art.Target{..art.target(),entity:art.Label.Text("Pilgrim"),surface:"Lens",part:"rim",
        tags:["ice"],prefabs:["arch"]};
    let sun=art.Target{..art.target(),markLayer:"gilt",mark:"sun"};
    return art.Metadata{objects:[none,art.Label.Id(7f64),art.Label.Text("7"),art.Label.Text("Window")],
        materials:[none,art.Label.Text("Pewter")],surfaces:["Clerestory","Gate"],
        targets:[art.target(),rim,sun,art.target()],objectIds:[1,2,1,1,1,1,1,3,0,0,1,1],
        materialIds:[1,1,1,1,1,1,1,1,1,1,1,1],targetIds:[0,0,0,1,2,3,0,0,0,0,0,0]};
}
fn clause(fields:List<art.Clause>)->Option<art.Rule> {return Some(art.Rule{fields:fields});}
fn selectors()->List<Option<art.Rule>> {
    let part=clause([art.text("tag","ice"),art.text("part","rim"),art.text("prefab","arch")]);
    let glass=clause([art.text("medium","Clerestory"),art.text("mediumKind","glass")]);
    let lens=clause([art.text("entity","Pilgrim"),art.text("surface","Lens"),art.text("material","Pewter")]);
    let sun=clause([art.text("markLayer","gilt"),art.text("mark","sun")]);
    let water=clause([art.text("mediumKind","water"),art.text("medium","Pond")]);
    return [clause([art.id("object",7f64)]),part,glass,lens,sun,water,clause([art.text("object","7")]),None,
        clause([art.text("surface","Clerestory")]),clause([art.text("mediumKind","glass")]),
        clause([art.text("medium","Window")])];
}
fn setup()->pick.Selection {
    let blank=pick.Medium{name:"",kind:""};
    let pond=pick.Medium{name:"Pond",kind:"water"};
    return pick.Selection{meta:metadata(),media:[blank,blank,blank,pond],selectors:selectors()};
}
fn exposure(v:f64)->List<pixel.Step> {return [pixel.step("exposure",v)];}
fn saturation(v:f64)->List<pixel.Step> {return [pixel.step("saturation",v)];}
fn book()->look.Book {
    return look.book([exposure(0.5f64),saturation(0f64),exposure(-0.5f64),saturation(0f64),exposure(-0.25f64),
        exposure(1f64),exposure(1f64),saturation(1.5f64),exposure(-1f64),saturation(1.5f64),exposure(1f64)]);
}
fn entry(stage:String,id:u32,order:f64,weight:f64)->mat.Rule {
    return mat.Rule{stage:stage,stack:c.Active{id:id,weight:weight,stackAmount:1f64},order:order,mask:None};
}
fn rules()->mat.Rules {
    let global=[entry("material",0,2f64,0.6f64),entry("material",1,1f64,0.5f64),
        entry("lit",2,2f64,0.8f64),entry("lit",3,0f64,0.65f64),entry("material",4,1f64,0.2f64),
        entry("lit",5,0f64,0.5f64),entry("material",6,2f64,0.5f64),
        entry("material",7,1f64,0.6f64),entry("lit",10,4f64,1f64)];
    let local=[entry("material",8,1f64,0.5f64),entry("lit",9,-1f64,0.3f64)];
    return mat.Rules{global:global,surfaces:[local,[]]};
}
fn source(stage:String)->Result<look.Source,String> {
    let b=book();
    let u=pick.upload(scene(),b,rules(),c.Upload{..c.defaults(),stage:stage},setup())?;
    return look.prepare(b,u,4,3);
}
// First twelve RGBA16F rows after narrowing the original uploaded
// Float32Array and widening to f32. Alpha is the one-based LUT slot.
fn original()->List<u32> {
    return [
        0xbd2bc000,0xbc704000,0x3c4e8000,0,
        0xbc4c6000,0x3d3aa000,0x3dd44000,0,
        0xbd2bc000,0xbc704000,0x3c4e8000,0x3f800000,
        0x3dbf4000,0x3d8ee000,0x3d3cc000,0x40000000,
        0xbd3ee000,0xbcc62000,0xbae86000,0,
        0xbd2bc000,0xbc704000,0x3c4e8000,0x40400000,
        0xbd2bc000,0xbc704000,0x3c4e8000,0x3f800000,
        0xbd032000,0x3bb90000,0x3d316000,0x40800000,
        0xbd032000,0x3bb90000,0x3d316000,0,
        0xbd032000,0x3bb90000,0x3d316000,0,
        0x3bdfc000,0x3dae2000,0x3e272000,0,
        0xbd2bc000,0xbc704000,0x3c4e8000,0];
}
fn test_targeted_surface_upload_matches_all_twelve_original_delta_and_lit_rows()->Bool {
    return source("").fold(fn(s)=>s.stages.surfaces.rows.take(48)==original(),fn(e)=>false);
}
fn taps(s:look.Source,slot:u32)->List<u32> {
    let indices:List<u32>=[12,122,1511];
    return indices.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn layers(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==4 && taps(s,1)==[0xff00006c,0xff1d00c5,0xff560c60] &&
        taps(s,2)==[0xff191945,0xff413284,0xff4e3052] && taps(s,3)==[0xff0000bf,0xff4000ff,0xff9f20af] &&
        taps(s,4)==[0xff0000ff,0xff5500ff,0xffd52bea];
}
fn test_glass_explicit_media_and_object_fallback_make_four_original_lighting_tables()->Bool {
    return source("lit").fold(fn(s)=>layers(s),fn(e)=>false);
}
fn resolved()->Result<pick.Plan,String> {
    let w=scene();
    let s=mat.batch(w,book(),rules(),c.defaults())?;
    return Ok(pick.plan(w,setup(),s.groups));
}
fn group(p:pick.Plan,i:u32)->mat.Group {
    let blank=mat.Group{paint:[],shade:[],masked:false};
    return p.groups.at_or(p.slots.at_or(i,999),blank);
}
fn paint(p:pick.Plan,i:u32)->List<u32> {return group(p,i).paint.map(fn(q)=>q.stack.id);}
fn lights(p:pick.Plan,i:u32)->List<u32> {return group(p,i).shade.map(fn(q)=>q.stack.id);}
fn test_surface_selection_preserves_the_order_of_tied_global_and_local_rules()->Bool {
    return resolved().fold(fn(p)=>paint(p,0)==[7,8,0] && paint(p,1)==[7,8,6] &&
        paint(p,4)==[4,7,8,0] && paint(p,10)==[7,0],fn(e)=>false);
}
fn test_a_target_surface_name_overrides_the_slot_name_without_changing_the_local_scope()->Bool {
    return resolved().fold(fn(p)=>paint(p,3)==[1,7,0] && lights(p,3)==[3] &&
        lights(p,2)==[9,2] && lights(p,5)==[5] && lights(p,7)==[10],fn(e)=>false);
}
fn test_shared_target_slots_are_reused_but_live_glass_does_not_alias_the_solid()->Bool {
    return resolved().fold(fn(p)=>p.slots==[0,1,2,3,4,5,2,6,7,8,9,0] && length(p.groups)==10,fn(e)=>false);
}
fn test_an_unmatched_masked_rule_does_not_disable_reuse_of_unmasked_paint()->Bool {
    let m=mat.Mask{axis:r.identity().y,offset:0f64,lo:0f64,hi:1f64,mode:2,invert:false,source:None,world:true};
    let first=mat.Rule{..mat.rule("material",0),mask:Some(m)};
    let second=mat.rule("material",7);
    let pair=mat.group([first,second],c.defaults());
    let w=scene();
    let tags=setup();
    return pick.group([pair],tags,pick.row(w,tags,0)).masked &&
        !pick.group([pair],tags,pick.row(w,tags,1)).masked;
}
fn test_a_surface_medium_clause_does_not_enable_that_selector_for_solid_shadow_rules()->Bool {
    let q=art.Rule{fields:[art.text("medium","Glass")]};
    return art.targetRule(q,true) && !art.validRule(q);
}
fn invalid(q:Option<art.Rule>)->Bool {
    let sel=pick.Selection{..setup(),selectors:[q]};
    return pick.upload(scene(),book(),rules(),c.defaults(),sel).fold(fn(u)=>false,fn(e)=>true);
}
fn test_invalid_or_duplicate_selector_terms_fail_before_they_can_claim_a_slot()->Bool {
    let a=art.text("tag","frost");
    return invalid(clause([])) && invalid(clause([a,a])) && invalid(clause([art.text("kind","ice")])) &&
        invalid(clause([art.id("medium",7f64)])) && invalid(clause([art.id("object",1.5f64)]));
}
fn test_the_unfiltered_path_preserves_the_existing_surface_plan()->Bool {
    let w=scene();
    let b=book();
    let q=rules();
    let u=c.defaults();
    let originalUpload=mat.upload(w,b,q,u);
    let selected=pick.upload(w,b,q,u,pick.selection(metadata()));
    return originalUpload==selected && selected.fold(fn(v)=>length(v.surfaces)==12,fn(e)=>false);
}
