module Studio.RenderStageStreamTests;

import "../src/render_color_stages.ink" as c;
import "../src/render_spatial_grade.ink" as grade;
import "../src/rig.ink" as rig;

// Texture and uniform captures from KIT.rendering.colorStages.create,
// RenderStages.apply and InkSpatialGrade.bake at ee23e527. One lit rule,
// two frame rules, and two rank textures with different aspect ratios.
fn color(id:u32,v:c.RGB)->c.RGB {
    return if id==1 {c.rgb(v.r+0.125f64,v.g*0.5f64,v.b*2f64)}
        else {c.rgb(1f64-v.b,v.r-0.125f64,v.g*0.25f64)};
}
fn water()->grade.Grade {
    let b=grade.Bounds{min:rig.point(-1f64,-2f64,-3f64),max:rig.point(1f64,2f64,5f64),size:rig.point(2f64,1f64,1f64)};
    return grade.Grade{bounds:b,names:["wet","salt"],bytes:[128,64,0,0,255,128,0,0]};
}
fn palettes()->List<c.Policy> {
    let p=c.Palette{count:2,packed:[0,0xffffff,0xff0000],width:2,height:1,ranks:[0.25,0.75],amount:1f64};
    let q=c.Palette{count:2,packed:[0x123456,0xabcdef],width:1,height:2,ranks:[0.375,0.625],amount:0.625f64};
    return [c.Policy{palette:p,weight:1f64,masked:false},c.Policy{palette:q,weight:1f64,masked:false}];
}
fn rules()->List<c.FrameRule> {
    let a=c.Active{id:1,weight:0.75f64,stackAmount:0.5f64};
    let b=c.Active{id:2,weight:0.5f64,stackAmount:0.5f64};
    return [c.FrameRule{stack:b,order:2f64,selected:false,mask:Some(grade.mask("wet"))},
        c.FrameRule{stack:a,order:1f64,selected:false,mask:None}];
}
fn upload(skip:Bool)->c.Stages {
    let a=c.Rule{id:2,weight:1f64,stackAmount:1f64,mask:1f64};
    let p=c.Surface{packed:0,painted:false,paint:c.rgb(0f64,0f64,0f64),shade:[a]};
    let u=c.Upload{..c.defaults(),planned:true,frames:rules(),palettes:palettes(),surfaces:[p],skipMasks:skip,grade:Some(water())};
    return c.upload(c.create(),u,fn(id,v)=>color(id,v),fn(v)=>v).fold(fn(s)=>c.resize(s,4,2),fn(e)=>c.create());
}
fn table(t:List<c.LookupTable>,i:u32)->c.LookupTable {
    let blank=c.LookupTable{rules:[],offset:0,continuous:false};
    return t.at_or(i,blank);
}
fn page(t:List<c.LookupTable>,i:u32,start:u32,count:u32)->c.StagePage {
    return c.tablePage(table(t,i),start,count,fn(id,v)=>color(id,v));
}
fn addresses(s:c.Stream)->Bool {
    let p=s.control.words;
    return s.size==109508 && s.control.offset==15625 && length(p)==131 &&
        p.take(7)==[2,2,0,15756,2,1,1] &&
        p.drop(7).take(6)==[f32_bits(-1.0),f32_bits(-2.0),f32_bits(-3.0),f32_bits(0.5),f32_bits(0.25),f32_bits(0.125)] &&
        p.drop(13).take(6)==[15758,f32_bits(-1.0),f32_bits(0.375),62633,0,f32_bits(0.25)] &&
        c.volumePage(s.volume,0,3)==c.StagePage{offset:15756,words:[0x4080,0x80ff]} &&
        c.volumePage(s.volume,1,1)==c.StagePage{offset:15757,words:[0x80ff]};
}
fn swatches(p:List<u32>)->Bool {
    return p.drop(19).take(12)==[15656,2,3,2,1,f32_bits(1.0),15706,2,2,1,2,f32_bits(0.625)] &&
        p.drop(31).take(4)==[0xff000000,0xffffffff,0xff0000ff,0] &&
        p.drop(79).take(5)==[f32_bits(0.25),f32_bits(0.75),0xff563412,0xffefcdab,0] &&
        p.drop(129)==[f32_bits(0.375),f32_bits(0.625)];
}
fn test_padded_texture_rank_rectangles_are_addressed_as_compact_tiles()->Bool {
    return c.stream(upload(false)).fold(fn(s)=>addresses(s) && swatches(s.control.words),fn(e)=>false);
}
fn checkTables(s:c.Stream)->Bool {
    let first=page(s.frame,0,0,2);
    let last=page(s.frame,0,15624,5);
    let blue=page(s.frame,1,0,1);
    let corner=page(s.frame,1,15624,1);
    return page(s.lit,0,0,2)==c.StagePage{offset:0,words:[0xff0000ff,0xff0000ff]} &&
        page(s.lit,0,15624,2)==c.StagePage{offset:15624,words:[0xff40df00]} &&
        first==c.StagePage{offset:15758,words:[f32_bits(0.125),0,0,f32_bits(0.1666259765625),0,0]} &&
        last==c.StagePage{offset:62630,words:[f32_bits(1.125),f32_bits(0.5),f32_bits(2.0)]} &&
        blue==c.StagePage{offset:62633,words:[f32_bits(1.0),f32_bits(-0.125),0]} &&
        corner==c.StagePage{offset:109505,words:[0,f32_bits(0.875),f32_bits(0.25)]};
}
fn test_lookup_pages_preserve_spatial_headroom_and_lit_byte_clamping()->Bool {
    return c.stream(upload(false)).fold(fn(s)=>checkTables(s),fn(e)=>false);
}
fn checkSkip(s:c.Stream)->Bool {
    return s.size==31378 && s.control.words.take(4)==[1,2,0,0] &&
        s.control.words.drop(13).take(3)==[15753,f32_bits(-1.0),f32_bits(1.0)] &&
        page(s.frame,0,0,2)==c.StagePage{offset:15753,words:[0xff00000c,0xff000017]} &&
        page(s.frame,0,15624,2)==c.StagePage{offset:31377,words:[0xffffcfff]} &&
        page(s.frame,0,16000,2)==c.StagePage{offset:31378,words:[]};
}
fn test_skipping_masks_replaces_the_volume_and_spatial_tables_with_one_byte_lookup()->Bool {
    return c.stream(upload(true)).fold(fn(s)=>checkSkip(s),fn(e)=>false);
}
fn test_no_post_no_tail_and_invalid_volume_rejected_before_streaming()->Bool {
    let s=upload(false);
    let malformed=grade.Grade{..water(),bytes:[0,0,0,0]};
    let bad=c.Stages{..s,frame:c.Frames{..s.frame,volume:Some(malformed)}};
    return c.stream(c.create()).fold(fn(x)=>x.size==0 && length(x.control.words)==0,fn(e)=>false) &&
        c.stream(c.dispose(s))==Err("Color stages disposed") && c.stream(bad)==Err("Invalid stage volume");
}

graphics {
    @vertex @builtin(position)
    fn streamVertex(@builtin(vertex_index) i:u32)->Vec4<f32> {
        return Vec4<f32>(f32((i<<1u)&2u)*2.0-1.0,f32(i&2u)*2.0-1.0,0.0,1.0);
    }
    @fragment @location(0)
    fn streamFragment(@builtin(position) pixel:Vec4<f32>)->Vec4<f32> {
        let view=c.StageView(Vec3<f32>(0.0,0.0,1.0),Vec3<f32>(1.0,0.0,0.0),Vec3<f32>(0.0,1.0,0.0),
            Vec3<f32>(0.0,0.0,1.0),Vec4<f32>(1.0,2.0,0.0,2.0),false);
        let source=c.renderStageLit(Vec3<f32>(0.25,0.5,0.75),1.0);
        let p=Vec2<u32>(u32(pixel.x),u32(pixel.y));
        return Vec4<f32>(c.stagePresent(source,p,Vec2<u32>(4u,2u),0.5,view,15625u),1.0);
    }
}
