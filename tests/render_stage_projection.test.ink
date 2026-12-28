module Studio.RenderStageProjectionTests;
import "std:json" as json;
import "render_cel_fixture.ink" as f;
import "../src/render_field_query.ink" as query;
import "../src/render_stage_projection.ink" as project;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_color_stages.ink" as c;
import "../src/pixel_look.ink" as pixel;
import "../src/splats_effects.ink" as fx;
import "../src/rig.ink" as r;

// ee23e527 SplatEffects.prepareMask: projection=(point,sample)=>
// sample.normal ? [point[2]*2, point[0]/2] : null. The recording
// colorStages.upload run below supplied normals in world.pix, not
// surfaceData. The last two points have none and still query rain.
fn film()->Result<mat.Mask,String> {
    let s=f.wrapped()?;
    return mat.projected(s,false,0f64,1f64,2,true);
}
fn rain()->Result<mat.Mask,String> {
    let q=query.Query{..query.field("world/rain"),path:["level"]};
    let s=masks.queried(q)?;
    return mat.projected(s,true,0f64,1f64,2,false);
}
fn read(target:query.Target)->project.Response {
    return match target {
        query.Target.Point(p)=>project.Response.Reading(query.ok(json.object([json.Member{key:"level",value:query.scalar(p.x)}]))),
        query.Target.Unset=>project.Response.Missing,query.Target.Selector(v)=>project.Response.Missing,
    };
}
fn custom(s:project.Site)->project.Response {
    if s.id!=0 || length(s.sample.normal)==0 {return project.Response.Missing;}
    return project.Response.Mapped(fx.UV{u:s.point.z*2f64,v:s.point.x*0.5f64});
}
fn dispatch(request:project.Request)->project.Response {
    return match request {
        project.Request.Project(site)=>custom(site),project.Request.Probe(q)=>read(q.target),
    };
}
fn point(p:r.Point,time:f64,visible:Bool)->c.Source {
    let at=c.Point{x:p.x,y:p.y,z:p.z};
    let normal:List<c.Point>=if visible {[c.Point{x:0f64,y:0f64,z:1f64}]} else {[]};
    let sample=c.Sample{position:at,worldPosition:c.Point{x:0f64,y:0f64,z:0f64},normal:normal,time:time};
    return c.Source{packed:0,color:c.black(),albedo:[],cacheKey:0,sample:[sample]};
}
fn mapped(m:mat.Mask,s:c.Source)->f64 {return project.coverage(0,m,s,fn(q)=>dispatch(q));}
fn values(m:mat.Mask,time:f64)->List<u32> {
    return f.points().map(fn(p)=>c.byte(mapped(m,point(p,time,true))));
}
fn masksAt(m:mat.Mask)->Bool {
    return values(m,0f64)==[255,127,0,191,255] && values(m,0.2f64)==[223,255,159,15,223] &&
        values(m,0.4f64)==[255,55,87,5,255] && mapped(m,point(r.zero(),0f64,false))==0f64;
}
fn test_cel_projection_reads_the_rest_point_normal_and_clock_before_invert()->Bool {
    return film().fold(fn(m)=>masksAt(m),fn(e)=>false);
}
fn projectX(m:mat.Mask,u:f64)->f64 {
    let s=point(r.zero(),0f64,true);
    return project.coverage(0,m,s,fn(req)=>project.Response.Mapped(fx.UV{u:u,v:0f64}));
}
fn cropped()->Result<mat.Mask,String> {
    let s=masks.texture(masks.rgba(1,1,[255,255,255,102]))?;
    return mat.projected(s,true,0f64,1f64,2,true);
}
fn crop(m:mat.Mask)->Bool {
    return projectX(m,0f64)==0.6f64 && projectX(m,1f64)==1f64 &&
        projectX(m,f64_from_bits(9221120237041090560))==0f64;
}
fn test_invalid_coordinates_are_absent_but_a_texture_crop_is_invertible()->Bool {
    return cropped().fold(fn(m)=>crop(m),fn(e)=>false);
}
fn world()->mat.World {
    let same=r.point(0.125f64,0.5f64,0.25f64);
    let points=f.points().take(4).concat([same,same,same]);
    var rest:Buffer<f32>=buffer_fill(112,0.0);
    var pixels:Buffer<f32>=buffer_fill(56,0.0);
    var i:u32=0;
    for p in points {
        rest=rest.set(16*i,f32_from_f64(p.x)).set(16*i+1,0.5).set(16*i+2,f32_from_f64(p.z)).set(16*i+7,7360560.0);
        if i<5 {pixels=pixels.set(8*i,1.0).set(8*i+5,1.0);}
        i=i+1;
    }
    return mat.World{..mat.world(7,rest.freeze()),pixels:pixels.freeze()};
}
fn book()->look.Book {
    return look.book([[pixel.step("exposure",0.5f64)],[pixel.step("saturation",1.5f64)]]);
}
fn rules()->Result<mat.Rules,String> {
    let a=film()?;
    let b=rain()?;
    let paint=mat.Rule{..mat.rule("material",0),mask:Some(a),stack:c.Active{id:0,weight:0.6f64,stackAmount:1f64}};
    let lit=mat.Rule{..mat.rule("lit",1),mask:Some(b),stack:c.Active{id:1,weight:0.3f64,stackAmount:1f64}};
    return Ok(mat.Rules{global:[paint,lit],surfaces:[]});
}
fn prepared(skip:Bool)->Result<project.Plan,String> {
    let settings=rules()?;
    let plan=mat.prepare(world(),book(),settings,c.Upload{..c.defaults(),skipMasks:skip})?;
    return Ok(project.prepare(plan,[0]));
}
fn upload(p:project.Plan)->c.Upload {return project.emit(p,fn(q)=>dispatch(q));}
fn scene()->Result<look.Source,String> {
    let p=prepared(false)?;
    return look.prepare(book(),upload(p),7,1);
}
fn reference()->List<u32> {
    return [0x3d3fa000,0x3d9fa000,0x3ddf8000,0x3f800000,0x3cbee000,0x3d1f0000,0x3d5ea000,0x40000000,
        0,0,0,0x3f800000,0x3d0f8000,0x3d6f4000,0x3da78000,0x40000000,
        0x3d3fa000,0x3d9fa000,0x3ddf8000,0x40400000,0,0,0,0x40400000,0,0,0,0x40400000];
}
fn test_identical_positions_with_distinct_normals_keep_their_own_material_results()->Bool {
    return scene().fold(fn(s)=>s.stages.surfaces.rows.take(28)==reference(),fn(e)=>false);
}
fn taps(s:look.Source,slot:u32)->List<u32> {
    let ids:List<u32>=[12,122,1511];
    return ids.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn litLayers(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==3 && taps(s,1)==[0xff000083,0xff2900f0,0xff6c1477] &&
        taps(s,2)==[0xff000089,0xff2700fb,0xff6f117b] && taps(s,3)==[0xff000081,0xff2a00ed,0xff6b1476];
}
fn test_projection_and_query_share_the_pass_but_supply_independent_light_and_paint()->Bool {
    return scene().fold(fn(s)=>litLayers(s),fn(e)=>false);
}
fn test_disabled_masks_produce_no_projection_or_query_work()->Bool {
    return prepared(true).fold(fn(p)=>foldl(p.groups,true,fn(rows)=>fn(ok)=>ok && length(rows)==0),fn(e)=>false);
}
