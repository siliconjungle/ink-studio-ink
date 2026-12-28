module StudioPhysicsFinishTests;
import "../src/physics_stamps.ink" as s;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// pa9-surface-state at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Paint an authored repair across a +X face. A partial erase affects
// material coverage continuously but toggles a palette slot at half.
fn brush()->s.Brush {return s.rectangle(s.full());}
fn amount(q:s.Stamp,t:f64)->s.Stamp {return s.Stamp{..q,strength:t};}
fn layers()->List<s.Stamp> {
    let b=brush();
    return [amount(s.paint("normal",r.point(0.6f64,0f64,0.8f64),b),0.5f64),
        amount(s.scalar("roughness",0.2f64,b),0.5f64),amount(s.wipe("roughness",b),0.25f64),
        amount(s.scalar("opacity",0.2f64,b),0.5f64),amount(s.paint("emission",r.point(4f64,1f64,0f64),b),0.25f64),
        s.scalar("hatch",0.25f64,b),s.scalar("mask:rim",0.8f64,b),
        amount(s.pigment("sky",3447278,b),0.5f64),amount(s.wipe("pigment",b),0.49f64)];
}
fn projected()->s.Appearance {
    let p=s.plane("repair",r.zero(),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64));
    let defs=s.materialChannels(["rim"]).fold(fn(a)=>a,fn(e)=>[]);
    let q=s.projection([s.Plane{..p,stamps:layers()}],defs,false).fold(fn(a)=>a,fn(e)=>[]);
    let m=s.Model{..s.model(r.point(1f64,0f64,0f64)),emission:r.point(0.4f64,0f64,0f64)};
    let base=s.Finish{surfaceId:"",indices:[1],albedo:r.zero(),roughness:0.8f64};
    return s.bind(base,m,[r.zero(),s.rgb(16777215)],q,r.point(0f64,0.2f64,0.2f64));
}
fn test_repair_preserves_discrete_swatch_and_linear_color()->Bool {
    let a=projected();
    let expected=r.point(0.03433980680868217f64,0.31854677812509186f64,0.8549926081242338f64);
    return a.swatch=="sky" && a.finish.surfaceId=="repair" && g.dist(a.linear,expected)<1e-9f64 &&
        a.inkControls==[0f64,0.75f64,0f64,0f64] && s.maskValue(a,"rim",0f64)==0.8f64;
}
fn test_repair_projects_normals_and_retains_partially_erased_roughness()->Bool {
    let a=projected();
    let n=r.point(0.9486832980505138f64,0.3162277660168379f64,0f64);
    return g.dist(a.model.normal,n)<1e-9f64 && s.get(a.sample,"roughness").coverage==0.375f64 &&
        g.abs(a.finish.roughness-0.575f64)<1e-10f64 && g.abs(a.model.opacity-0.6f64)<1e-10f64 &&
        g.dist(a.model.emission,r.point(1.3f64,0.25f64,0f64))<1e-9f64;
}
fn accepts(v:s.Stamp)->Bool {
    let defs=s.materialChannels([]).fold(fn(a)=>a,fn(e)=>[]);
    return s.prepare(s.chart("front",s.uv(1f64,1f64),defs,[v])).fold(fn(a)=>true,fn(e)=>false);
}
fn test_material_schema_rejects_invalid_vectors_masks_and_additive_opacity()->Bool {
    let b=brush();
    let bad=s.Stamp{..s.scalar("opacity",0.2f64,b),mode:"add"};
    return !accepts(bad) && !accepts(s.pigment("Sky",1,b)) && !accepts(s.paint("normal",r.zero(),b)) &&
        !accepts(s.paint("emission",r.point(65f64,0f64,0f64),b)) &&
        s.materialChannels(["rim","rim"]).fold(fn(a)=>false,fn(e)=>true);
}

fn checkRest()->Result<Bool,String> {
    let p=s.plane("repair",r.zero(),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64));
    let rest=s.restProjection([s.Plane{..p,stamps:layers()}],["rim"],true)?;
    let at=r.point(0.5f64,0.2f64,0.3f64);
    let n=r.point(-1f64,0f64,0f64);
    let hit=s.inspectChart(rest,"repair",at,n,false);
    let read=s.inspectChart(rest,"repair",at,n,true);
    return Ok(rest.hasOpacity && rest.hasNormal && rest.hasInkControls && rest.maskNames==["rim"] &&
        hit.uv==s.uv(0.2f64,0.3f64) && hit.distance==0.5f64 && hit.facing== -1f64 && read.chart=="");
}
fn test_coordinate_only_inspection_retains_flags_and_bypasses_surface_eligibility()->Bool {
    return checkRest().fold(fn(v)=>v,fn(e)=>false);
}
