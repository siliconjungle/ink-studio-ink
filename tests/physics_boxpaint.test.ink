module StudioPhysicsBoxPaintTests;
import "../src/physics_boxpaint.ink" as paint;
import "../src/physics_groups.ink" as body;
import "../src/physics_stamps.ink" as s;
import "../src/rig.ink" as r;

fn rain(id:String,wet:f64)->paint.Edit {
    return paint.Edit{body:id,side:"+y",stamp:s.scalar("wetness",wet,s.rectangle(s.full()))};
}
fn half(id:String,x:f64)->body.Body {
    return body.box(id,r.point(x,2f64,0f64),r.point(0.5f64,0.5f64,0.5f64));
}
fn split(a:body.Body,b:body.Body)->Result<List<paint.Face>,String> {
    let plank=body.box("plank",r.point(0f64,2f64,0f64),r.point(1f64,0.5f64,0.5f64));
    let style=paint.Style{material:"pine",ramp:[2,9]};
    let atlas=paint.init(plank,s.defaults(),style,[rain("plank",1f64)])?;
    let left=paint.fragment(atlas,"plank",a,0,0,2)?;
    let both=paint.fragment(left,"plank",b,0,1,2)?;
    return paint.apply(paint.prune(both,[a,b]),a,s.defaults(),rain("a",0f64));
}
fn center(face:String)->paint.Location {return paint.Location{face:face,uv:s.uv(0.5f64,0.5f64)};}
fn roof(atlas:List<paint.Face>,id:String,x:f64,wet:f64)->Bool {
    let hit=paint.sample(atlas,id,center("+y"));
    return hit.fold(fn(v)=>!v.fresh && v.sample.chart=="plank/+y" && v.sample.uv==s.uv(x,0.5f64) &&
        s.get(v.sample,"wetness").scalar==wet,fn(e)=>false);
}
fn test_fragment_stamp_uses_parent_rest_uv_without_wetting_sibling()->Bool {
    let a=half("a",-0.5f64);
    let b=half("b",0.5f64);
    let atlas=split(a,b).fold(fn(v)=>v,fn(e)=>[]);
    let bad=paint.Edit{..rain("a",0f64),side:"left"};
    return length(atlas)==12 && paint.valid(atlas,[a,b],s.defaults()) && !paint.valid(atlas,[a],s.defaults()) &&
        roof(atlas,"a",0.25f64,0f64) && roof(atlas,"b",0.75f64,1f64) &&
        paint.checkStamp(rain("a",1f64),s.defaults()) && !paint.checkStamp(bad,s.defaults());
}
fn test_fresh_end_grain_material_and_normal_at_tied_edge()->Bool {
    let a=half("a",-0.5f64);
    let atlas=split(a,half("b",0.5f64)).fold(fn(v)=>v,fn(e)=>[]);
    let base=paint.Material{id:"bark",finish:s.Finish{surfaceId:"",indices:[1],albedo:r.zero(),roughness:0.8f64}};
    let cut=paint.materialSampler(atlas,"a",center("+x"),base,[r.zero(),r.zero(),r.zero()]);
    let edge=paint.frameNormal(a,r.point(0f64,2.5f64,0f64),r.point(0f64,1f64,0f64));
    return edge.face=="+y" && edge.uv==s.uv(1f64,0.5f64) && !paint.find(atlas,"a","-x").fresh &&
        cut.fold(fn(v)=>v.id=="pine" && v.finish.indices==[2,1] && v.finish.surfaceId=="a/+x",fn(e)=>false);
}

fn test_captured_fresh_cut_yields_to_authored_chart_only_in_bounds()->Bool {
    let a=half("a",-0.5f64);
    let atlas=split(a,half("b",0.5f64)).fold(fn(v)=>v,fn(e)=>[]);
    let restore=paint.captured(a,paint.prune(atlas,[a]),[]);
    let capture=restore.fold(fn(v)=>v,fn(e)=>paint.Capture{body:a,atlas:[]});
    let p=s.plane("repair",r.point(0f64,2f64,0f64),r.point(0f64,0.5f64,0f64),r.point(0f64,0f64,0.5f64));
    let edits=s.projection([p],s.defaults(),false).fold(fn(v)=>v,fn(e)=>[]);
    let base=paint.Material{id:"bark",finish:s.Finish{surfaceId:"",indices:[1],albedo:r.zero(),roughness:0.8f64}};
    let n=r.point(1f64,0f64,0f64);
    let over=paint.bindCaptured(capture,edits,r.point(0f64,2.2f64,0.2f64),n,base,[r.zero(),r.zero()]);
    let below=paint.bindCaptured(capture,edits,r.point(0f64,1.8f64,0.2f64),n,base,[r.zero(),r.zero()]);
    return over.fold(fn(v)=>v.id=="bark" && v.finish.surfaceId=="repair",fn(e)=>false) &&
        below.fold(fn(v)=>v.id=="pine" && v.finish.surfaceId=="a/+x",fn(e)=>false) &&
        paint.captured(a,atlas,[]).fold(fn(v)=>false,fn(e)=>true);
}

fn test_capture_preserves_split_chart_but_applies_authored_material_in_asset_space()->Bool {
    let a=half("a",-0.5f64);
    let atlas=split(a,half("b",0.5f64)).fold(fn(v)=>paint.prune(v,[a]),fn(e)=>[]);
    let cap=paint.captured(a,atlas,[]).fold(fn(v)=>v,fn(e)=>paint.Capture{body:a,atlas:[]});
    let p=s.plane("repair",r.point(0f64,2f64,0f64),r.point(0f64,0.5f64,0f64),r.point(0f64,0f64,0.5f64));
    let defs=s.materialChannels([]).fold(fn(q)=>q,fn(e)=>[]);
    let mark=s.pigment("sky",3447278,s.rectangle(s.full()));
    let edits=s.projection([s.Plane{..p,stamps:[mark]}],defs,false).fold(fn(v)=>v,fn(e)=>[]);
    let base=paint.Material{id:"bark",finish:s.Finish{surfaceId:"",indices:[1],albedo:r.zero(),roughness:0.8f64}};
    let n=s.model(r.point(1f64,0f64,0f64));
    let patch=paint.capturedAppearance(cap,edits,r.point(0f64,2.2f64,0.2f64),n,base,[r.zero(),r.zero()]);
    let bare=paint.capturedAppearance(cap,edits,r.point(0f64,1.8f64,0.2f64),n,base,[r.zero(),r.zero()]);
    return patch.fold(fn(v)=>!v.captured && v.id=="bark" && v.appearance.swatch=="sky",fn(e)=>false) &&
        bare.fold(fn(v)=>v.captured && v.fresh && v.id=="pine" && v.appearance.finish.indices==[2,9],fn(e)=>false);
}
fn test_capture_rejects_reserved_saved_chart_names()->Bool {
    let a=half("a",-0.5f64);
    let atlas=paint.init(a,s.defaults(),paint.plain(),[]).fold(fn(v)=>v,fn(e)=>[]);
    let bad=atlas.map(fn(f)=>paint.Face{..f,chart:s.Chart{..f.chart,id:"__proto__"}});
    return length(atlas)==6 && !paint.valid(bad,[a],s.defaults()) && paint.captured(a,bad,[]).fold(fn(v)=>false,fn(e)=>true);
}
