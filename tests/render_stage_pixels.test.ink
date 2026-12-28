module Studio.RenderStagePixelsTests;

import "../src/render_stage_pixels.ink" as frame;
import "../src/render_grid.ink" as image;
import "../src/render_color_stages.ink" as stage;
import "../src/render_spatial_grade.ink" as grade;
import "../src/edge_antialias.ink" as edge;
import "../src/render_edge_pixels.ink" as resolve;
import "../src/rig.ink" as r;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, rendering/color-stages.js.
// Capture texImage3D for options.stages.apply([r,g,b]) = [1-b,.25+.5*r,g*g].
// The first/last words are read directly. For off-lattice pixels, sample
// the captured 625 by 25 byte table with renderStageLut's linear weights.
fn gradeColor(c:stage.RGB)->stage.RGB {
    return stage.rgb(1f64-c.b,0.25f64+0.5f64*c.r,c.g*c.g);
}
fn rule(weight:f64,mask:Option<grade.Mask>)->stage.FrameRule {
    let stack=stage.Active{id:1,weight:weight,stackAmount:1f64};
    return stage.FrameRule{stack:stack,order:0f64,selected:false,mask:mask};
}
fn solid(w:u32,h:u32,words:List<u32>)->image.Frame {
    return image.Frame{w:w,h:h,pixels:words,alpha:true};
}
fn capture()->image.Frame {return solid(3,2,[0,0x4080c0,0x998877,0xff0000,0x00ff00,0x0000ff]);}
fn gradePage(job:stage.LookupTable)->stage.StagePage {
    return stage.tablePage(job,0,15625,fn(i,c)=>gradeColor(c));
}
fn directStages()->Result<stage.Stages,String> {
    let u=stage.Upload{..stage.defaults(),planned:true,stage:"frame",frames:[rule(1f64,None)]};
    return stage.upload(stage.create(),u,fn(i,c)=>gradeColor(c),fn(c)=>c);
}
fn direct()->Result<frame.Look,String> {
    let s=directStages()?;
    return frame.bake(stage.resize(s,3,2),fn(job)=>gradePage(job));
}
fn lookup()->Result<Bool,String> {
    let s=direct()?;
    let words=s.tables.at_or(0,stage.StagePage{offset:0,words:[]}).words;
    let color=frame.present(s,frame.flat(capture()),3,2)?;
    let big=frame.present(s,frame.flat(capture()),6,4)?;
    return Ok(length(words)==15625 && words.take(5)==[0xff0040ff,0xff0045ff,0xff004aff,0xff0050ff,0xff0055ff] &&
        words.drop(15622)==[0xffffb500,0xffffba00,0xffffbf00] &&
        color.pixels==[0xff0040ff,0xff419fbf,0xff497b66,0xff004000,0xffff40ff,0xff00bfff] &&
        big.pixels.take(6)==[0xff0040ff,0xff0040ff,0xff419fbf,0xff419fbf,0xff497b66,0xff497b66] &&
        big.pixels.drop(18)==[0xff004000,0xff004000,0xffff40ff,0xffff40ff,0xff00bfff,0xff00bfff]);
}
fn test_original_byte_lookup_on_a_complete_frame_and_scaled_display()->Bool {
    return lookup().fold(fn(ok)=>ok,fn(e)=>false);
}

fn paletteStages(amount:f64)->Result<stage.Stages,String> {
    let p=stage.Palette{count:2,packed:[0,0xffffff,0x112233],width:2,height:2,ranks:[0.0,1.0,1.0,0.0],amount:amount};
    let policy=stage.Policy{palette:p,weight:1f64,masked:false};
    let u=stage.Upload{..stage.defaults(),planned:true,stage:"palette",palettes:[policy]};
    return stage.upload(stage.create(),u,fn(i,c)=>c,fn(c)=>c);
}
fn palette(amount:f64)->Result<frame.Look,String> {
    let s=paletteStages(amount)?;
    return frame.bind(stage.resize(s,2,2),[]);
}
fn ranked()->Result<Bool,String> {
    let s=palette(1f64)?;
    let source=frame.flat(solid(2,2,[0x606060,0x606060,0x606060,0x332211]));
    let small=frame.present(s,source,2,2)?;
    let wide=frame.present(s,source,4,4)?;
    let upper:List<u32>=[0xffffffff,0xffffffff,0xff000000,0xff000000];
    let lower:List<u32>=[0xff000000,0xff000000,0xff332211,0xff332211];
    return Ok(small.pixels==[0xffffffff,0xff000000,0xff000000,0xff332211] &&
        wide.pixels==upper.concat(upper).concat(lower).concat(lower));
}
fn test_palette_dithers_the_source_before_blit_and_keeps_protected_ink()->Bool {
    return ranked().fold(fn(ok)=>ok,fn(e)=>false);
}
fn pipeline()->Result<Bool,String> {
    let s=palette(0f64)?;
    let w:u32=0xd0d0d0;
    let source=solid(3,3,[w,w,w,0,w,w,0,0,w]);
    let next=frame.resize(s,3,3);
    let target=edge.target(edge.retain(edge.create("shaded",33,"screenTriangle","edgeResolve",[],[])),3,3,fn(x,y)=>true);
    let colors=frame.present(next,frame.flat(source),3,3)?;
    let displayed=resolve.present(target,colors,[])?;
    return Ok(colors.pixels.at_or(4,0)==0xffffffff && displayed.pixels==
        [0xffe2e2e2,0xffffffff,0xffffffff,0xff2e2e2e,0xffa4a4a4,0xffffffff,0xff000000,0xff2e2e2e,0xffe2e2e2]);
}
fn test_a_resized_palette_capture_presents_through_the_edge_target()->Bool {
    return pipeline().fold(fn(ok)=>ok,fn(e)=>false);
}

// The original spatial upload stores [1.5,1.5,1.5,1] for every RGBA16F
// texel, rule [0,.5] and wet bytes [0,0,255,255,0,0,255,255]. Ink stream
// pages store only RGB, already rounded to half precision.
fn wetMask()->Result<grade.Grade,String> {
    let end=r.point(2f64,2f64,2f64);
    let box=grade.Bounds{min:r.zero(),max:end,size:end};
    return grade.bake(box,["wet"],fn(name,p)=>if p.y>=1f64 {1f64} else {0f64});
}
fn wetStage(wet:grade.Grade)->Result<stage.Stages,String> {
    let u=stage.Upload{..stage.defaults(),planned:true,stage:"frame",grade:Some(wet),
        frames:[rule(0.5f64,Some(grade.mask("wet")))]};
    return stage.upload(stage.create(),u,fn(i,c)=>stage.rgb(1.5f64,1.5f64,1.5f64),fn(c)=>c);
}
fn spatial()->Result<stage.Stages,String> {
    let wet=wetMask()?;
    let s=wetStage(wet)?;
    return Ok(stage.resize(s,2,2));
}
fn highRange()->Result<Bool,String> {
    let s=spatial()?;
    let stream=stage.stream(s)?;
    let job=stream.frame.at_or(0,stage.LookupTable{offset:0,rules:[],continuous:false});
    let all:Buffer<u32>=buffer_fill(46875,f32_bits(1.5));
    let page=stage.StagePage{offset:job.offset,words:all.freeze()};
    let bound=frame.bind(s,[page])?;
    let view=stage.Camera{eye:r.point(1f64,1f64,1f64),view:r.identity(),near:0f64,far:2f64,x:1f64,y:1f64,ortho:true};
    let q=frame.Scene{color:solid(2,2,[0,0,0,0]),depth:[0.5f64,1f64,0.5f64,0.5f64],camera:view};
    let a=frame.present(bound,q,2,2)?;
    let invalid=frame.flat(q.color);
    return Ok(job.continuous && a.pixels==[0xffbfbfbf,0xff000000,0xff000000,0xff000000] &&
        frame.present(bound,invalid,2,2).fold(fn(v)=>false,fn(e)=>true));
}
fn test_half_precision_headroom_depth_and_top_left_rows()->Bool {
    return highRange().fold(fn(ok)=>ok,fn(e)=>false);
}
fn errors()->Result<Bool,String> {
    let s=spatial()?;
    let regular=palette(1f64)?;
    let bad=stage.StagePage{offset:0,words:[0,0,0]};
    let tiny=frame.flat(solid(1,1,[0]));
    let aligned=frame.flat(solid(2,2,[0,0,0,0]));
    return Ok(frame.bind(s,[]).fold(fn(v)=>false,fn(e)=>true) &&
        frame.bind(s,[bad]).fold(fn(v)=>false,fn(e)=>true) &&
        frame.bind(stage.dispose(s),[]).fold(fn(v)=>false,fn(e)=>true) &&
        frame.present(regular,tiny,1,1).fold(fn(v)=>false,fn(e)=>true) &&
        frame.present(regular,aligned,0,2).fold(fn(v)=>false,fn(e)=>true));
}
fn test_reject_short_tables_missing_pages_and_invalid_targets()->Bool {
    return errors().fold(fn(ok)=>ok,fn(e)=>false);
}
