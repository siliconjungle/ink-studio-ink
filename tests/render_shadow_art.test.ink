module Studio.RenderShadowArtTests;
import "../src/render_shadow_art.ink" as art;

// Pinned ee23e527e767bd90a47edc8a817c6774dbfd7a83, src/shadow-art.js.
// Adapted the roof and deck selectors and the 20-pixel switch from
// tests/shadow-art.test.js. The vectors below are the original module's
// bind(...)(i) results for i=0..9 and the tables in metadata().
fn rule(fields:List<art.Clause>)->art.Rule {return art.Rule{fields:fields};}
fn casting()->art.Mask {
    return art.Mask{include:Some([rule([art.text("material","stone")]),rule([art.text("tag","roof")])]),
        exclude:Some([rule([art.text("surface","glass")])])};
}
fn receiving()->art.Mask {
    let owner=rule([art.text("entity","deck")]);
    let named=rule([art.id("entity",42f64),art.text("part","rim"),art.text("prefab","tower")]);
    let mark=rule([art.text("mark","brace"),art.text("markLayer","seed")]);
    return art.Mask{include:Some([owner,named,mark]),exclude:None};
}
fn settings()->art.Settings {
    let band=art.Detail{..art.detail(20f64),ramp:Some([0.8f64,1f64]),strength:0.75f64};
    return art.Settings{ramp:Some([0f64,0.5f64,1f64]),cast:Some(casting()),receive:Some(receiving()),small:Some(band)};
}
fn prepared(s:art.Settings)->Option<art.Settings> {
    return art.prepare(Some(s)).fold(fn(value)=>value,fn(e)=>None);
}
fn targets()->List<art.Target> {
    let empty=art.target();
    let rim=art.Target{..empty,part:"rim",prefabs:["tower","vault"]};
    let roof=art.Target{..empty,tags:["roof"]};
    let veto=art.Target{..empty,entity:art.Label.Text("deck"),castsShadow:false};
    let mark=art.Target{..empty,surface:"glass",mark:"brace",markLayer:"seed"};
    let part=art.Target{..rim,entity:art.Label.Id(42f64),prefabs:["tower"]};
    return [empty,rim,roof,veto,mark,part];
}
fn metadata()->art.Metadata {
    let objects=[art.Label.Text(""),art.Label.Text("deck"),art.Label.Text("stone"),art.Label.Text("42"),art.Label.Id(42f64)];
    let materials=[art.Label.Text(""),art.Label.Text("stone"),art.Label.Text("wood")];
    return art.Metadata{objects:objects,materials:materials,surfaces:["wood","glass"],targets:targets(),
        objectIds:[1,2,3,4,4,1,0,1,1,3],materialIds:[1,1,2,2,1,1,0,1,1,2],targetIds:[0,3,1,1,1,4,2,0,0,5]};
}
fn bind(value:Option<art.Settings>,cast:Bool)->Option<List<Bool>> {
    let rows:Buffer<f32>=buffer_fill(80,0.0);
    return art.bind(value,metadata(),rows.set(40,1.0).set(56,2.0).freeze(),10,cast);
}
fn test_independent_cast_and_receive_across_repeated_owners()->Bool {
    let s=prepared(settings());
    return bind(s,true)==Some([true,false,false,false,true,false,true,false,true,false]) &&
        bind(s,false)==Some([true,true,false,true,true,true,false,true,true,true]);
}
fn test_cast_veto_survives_disabled_art_but_receive_bypasses()->Bool {
    return bind(None,true)==Some([true,false,true,true,true,true,true,true,true,true]) &&
        bind(None,false)==None && art.bind(None,art.unnamed(),[],1000000,true)==None;
}
fn test_empty_include_is_not_absent_and_exclude_wins()->Bool {
    let empty=art.Mask{..art.mask(),include:Some([])};
    let s=prepared(art.Settings{..art.defaults(),cast:Some(empty)});
    let t=art.Target{..art.target(),tags:["roof"],surface:"glass"};
    return bind(s,true)==Some([false,false,false,false,false,false,false,false,false,false]) &&
        !art.allows(Some(casting()),t) && art.allows(Some(casting()),art.Target{..t,surface:"wood"}) &&
        art.allows(None,t) && art.allows(Some(art.mask()),t);
}
fn test_typed_identity_and_marks_do_not_match_partially()->Bool {
    let t=art.Target{..art.target(),part:"rim",prefabs:["tower"],entity:art.Label.Id(42f64)};
    let m=receiving();
    return art.allows(Some(m),t) && !art.allows(Some(m),art.Target{..t,entity:art.Label.Text("42")}) &&
        !art.allows(Some(m),art.Target{..t,prefabs:["fence"]}) && !art.allows(Some(m),art.Target{..art.target(),mark:"brace"});
}
fn test_scale_boundary_rounding_ties_and_coarse_ramp()->Bool {
    let s=prepared(settings());
    let values=[-0.8f64,0.249f64,0.25f64,0.499f64,0.5f64,0.749f64,0.75f64,1.4f64];
    let dim=0.8500000000000001f64;
    return !art.small(s,0.05f64) && art.small(s,0.05001f64) && !art.small(None,1f64) &&
        values.map(fn(v)=>art.transfer(s,v,false))==[0f64,0f64,0.5f64,0.5f64,0.5f64,0.5f64,1f64,1f64] &&
        values.map(fn(v)=>art.transfer(s,v,true))==[dim,dim,dim,dim,1f64,1f64,1f64,1f64];
}
fn test_small_ramp_falls_back_to_main_and_can_release_shadow()->Bool {
    let d=art.Detail{..art.detail(20f64),strength:0.25f64};
    let s=art.Settings{..art.defaults(),ramp:Some([0.2f64,0.2f64,1f64]),small:Some(d)};
    let unlit=art.Settings{..s,small:Some(art.Detail{..d,strength:0f64})};
    return art.transfer(prepared(s),0.5f64,true)==0.8f64 && art.transfer(prepared(s),0.75f64,true)==1f64 &&
        art.transfer(prepared(unlit),0f64,true)==1f64 && art.transfer(None,1.5f64,true)==1.5f64;
}
fn invalid(s:art.Settings)->Bool {return art.prepare(Some(s)).fold(fn(v)=>false,fn(e)=>true);}
fn rejected(fields:List<art.Clause>)->Bool {
    let m=art.Mask{..art.mask(),include:Some([rule(fields)])};
    return invalid(art.Settings{..art.defaults(),cast:Some(m)});
}
fn test_prepare_rejects_non_solid_and_inconsistent_fields()->Bool {
    let tag=art.text("tag","roof");
    return rejected([]) && rejected([tag,tag]) && rejected([art.text("medium","mist")]) &&
        rejected([art.text("mediumKind","glass")]) && rejected([art.text("direction","south")]) &&
        rejected([art.id("tag",7f64)]) && rejected([art.id("object",2.25f64)]) &&
        rejected([art.id("material",9007199254740992f64)]) && !rejected([art.id("object",-42f64)]);
}
fn test_selector_names_count_utf16_and_preserve_spaces()->Bool {
    var s:String="🌿";
    for i in 0..7 {s=string_concat(s,s);}
    let spaced=art.Mask{..art.mask(),include:Some([rule([art.text("part"," rim ")])])};
    return !rejected([art.text("part",s)]) && rejected([art.text("part",string_concat(s,"a"))]) &&
        rejected([art.text("part","　  ")]) && art.allows(Some(spaced),art.Target{..art.target(),part:" rim "}) &&
        !art.allows(Some(spaced),art.Target{..art.target(),part:"rim"});
}
fn test_ramp_and_reference_guards()->Bool {
    let rows:Buffer<f64>=buffer_fill(17,1f64);
    let v=rows.freeze();
    let s=art.defaults();
    let bad=art.Detail{..art.detail(1e-300f64),referenceSize:1e300f64};
    return art.prepare(None)==Ok(None) && art.prepare(Some(s))==Ok(None) &&
        invalid(art.Settings{..s,ramp:Some([1f64])}) && invalid(art.Settings{..s,ramp:Some([0.6f64,0.1f64,1f64])}) &&
        invalid(art.Settings{..s,ramp:Some([0f64,0.8f64])}) && invalid(art.Settings{..s,ramp:Some(v)}) &&
        !invalid(art.Settings{..s,ramp:Some(v.take(16))}) && invalid(art.Settings{..s,small:Some(art.detail(0f64))}) &&
        invalid(art.Settings{..s,small:Some(bad)}) && invalid(art.Settings{..s,small:Some(art.Detail{..art.detail(1f64),strength:1.1f64})});
}

// Build the six authored typed-array rows below. The last one lives in
// unused capacity, outside world.count. Read data[6..7], pix[0..1],
// fine[11] and surfaceData[4] after KIT.shadowArt.frame at each footprint.
fn world()->art.Frame {
    var data:Buffer<f32>=buffer_fill(96,0.0);
    var pix:Buffer<f32>=buffer_fill(48,0.0);
    var fine:Buffer<f32>=buffer_fill(72,0.0);
    var surface:Buffer<f32>=buffer_fill(48,0.0);
    var lod:Buffer<f32>=Buffer.empty();
    let limits:List<f32>=[0.0625,0.0625,0.125,0.0,0.25,0.0625];
    for i in 0..6 {
        let v=f32_from_f64(f64_from_u32(i));
        data=data.set(i*16+6,17.0+v).set(i*16+7,choose(i==1,991.0,100.0+v));
        pix=pix.set(i*8,choose(i==2,0.0,13.0+v)).set(i*8+1,19.0+v);
        fine=fine.set(i*12+11,23.0+v);
        surface=surface.set(i*8,choose(i==2,0.0,2.0)).set(i*8+4,0.125);
        lod=lod.push(limits.at_or(i,0.0)).push(100.0+v).push(200.0+v).push(300.0+v).push(400.0+v).push(0.5+v*0.0625);
    }
    return art.Frame{count:5,data:data.freeze(),pix:pix.freeze(),fine:fine.freeze(),surfaceData:surface.freeze(),shadowLod:lod.freeze()};
}
fn channels(w:art.Frame,i:u32)->List<f32> {
    return [w.data.at_or(i*16+6,0.0),w.data.at_or(i*16+7,0.0),w.pix.at_or(i*8,0.0),w.pix.at_or(i*8+1,0.0),
        w.fine.at_or(i*12+11,0.0),w.surfaceData.at_or(i*8+4,0.0)];
}
fn test_frame_respects_threshold_and_retained_paint()->Bool {
    let w=world();
    let a=art.frame(w,0.125f64);
    return art.frame(w,0.0625f64)==w && art.frame(w,0f64)==w &&
        channels(a,0)==[17.0,200.0,300.0,400.0,0.0,0.5] && channels(a,1)==[18.0,991.0,14.0,20.0,24.0,0.125] &&
        channels(a,2)==channels(w,2) && channels(w,0)==[17.0,100.0,13.0,19.0,23.0,0.125];
}
fn test_frame_updates_only_active_planes_and_live_rows()->Bool {
    let w=world();
    let a=art.frame(w,0.25f64);
    let b=art.frame(w,0.251f64);
    return channels(a,2)==[19.0,202.0,0.0,21.0,0.0,0.125] && channels(a,4)==channels(w,4) &&
        channels(b,4)==[21.0,204.0,304.0,404.0,0.0,0.75] && channels(b,3)==channels(w,3) &&
        channels(b,5)==channels(w,5) && art.frame(b,0.251f64)==b && b.shadowLod==w.shadowLod;
}
fn test_empty_sidecars_and_short_shadow_table()->Bool {
    let v=world();
    let w=art.Frame{..v,pix:[],fine:[],surfaceData:[],shadowLod:v.shadowLod.take(6)};
    let a=art.frame(w,1f64);
    return length(a.pix)==0 && length(a.fine)==0 && length(a.surfaceData)==0 &&
        a.data.at_or(7,0.0)==200.0 && a.data.drop(8)==w.data.drop(8) &&
        art.frame(art.Frame{..w,shadowLod:[]},1f64)==art.Frame{..w,shadowLod:[]};
}
