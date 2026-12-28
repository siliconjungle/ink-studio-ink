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
fn test_capture_validates_world_names_separately_from_channel_names()->Bool {
    let a=half("a",-0.5f64);
    let atlas=paint.init(a,s.defaults(),paint.plain(),[]).fold(fn(v)=>v,fn(e)=>[]);
    let bad=atlas.map(fn(f)=>paint.Face{..f,chart:s.Chart{..f.chart,id:" 　"}});
    let named=atlas.map(fn(f)=>paint.Face{..f,chart:s.Chart{..f.chart,id:"__proto__"}});
    if !paint.valid(named,[a],s.defaults()) || s.validName("__proto__") {return false;}
    return length(atlas)==6 && !paint.valid(bad,[a],s.defaults()) && paint.captured(a,bad,[]).fold(fn(v)=>false,fn(e)=>true);
}

fn nestedArchive()->Result<paint.Archive,String> {
    let a=half("a",-0.5f64);
    let b=half("b",0.5f64);
    let c=half("c",-0.75f64);
    let atlas=split(a,b)?;
    let saved=paint.retain(atlas,[a,b],s.defaults())?;
    if length(saved.charts)!=9 {return Err("Expected six rest charts, two fresh and one private");}
    let opened=paint.open(saved,[a,b],s.defaults())?;
    let more=paint.fragment(opened,"a",c,0,0,2)?;
    let changed=paint.apply(more,a,s.defaults(),rain("a",0.5f64))?;
    return paint.retain(changed,[a,b,c],s.defaults());
}
fn reopen(saved:paint.Archive)->Result<List<paint.Face>,String> {
    return paint.open(saved,[half("a",-0.5f64),half("b",0.5f64),half("c",-0.75f64)],s.defaults());
}
fn restored()->Result<Bool,String> {
    let saved=nestedArchive()?;
    let atlas=reopen(saved)?;
    let first=paint.find(atlas,"a","+y");
    let splitAgain=paint.find(atlas,"c","+y");
    return Ok(length(saved.charts)==11 && first.stateChart=="a/+y~1" && splitAgain.stateChart=="a/+y" &&
        first.chart.id=="plank/+y" && splitAgain.chart.id==first.chart.id &&
        roof(atlas,"a",0.25f64,0.5f64) && roof(atlas,"c",0.125f64,0f64) && roof(atlas,"b",0.75f64,1f64));
}
fn test_nested_edit_forks_shared_storage_preserving_rest_ids_and_windows()->Bool {
    return restored().fold(fn(v)=>v,fn(e)=>false);
}
fn rejects(saved:paint.Archive)->Bool {return reopen(saved).fold(fn(v)=>false,fn(e)=>true);}
fn corrupt()->Result<Bool,String> {
    let saved=nestedArchive()?;
    let rows=saved.charts;
    let lost=rows.filter(fn(q)=>q.id!="a/+y");
    let bad=rows.map(fn(q)=>if q.id=="a/+y" {paint.Stored{..q,size:s.uv(1f64,0f64)}} else {q});
    let faces=saved.faces.map(fn(q)=>if q.body=="a" {paint.Mapping{..q,side:"+y"}} else {q});
    return Ok(rejects(paint.Archive{..saved,charts:lost}) && rejects(paint.Archive{..saved,charts:bad}) &&
        rejects(paint.Archive{..saved,charts:rows.concat(rows.take(1))}) && rejects(paint.Archive{..saved,faces:faces}));
}
fn test_open_rejects_dangling_state_chart_zero_size_duplicate_and_missing_face()->Bool {
    return corrupt().fold(fn(v)=>v,fn(e)=>false);
}

fn captureAgain()->Result<Bool,String> {
    let saved=nestedArchive()?;
    let atlas=reopen(saved)?;
    let child=half("c",-0.75f64);
    let retained=paint.retain(paint.prune(atlas,[child]),[child],s.defaults())?;
    let asset=half("rail",2f64);
    let capture=paint.openCaptured(asset,retained,[])?;
    let at=paint.frameNormal(capture.body,r.point(2f64,2.5f64,0f64),r.point(0f64,1f64,0f64));
    let roof=paint.sample(capture.atlas,"rail",at)?;
    return Ok(roof.sample.chart=="plank/+y" && roof.sample.uv==s.uv(0.125f64,0.5f64) &&
        s.get(roof.sample,"wetness").scalar==0f64 && paint.stateId(paint.find(capture.atlas,"rail","+y"))=="a/+y");
}
fn test_reopen_capture_in_asset_space_preserves_private_chart_and_parent_address()->Bool {
    return captureAgain().fold(fn(v)=>v,fn(e)=>false);
}

fn boundCut()->Result<paint.Binding,String> {
    let a=half("a",-0.5f64);
    let atlas=split(a,half("b",0.5f64))?;
    let saved=paint.retain(paint.prune(atlas,[a]),[a],s.defaults())?;
    let cap=paint.openCaptured(a,saved,[])?;
    let p=s.plane("repair",r.point(0f64,2f64,0f64),r.point(0f64,0.5f64,0f64),r.point(0f64,0f64,0.5f64));
    let brush=s.rectangle(s.full());
    let layers=[s.scalar("opacity",0.25f64,brush),s.scalar("mask:rim",0.75f64,brush),
        s.scalar("hatch",0.5f64,brush),s.paint("normal",r.point(0.6f64,0f64,0.8f64),brush)];
    let rest=s.restProjection([s.Plane{..p,stamps:layers}],["rim"],false)?;
    return Ok(paint.binding(cap,rest,[r.zero(),r.zero()]));
}
fn retainedBinding()->Result<Bool,String> {
    let link=boundCut()?;
    let n=r.point(1f64,0f64,0f64);
    let patch=paint.locateCaptured(link,r.point(0f64,2.2f64,0.2f64),n)?;
    let bare=paint.locateCaptured(link,r.point(0f64,1.8f64,0.2f64),n)?;
    let base=paint.Material{id:"bark",finish:s.Finish{surfaceId:"",indices:[1],albedo:r.zero(),roughness:0.8f64}};
    let repaired=paint.applyCaptured(link,patch,s.model(n),base);
    let grain=paint.applyCaptured(link,bare,s.model(n),base);
    return Ok(link.rest.hasOpacity && link.rest.hasNormal && link.rest.hasInkControls && link.rest.maskNames==["rim"] &&
        !patch.captured && repaired.id=="bark" && repaired.appearance.model.opacity==0.25f64 &&
        s.maskValue(repaired.appearance,"rim",0f64)==0.75f64 && repaired.appearance.model.normal.y>0.59f64 &&
        bare.captured && bare.fresh && bare.face=="+x" && grain.id=="pine" && grain.appearance.finish.indices==[2,9]);
}
fn test_bound_capture_restores_masks_edited_normals_and_fresh_material_after_locate()->Bool {
    return retainedBinding().fold(fn(ok)=>ok,fn(e)=>false);
}
