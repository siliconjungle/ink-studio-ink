module Studio.RenderStagePixels;

import "render_color_stages.ink" as stage;
import "render_grid.ink" as image;
import "rig.ink" as rig;

// KIT.rendering.colorStages.create, rendering/color-stages.js. Use the
// renderer's frame pages directly. Their addresses follow any lit tables,
// palette records and grade voxels, so a lit layer cannot silently replace
// a frame layer. Only the current frame tables are needed for presentation.
record Look {stages:stage.Stages,tables:List<stage.StagePage>,wide:Bool,}
fn spatial(s:stage.Stages)->Bool {return s.frame.volume.fold(fn(g)=>true,fn(unit)=>false);}
fn checked(s:stage.Stages,stream:stage.Stream,pages:List<stage.StagePage>)->Result<Look,String> {
    if length(pages)!=length(stream.frame) {return Err("Missing frame tables");}
    let fallback=stage.LookupTable{offset:0,rules:[],continuous:false};
    var i:u32=0;
    var valid:Bool=true;
    for page in pages {
        let job=stream.frame.at_or(i,fallback);
        valid=valid && page.offset==job.offset && length(page.words)==stage.tableSize(job.continuous);
        i=i+1;
    }
    if !valid {return Err("Frame table does not match its stream");}
    return Ok(Look{stages:s,tables:pages,wide:spatial(s)});
}
pub fn bind(s:stage.Stages,pages:List<stage.StagePage>)->Result<Look,String> {
    let stream=stage.stream(s)?;
    return checked(s,stream,pages);
}
// Resolve one full layer at a time. The page callback can use tablePage
// with the current rule sampler or read the same already uploaded words.
pub fn bake(s:stage.Stages,fill:fn(stage.LookupTable)->stage.StagePage)->Result<Look,String> {
    let stream=stage.stream(s)?;
    let pages=stream.frame.map(fn(job)=>fill(job));
    return checked(s,stream,pages);
}
pub fn resize(s:Look,width:u32,height:u32)->Look {
    return Look{..s,stages:stage.resize(s.stages,width,height)};
}
fn component(words:List<u32>,index:u32)->f64 {
    return f64_from_f32(f32_from_bits(words.at_or(index,0)));
}
fn readWide(words:List<u32>,index:u32)->stage.RGB {
    let at=index*3;
    return stage.rgb(component(words,at),component(words,at+1),component(words,at+2));
}
fn fetch(s:Look,i:u32,c:stage.RGB)->stage.RGB {
    let page=s.tables.at_or(i,stage.StagePage{offset:0,words:[]});
    if !s.wide {return stage.lit(c,1f64,page.words);}
    let words=page.words;
    return stage.sampleWith(c,fn(index)=>readWide(words,index));
}

// Packed captures and depth samples use top-left rows. The original
// fragment shader receives a bottom-left pixel coordinate, then flips y
// once more for screen-aligned palette ranks. Depth is the normalized
// world-depth channel, not a distance or a surface ID.
record Scene {color:image.Frame,depth:List<f64>,camera:stage.Camera,}
pub fn flat(color:image.Frame)->Scene {
    let view=stage.Camera{eye:rig.zero(),view:rig.identity(),near:0f64,far:1f64,x:1f64,y:1f64,ortho:false};
    return Scene{color:color,depth:[],camera:view};
}
fn shade(s:Look,camera:stage.Camera,p:stage.Pixel)->u32 {
    let color=stage.present(s.stages,p,camera,fn(i,c)=>fetch(s,i,c));
    return stage.litWord(color);
}
fn graded(s:Look,q:Scene)->image.Frame {
    let f=q.color;
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for pixel in f.pixels {
        let y=f.h-1-quot_or(i,f.w,0);
        let depth=q.depth.at_or(i,1f64);
        let p=stage.Pixel{x:rem_or(i,f.w,0),y:y,depth:depth,color:stage.unpack(pixel)};
        out=out.push(shade(s,q.camera,p));
        i=i+1;
    }
    return image.Frame{..f,pixels:out.freeze(),alpha:true};
}
fn column(n:u32,w:u32)->List<u32> {
    let start:Buffer<u32>=Buffer.empty();
    return repeat_until(w,start,fn(b)=>false,fn(i)=>fn(b)=>b.push(stage.nearestSource(i,n,w))).freeze();
}
fn row(n:u32,h:u32)->List<u32> {
    let start:Buffer<u32>=Buffer.empty();
    return repeat_until(h,start,fn(b)=>false,fn(i)=>fn(b)=>b.push(n-1-stage.nearestSource(h-1-i,n,h))).freeze();
}
fn blit(f:image.Frame,w:u32,h:u32)->image.Frame {
    if f.w==w && f.h==h {return f;}
    let xs=column(f.w,w);
    let ys=row(f.h,h);
    var out:Buffer<u32>=Buffer.empty();
    for y in ys {
        let first=y*f.w;
        for x in xs {out=out.push(f.pixels.at_or(first+x,0));}
    }
    return image.Frame{w:w,h:h,alpha:true,pixels:out.freeze()};
}
// Run palette and mask sampling at source resolution, then do one
// nearest-neighbor blit. Invalid attachments fail before any image work.
pub fn present(s:Look,q:Scene,outW:u32,outH:u32)->Result<image.Frame,String> {
    let f=q.color;
    if s.stages.released || f.w==0 || f.h==0 || f.w!=s.stages.width || f.h!=s.stages.height ||
            f64_from_u32(length(f.pixels))!=f64_from_u32(f.w)*f64_from_u32(f.h) {
        return Err("Color source does not match frame size");
    }
    if s.wide && length(q.depth)!=length(f.pixels) {return Err("Expected aligned world depth");}
    if outW==0 || outH==0 || outW>quot_or(4294967295,outH,0) {return Err("Invalid presentation size");}
    return Ok(blit(graded(s,q),outW,outH));
}
