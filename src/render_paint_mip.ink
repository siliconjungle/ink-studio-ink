module Studio.RenderPaintMip;

import "portlens_render.ink" as kernel;

// KIT.rendering.paint.mip, rendering/paint.js. The native row stores
// one RGBA8 texel per u32, with red in the least significant byte.
fn rgba(word:u32)->kernel.Pixel {
    return kernel.Pixel{red:f64_from_u32(word&255),green:f64_from_u32(wrapping_shr(word,8)&255),
        blue:f64_from_u32(wrapping_shr(word,16)&255),alpha:f64_from_u32(wrapping_shr(word,24))};
}
fn byte(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn packed(p:kernel.Pixel)->u32 {
    return byte(p.red)|wrapping_shl(byte(p.green),8)|wrapping_shl(byte(p.blue),16)|wrapping_shl(byte(p.alpha),24);
}
fn block(pixels:List<u32>,width:u32,stride:u32,scale:u32,i:u32)->u32 {
    let x=rem_or(i,width,0);
    let y=quot_or(i,width,0);
    let origin=(y*stride+x)*scale;
    return packed(kernel.mipPixel(origin,stride,1,scale,fn(k)=>rgba(pixels.at_or(k,0))));
}

// The square on the left contains paint. Two half-size charts share the
// right strip. Every block must fit in exactly one chart. Derive each level
// from the untouched input so the normal and coverage round only once.
pub fn mip(pixels:List<u32>,side:u32,scale:u32)->Result<List<u32>,String> {
    let error="Invalid packed paint atlas or mip scale";
    if scale==0 || scale>quot_or(side,2,0) {return Err(error);}
    if rem_or(side,scale*2,1)!=0 {return Err(error);}
    let size=f64_from_u32(side);
    if size*size*1.5f64!=f64_from_u32(length(pixels)) {return Err(error);}
    if scale==1 {return Ok(pixels);}
    let stride=side+quot_or(side,2,0);
    let width=quot_or(stride,scale,0);
    let count=width*quot_or(side,scale,0);
    let empty:Buffer<u32>=Buffer.empty();
    let out=repeat_until(count,empty,fn(b)=>false,fn(i)=>fn(b)=>b.push(block(pixels,width,stride,scale,i)));
    return Ok(out.freeze());
}
