module Studio.ShadeCarrierTests;

import "../src/rig.ink" as r;
import "../src/shade_pbr.ink" as pbr;
import "../src/shade_lighting.ink" as light;
import "../src/shade_frames.ink" as carriers;
import "../src/splats_frames.ink" as frames;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_select.ink" as targets;
import "shade_shadow_fixture.ink" as fixture;
import "shade_pbr_fixture.ink" as f;

// Sample positions at the PBR material pass, from the 144 by 80 original
// headless fixture. These precede fog and final framebuffer composition.
record Site {id:u32,q:light.Sample,}
record Sites {mesh:Site,texel:Site,decal:Site,gaussian:Site,strand:Site,projected:Site,background:Site,}
record Colors {mesh:u32,texel:u32,decal:u32,gaussian:u32,strand:u32,projected:u32,background:u32,}

fn world(moved:Bool)->carriers.World {
    let initial=fixture.world([]);
    let data=initial.splats.data;
    let current=if moved {buffer(data).set(1,0.8).set(17,0.8).freeze()} else {data};
    let rows=frames.World{..initial.splats,data:current,rest:data};
    let meta=art.Metadata{..art.unnamed(),materials:[art.Label.Text(""),art.Label.Text("alloy")],materialIds:[1,1]};
    return carriers.World{..initial,splats:rows,targets:targets.selection(meta)};
}
fn copper(position:r.Point)->light.Sample {
    let axis=r.identity().z;
    return light.sample(r.point(201f64/255f64,128f64/255f64,68f64/255f64),position,axis,axis);
}
fn face(plan:pbr.Plan,name:String,material:String,q:light.Sample)->Site {
    let chart=f.chart(name,material,"","");
    return Site{id:pbr.surface(plan,Some(chart)),q:q};
}
fn splat(w:carriers.World,ids:List<u32>,i:u32,q:light.Sample)->Site {
    let row=frames.sample(w.splats,0f64,i);
    let rest=carriers.restPoint(carriers.restTransform(w,i,row),q.position);
    let n=if i==0 {carriers.splatNormal(w,i,row)} else {q.normal};
    return Site{id:ids.at_or(i,0),q:light.Sample{..q,normal:n,restPosition:Some(rest)}};
}
fn strand(moved:Bool,y:f64)->light.Sample {
    let n=if moved {r.point(0f64,-0.07635203278123477f64,0.9970809230399371f64)}
        else {r.point(0f64,-0.07588767090988392f64,0.9971163730497424f64)};
    let z=if moved {0.30909508936881025f64} else {0.3091060788719595f64};
    return light.Sample{..copper(r.point(2.2348919316245346f64,y,z)),normal:n,tangent:Some(r.identity().x)};
}
fn sites(plan:pbr.Plan,moved:Bool,edited:Bool)->Sites {
    let w=world(moved);
    let ids=carriers.splatBindings(w,plan);
    let y=if moved {0.7763308815116805f64} else {-0.023525178227626682f64};
    let plain=copper(r.point(-2.140791218714028f64,y,0f64));
    let local=if moved {r.point(plain.position.x,-0.023669100606926036f64,0f64)} else {plain.position};
    let mesh=face(plan,"plate","alloy",light.Sample{..plain,restPosition:Some(local)});
    let rough=light.Sample{..copper(r.point(-1.011582663787947f64,-0.02352517822762669f64,0f64)),roughness:Some(117f64/255f64),
        metalness:Some(if edited {0f64} else {1f64}),shadowNormal:r.identity().z};
    let decal=light.Sample{..copper(r.point(0.023525178227626824f64,-0.023525178227626658f64,0f64)),tangent:Some(r.identity().x)};
    let projected=light.Sample{..decal,position:r.point(0.02352517822762687f64,0.25877696050389354f64,0f64)};
    let sky=light.Sample{..plain,color:r.point(17f64/255f64,25f64/255f64,35f64/255f64)};
    return Sites{mesh:mesh,texel:face(plan,"texels","texel",rough),decal:face(plan,"sign","alloy",decal),
        gaussian:splat(w,ids,0,copper(r.point(1.0586330202432006f64,y,0f64))),strand:splat(w,ids,1,strand(moved,y)),
        projected:face(plan,"sign","alloy",projected),background:Site{id:pbr.surface(plan,None),q:sky}};
}
fn read(plan:pbr.Plan,s:Site)->u32 {
    let lit=light.shade(plan,s.id,s.q,fn(i,p,n)=>1f64);
    return f.hex(lit.color);
}
fn render(plan:pbr.Plan,s:Sites)->Colors {
    return Colors{mesh:read(plan,s.mesh),texel:read(plan,s.texel),decal:read(plan,s.decal),
        gaussian:read(plan,s.gaussian),strand:read(plan,s.strand),projected:read(plan,s.projected),
        background:read(plan,s.background)};
}
fn test_five_carriers_relight_but_only_the_named_texel_responds_to_a_metalness_edit()->Bool {
    let recipe=f.alloy();
    let plan=f.plan(pbr.prepare(recipe,None,pbr.options()));
    let side=f.json("[{\"direction\":[1,0.5,0.15],\"color\":\"#a8ceff\",\"intensity\":2.3}]");
    let grazing=f.plan(pbr.prepare(recipe,Some(side),pbr.options()));
    let initial=sites(plan,false,false);
    let lit=render(plan,initial);
    let bare=light.shade(pbr.Plan{..plan,projections:[]},initial.projected.id,initial.projected.q,fn(i,p,n)=>1f64);
    let sidelit=render(grazing,initial);
    let edited=render(plan,sites(plan,false,true));
    return edited.texel!=lit.texel && edited.mesh==lit.mesh && f.hex(bare.color)==lit.decal &&
        lit==Colors{mesh:0xfff386,texel:0xfff487,decal:0xfff386,gaussian:0xfff386,strand:0xffdc79,projected:0x3a9e9f,background:0x111923} &&
        sidelit==Colors{mesh:0x3b2211,texel:0x3b2211,decal:0x3b2211,gaussian:0x3b2211,strand:0x37200f,projected:0x13444f,background:0x111923} &&
        edited==Colors{..lit,texel:0xcf9d7f};
}
fn bands()->String {
    return "{\"roughness\":0.48,\"metalness\":1,\"lightingRamp\":{\"stops\":[[0,\"#253742\"],[0.55,\"#b97652\"],[0.85,\"#f5cc8b\"]],\"interpolation\":\"step\"},\"shadowBand\":{\"strokes\":[{\"points\":[[-3,0,0.15],[3,0,0.15]],\"radius\":0.27,\"bias\":0.72,\"softness\":0.1}]}}";
}
fn bandPlan(enabled:Bool)->pbr.Plan {
    let names=string_concat("{\"materials\":{\"alloy\":",string_concat(bands(),string_concat(",\"texel\":",bands())));
    let settings="},\"bindings\":[{\"select\":{\"material\":\"alloy\"},\"material\":\"alloy\"},{\"select\":{\"material\":\"texel\"},\"material\":\"texel\"}],\"lights\":[{\"direction\":[0,0,1],\"intensity\":2.3}],\"environment\":{\"intensity\":0.28}}";
    let prefs=pbr.Options{..pbr.options(),paintShadowBands:enabled};
    return f.plan(pbr.prepare(f.json(string_concat(names,settings)),None,prefs));
}
fn sameFive(c:Colors,k:u32)->Bool {
    return c.mesh==k && c.texel==k && c.decal==k && c.gaussian==k && c.strand==k;
}
fn test_painted_band_moves_with_the_plate_disc_and_strand_and_leaves_the_background_alone()->Bool {
    let on=bandPlan(true);
    let off=bandPlan(false);
    let original=sites(on,false,false);
    let raised=sites(on,true,false);
    let band=render(on,original);
    let elevated=light.shade(on,raised.strand.id,light.Sample{..raised.strand.q,restPosition:None},fn(i,p,n)=>1f64);
    let bandOff=render(off,original);
    let moved=render(on,raised);
    let movedOff=render(off,raised);
    let dark:u32=0x253742;
    let bright:u32=0xf5cc8b;
    return band.background==bandOff.background && band.background==0x111923 &&
        sameFive(band,dark) && sameFive(bandOff,bright) &&
        moved.mesh==band.mesh && moved.gaussian==band.gaussian && moved.strand==band.strand && f.hex(elevated.color)==bright &&
        movedOff.mesh==bright && movedOff.gaussian==bright && movedOff.strand==bright && moved.projected==bright &&
        raised.strand.q.restPosition.fold(fn(p)=>f.close(p.y,-0.02366913040924845f64),fn(e)=>false);
}
