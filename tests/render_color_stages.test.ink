module Studio.RenderColorStagesTests;
import "../src/render_color_stages.ink" as stage;
import "../src/render_spatial_grade.ink" as volume;
import "../src/rig.ink" as rig;

fn test_linear_grade_addressing_and_stop_clamps()->Bool {
    let dark=stage.rgb(0f64,0f64,0f64);
    let middle=stage.rgb(0.25f64,0.5f64,0.75f64);
    let light=stage.rgb(1f64,1f64,1f64);
    let curve=[stage.stop(0f64,dark),stage.stop(0.5f64,middle),stage.stop(1f64,light)];
    let channels=stage.channels(curve,stage.rgb(0.25f64,0.5f64,0.75f64));
    return stage.ramp(curve,-1f64)==dark && stage.ramp(curve,2f64)==light &&
        stage.ramp(curve,0.5f64)==middle && channels==stage.rgb(0.125f64,0.5f64,0.875f64);
}
fn test_stretch_preserves_headroom_until_lut_quantization()->Bool {
    let red=stage.rgb(1f64,0f64,0f64);
    let gray=stage.saturate(red,0f64);
    let bold=stage.stretch(red,0.35f64,1.06f64);
    return gray==stage.rgb(0.3f64,0.3f64,0.3f64) && bold.r>1f64 && bold.g<0f64 &&
        stage.litWord(bold)==stage.litWord(red);
}

fn test_row_wrap()->Bool {
    let a=stage.rowAddress(511);
    let b=stage.rowAddress(512);
    return a.x==511 && a.y==0 && b.x==0 && b.y==1 && stage.rowHeight(0,0)==1 && stage.rowHeight(1,513)==2;
}

fn close(a:f64,b:f64)->Bool {return a-b<1e-12f64 && b-a<1e-12f64;}
fn matches(a:stage.RGB,r:f64,g:f64,b:f64)->Bool {
    return close(a.r,r) && close(a.g,g) && close(a.b,b);
}

fn test_rgb_low_byte_and_signed_material_delta()->Bool {
    let paint=stage.rgb(0.5f64,0f64,1f64);
    let delta=stage.materialDelta(8405024,paint);
    let row=stage.Row{delta:delta,slot:3};
    let baked=stage.material(stage.unpack(8405024),row);
    let tinted=stage.material(stage.rgb(0.9f64,0.1f64,0.5f64),row);
    return matches(baked,0.5f64,0f64,1f64) && matches(tinted,1f64,0f64,0.9980392156862745f64)
        && stage.rowWords(row).at_or(3,0)==f32_bits(3.0);
}

fn test_disabled_and_enabled_surface_rows()->Bool {
    let words=stage.rowWords(stage.Row{delta:stage.rgb(-0.5f64,0.25f64,0.125f64),slot:5});
    let off=stage.rowAt(words,0,false);
    let on=stage.rowAt(words,0,true);
    return off.slot==0 && matches(off.delta,0f64,0f64,0f64) &&
        on.slot==5 && matches(on.delta,-0.5f64,0.25f64,0.125f64);
}

fn test_lut_order_and_rounding()->Bool {
    let word=stage.litWord(stage.rgb(1.2f64,0.5f64,-1f64));
    return word==4278223103 && stage.lutIndex(1,4,6,13)==19704 &&
        matches(stage.lattice(19704),0.16666666666666666f64,0.25f64,0.5416666666666666f64)
        && matches(stage.lattice(15624),1f64,1f64,1f64);
}

fn test_lut_coordinates()->Bool {
    let p=stage.lookup(stage.rgb(0.1875f64,0.2604166666666667f64,0.5729166666666666f64),2);
    let edge=stage.lookup(stage.rgb(-2f64,3f64,1f64),0);
    return p.layer==2 && close(p.u0,0.528f64) && close(p.u1,0.568f64) &&
        close(p.v,0.27f64) && close(p.blend,0.75f64) &&
        close(edge.u0,0.9608f64) && edge.u0==edge.u1 && close(edge.v,0.98f64);
}

fn test_lut_eight_taps_and_layer_offset()->Bool {
    // Second layer at (4.5,6.25,13.75). Encode each axis independently
    // so swapping the green and blue strides cannot produce the same RGB.
    var table:Buffer<u32>=buffer_fill(31250,0);
    table=table.set(19704,0);
    table=table.set(19705,255);
    table=table.set(20329,65280);
    table=table.set(20330,65535);
    table=table.set(19729,16711680);
    table=table.set(19730,16711935);
    table=table.set(20354,16776960);
    table=table.set(20355,16777215);
    let c=stage.rgb(0.1875f64,0.2604166666666667f64,0.5729166666666666f64);
    return matches(stage.lit(c,2f64,table.freeze()),0.5f64,0.25f64,0.75f64);
}

fn test_lit_bypass_and_upper_corner()->Bool {
    let c=stage.rgb(3f64,2f64,1f64);
    let blank:Buffer<u32>=buffer_fill(15625,0);
    let table=blank.set(15624,255).freeze();
    return matches(stage.lit(c,0.5f64,[]),3f64,2f64,1f64) &&
        matches(stage.lit(c,1f64,table),1f64,0f64,0f64);
}

fn test_half_storage_rounds_ties_even()->Bool {
    return stage.surfaceWord(65504f64)==f32_bits(65504.0) && stage.surfaceWord(65520f64)==2139095040 &&
        stage.surfaceWord(0.3333333333333333f64)==1051369472 &&
        stage.surfaceWord(-0.500244140625f64)==f32_bits(-0.5) &&
        stage.surfaceWord(0.0000000298023223876953125f64)==0 &&
        stage.surfaceWord(0.0000000894069671630859375f64)==872415232;
}

fn test_authored_sample_and_albedo_reference()->Bool {
    let base:List<f32>=[-2.0,3.5,4.0,0.0,0.0,0.0,0.0,8405024.0];
    let pix:List<f32>=[1.0,0.0,0.0,0.0,1.0,0.0];
    let a=stage.sourceAt(base,pix,0,1,true);
    let b=stage.sourceAt(base,pix,0,0,false);
    let zero=stage.Point{x:0f64,y:0f64,z:0f64};
    let sample=a.sample.at_or(0,stage.Sample{position:zero,worldPosition:zero,normal:[],time:1f64});
    return a.cacheKey==25182240 && a.albedo.at_or(0,3)==0 && sample.time==0f64 &&
        sample.position.x== -2f64 && sample.worldPosition.y==3.5f64 && sample.normal.at_or(0,zero).y==1f64 &&
        length(b.sample)==0 && length(b.albedo)==0 && b.cacheKey==8405024;
}

fn test_rebirth_pool_reflection_coordinates()->Bool {
    // The dark endpoint in render/shaders.js is passed through the
    // reflection slot after the splat's own lighting contribution.
    let q=stage.lookup(stage.rgb(0.02f64,0.08f64,0.15f64),1);
    return close(q.u0,0.121568f64) && close(q.u1,0.161568f64) &&
        close(q.v,0.0968f64) && close(q.blend,0.6f64);
}

fn point(rules:List<stage.Rule>)->stage.Surface {
    return stage.Surface{packed:0,painted:false,paint:stage.rgb(0f64,0f64,0f64),shade:rules};
}
fn rule(id:u32,mask:f64)->stage.Rule {
    return stage.Rule{id:id,mask:mask,weight:0.75f64,stackAmount:0.6f64};
}
fn reflection()->stage.Active {return stage.Active{id:90,weight:1f64,stackAmount:1f64};}
fn grouped(p:stage.Plan)->Bool {
    let first=p.groups.at_or(0,[]).at_or(0,reflection());
    let second=p.groups.at_or(1,[]);
    return p.used && p.height==2 && length(p.rows)==4096 && length(p.groups)==3 &&
        first.id==11 && close(first.weight,0.4f64) && close(first.stackAmount,0.6f64) &&
        length(second)==1 && second.at_or(0,reflection()).id==11 &&
        p.rows.at_or(3,0)==f32_bits(1.0) && p.rows.at_or(7,0)==f32_bits(1.0) &&
        p.rows.at_or(11,99)==0 && p.rows.at_or(15,0)==f32_bits(2.0) &&
        p.reflectionSlot==3 && p.groups.at_or(2,[]).at_or(0,first).id==90;
}
fn test_mask_ties_slot_reuse_inactive_rule_and_reflection()->Bool {
    let a=rule(11,0.5f64);
    let b=rule(11,0.53f64);
    let off=rule(4,0.03f64);
    let rows=[point([a]),point([b]),point([off]),point([off,a])];
    return stage.prepareSurfaces(rows,513,3,[reflection()]).fold(fn(p)=>grouped(p),fn(e)=>false);
}
fn test_maximum_counts_reflection()->Bool {
    let a=point([rule(3,1f64)]);
    return stage.prepareSurfaces([a,a],0,1,[reflection()]).fold(fn(p)=>false,
        fn(e)=>e=="Too many WebGL lit look combinations");
}
fn test_material_only_and_noop()->Bool {
    let same=stage.Surface{packed:255,painted:true,paint:stage.rgb(1f64,0f64,0f64),shade:[]};
    let changed=stage.Surface{..same,paint:stage.rgb(0.75f64,0.25f64,0f64)};
    let plain=stage.prepareSurfaces([same],0,1,[reflection()]).fold(fn(p)=>!p.used && p.reflectionSlot==1,fn(e)=>false);
    return plain && stage.prepareSurfaces([changed],0,0,[]).fold(fn(p)=>p.used &&
        p.rows.at_or(0,0)==f32_bits(-0.25) && p.rows.at_or(1,0)==f32_bits(0.25),fn(e)=>false);
}

graphics {
    record StagePoint {@builtin(position) position:Vec4<f32>,@location(0) tint:Vec4<f32>,}
    @vertex
    fn stageVertex(@builtin(vertex_index) i:u32)->StagePoint {
        let row=stage.renderStageRow(i,i<512u);
        let c=stage.renderStageMaterial(Vec3<f32>(0.5,0.3,0.9),row);
        let lit=stage.renderStageLit(c,row.w);
        return StagePoint(Vec4<f32>(0.0,0.0,0.0,1.0),Vec4<f32>(lit,1.0));
    }
    @fragment @location(0)
    fn stageFragment(v:StagePoint)->Vec4<f32> {
        return Vec4<f32>(stage.renderStageLit(v.tint.xyz,v.tint.w),1.0);
    }
}

// Captured texture and uniform data from rendering/color-stages.js
// ee23e527e767bd90a47edc8a817c6774dbfd7a83, with a one-voxel wet mask.
fn wetGrade()->volume.Grade {
    let b=volume.Bounds{min:rig.zero(),max:rig.point(1f64,1f64,1f64),size:rig.point(1f64,1f64,1f64)};
    return volume.Grade{bounds:b,names:["wet"],bytes:[128,0,0,0]};
}
fn swatches()->stage.Palette {
    return stage.Palette{count:2,packed:[0,16777215,16711680],width:2,height:1,ranks:[0.25,0.75],amount:1f64};
}
fn settings()->stage.Upload {
    let mask=stage.FrameRule{stack:stage.Active{id:2,weight:0.5f64,stackAmount:0.5f64},order:3f64,
        mask:Some(volume.mask("wet")),selected:false};
    let base=stage.FrameRule{..mask,stack:stage.Active{id:1,weight:0.75f64,stackAmount:0.5f64},order:1f64,mask:None};
    let policy=stage.Policy{palette:swatches(),weight:0.5f64,masked:false};
    return stage.Upload{..stage.defaults(),planned:true,frames:[mask,base],grade:Some(wetGrade()),
        palettes:[policy,stage.Policy{..policy,weight:0.49f64},stage.Policy{..policy,masked:true}]};
}
fn loaded(u:stage.Upload)->stage.Stages {
    return stage.upload(stage.create(),u,fn(id,c)=>c,fn(c)=>c).fold(fn(v)=>v,fn(e)=>stage.create());
}
fn test_frame_layers()->Bool {
    let s=loaded(settings());
    let layers=s.frame.layers;
    return s.active && s.post && s.blackStable && length(s.palettes)==1 &&
        s.frame.rules.map(fn(v)=>v.stack.id)==[1,2] && layers.map(fn(v)=>v.channel)==[-1f64,0f64] &&
        layers.map(fn(v)=>v.amount)==[0.375f64,0.25f64] &&
        layers.map(fn(v)=>v.rules.at_or(0,reflection()).weight)==[1f64,1f64];
}
fn test_disabled_and_skip()->Bool {
    let off=loaded(stage.Upload{..settings(),stage:"off"});
    let skip=loaded(stage.Upload{..settings(),skipMasks:true});
    return !off.active && !off.post && skip.active && skip.post && skip.frame.rules.map(fn(v)=>v.stack.id)==[1] &&
        skip.frame.layers.map(fn(v)=>v.amount)==[1f64] && skip.frame.layers.map(fn(v)=>v.channel)==[-1f64];
}
fn test_protected_swatch_and_rectangular_rank_tile()->Bool {
    let red=stage.rgb(0.999f64,0f64,0f64);
    let c=stage.rgb(0.4f64,0.4f64,0.4f64);
    return matches(stage.quantizeStage(swatches(),red,0,0,true),1f64,0f64,0f64) &&
        matches(stage.quantizeStage(swatches(),c,2,3,true),1f64,1f64,1f64) &&
        matches(stage.quantizeStage(swatches(),c,3,1,true),0f64,0f64,0f64);
}
fn camera()->stage.Camera {
    return stage.Camera{eye:rig.point(0.5f64,0.5f64,1.5f64),view:rig.identity(),near:0f64,far:2f64,x:0.5f64,y:0.5f64,ortho:false};
}
fn changeColor(id:u32,c:stage.RGB)->stage.RGB {
    return if id==1 {stage.rgb(1f64,0f64,0f64)} else {stage.rgb(0f64,0f64,1f64)};
}
fn framed()->stage.Stages {
    let u=stage.Upload{..settings(),stage:"frame"};
    return stage.upload(stage.create(),u,fn(id,c)=>changeColor(id,c),fn(c)=>c).fold(fn(v)=>v,fn(e)=>stage.create());
}
fn test_trace()->Bool {
    let s=framed();
    let t=stage.trace(s,rig.point(0.5f64,0.5f64,0.5f64),stage.rgb(0f64,0f64,0f64),fn(id,c)=>changeColor(id,c));
    return !s.blackStable && t.contributions.map(fn(v)=>v.effectiveWeight)==[0.375f64,32f64/255f64] &&
        matches(t.rgb,0.375f64*(1f64-32f64/255f64),0f64,32f64/255f64);
}
record Present {direct:Bool,source:stage.Address,color:stage.RGB,}
fn shown(s:stage.Stages,depth:f64)->Present {
    let dest=stage.Address{x:8,y:4};
    let p=stage.Address{x:3,y:2};
    let d=stage.destination(s,dest,p).fold(fn(v)=>v,fn(u)=>stage.Destination{direct:true,source:p});
    let value=stage.Pixel{x:d.source.x,y:d.source.y,depth:depth,color:stage.rgb(0f64,0f64,0f64)};
    let color=stage.present(s,value,camera(),fn(i,j)=>changeColor(i+1,j));
    return Present{direct:d.direct,source:d.source,color:color};
}
fn test_present_and_resize()->Bool {
    let s=stage.resize(stage.resize(framed(),4,2),4,2);
    let v=shown(s,0.5f64);
    return !v.direct && v.source==stage.Address{x:1,y:1} &&
        matches(v.color,0.375f64*(1f64-32f64/255f64),0f64,32f64/255f64) &&
        matches(shown(s,0.999f64).color,0.375f64,0f64,0f64) &&
        stage.dispose(stage.dispose(s)).released;
}
fn test_upload_lookup()->Bool {
    let a=stage.uploadLookup(15624,2,false,fn(c)=>stage.rgb(c.r,0.5f64,2f64));
    let b=stage.uploadLookup(0,1,true,fn(c)=>stage.rgb(-1f64,0.5f64,2f64));
    return a==[stage.rgb(1f64,128f64/255f64,1f64)] && b==[stage.rgb(-1f64,0.5f64,2f64)];
}
fn test_palette_upload_and_layer_filter()->Bool {
    let words=stage.paletteWords(swatches());
    let texels=stage.uploadLookup(0,2,false,fn(v)=>v);
    let c=stage.sampleLookup(stage.rgb(0.5f64/24f64,0f64,0f64),texels);
    return words.take(3)==[4278190080,4294967295,4278190335] && words.drop(48)==[f32_bits(0.25),f32_bits(0.75)] &&
        matches(c,5.5f64/255f64,0f64,0f64);
}
fn test_receiver_projection()->Bool {
    let c=stage.Camera{..camera(),view:rig.axes(rig.identity().y,rig.identity().z,rig.identity().x)};
    let p=stage.worldLookPoint(c,1f64,0f64,0.25f64);
    let q=stage.worldLookPoint(stage.Camera{..c,ortho:true},1f64,0f64,0.25f64);
    return p.fold(fn(v)=>v==rig.point(0f64,0.75f64,1.25f64),fn(u)=>false) &&
        q.fold(fn(v)=>v==rig.point(0f64,1f64,1f64),fn(u)=>false) &&
        stage.worldLookPoint(c,0f64,0f64,-0.1f64).fold(fn(v)=>false,fn(u)=>true);
}
fn test_pool_and_surface_binding()->Bool {
    let tint=stage.rgb(0.25f64,0.5f64,0.75f64);
    let pool=stage.Pool{..stage.dry(),linked:true,wet:true,first:10,end:15,tint:tint,reflection:[reflection()]};
    let u=stage.Upload{..settings(),surfaces:[point([rule(1,1f64)])],pool:pool,optics:true,maximum:2};
    let s=stage.upload(stage.create(),u,fn(id,c)=>c,fn(c)=>stage.rgb(c.b,c.g,c.r)).fold(fn(v)=>v,fn(e)=>stage.create());
    let a=stage.bindPoolOptics(s,true);
    let b=stage.bindPoolOptics(s,false);
    return a.reflectionSlot==2 && matches(a.pool.tint,0.75f64,0.5f64,0.25f64) &&
        b.reflectionSlot==0 && b.pool.linked && !b.pool.wet && b.pool.first==0 &&
        stage.bindSurface(s,true,0).slot==1 && stage.bindSurface(s,false,0).slot==0;
}
fn test_lookup_texel()->Bool {
    let a=stage.Active{id:1,weight:0.75f64,stackAmount:0.5f64};
    let value=stage.lookupTexel([a],0,false,fn(i,c)=>changeColor(i,c));
    return matches(value,96f64/255f64,0f64,0f64);
}
