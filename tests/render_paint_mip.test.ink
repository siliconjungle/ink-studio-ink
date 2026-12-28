module Studio.RenderPaintMipTests;

import "../src/render_paint_mip.ink" as paint;
import "../src/portlens_render.ink" as kernel;

// Fixture source ee23e527e767bd90a47edc8a817c6774dbfd7a83,
// src/rendering/paint.js. Write texel() into a 3*side/2 by side RGBA8
// image, call mip(bytes,side,scale) once, read output as little-endian
// words. Only the first red byte in the 8-square fixture is overridden.
fn texel(x:u32,y:u32,side:u32)->u32 {
    let a=x*17+y*37+x*y*3+x*x*3+11;
    let d=73+y*5;
    let red=if x==0 && y==0 && side==8 {15} else {a&255};
    return red | wrapping_shl((a+d)&255,8) | wrapping_shl((a+2*d)&255,16) | wrapping_shl((a+3*d)&255,24);
}
fn source(side:u32)->List<u32> {
    let stride=side+quot_or(side,2,0);
    let blank:Buffer<u32>=buffer_fill(side*stride,0);
    return blank.freeze().map_indexed(fn(i)=>fn(v)=>texel(rem_or(i,stride,0),quot_or(i,stride,0),side));
}
fn level(pixels:List<u32>,side:u32,scale:u32)->List<u32> {
    return paint.mip(pixels,side,scale).fold(fn(words)=>words,fn(error)=>[]);
}
fn test_half_including_both_material_charts()->Bool {
    let p=source(8);
    return p.take(4)==[0xe69d540f,0xfab1681f,0x14cb8239,0x34eba259] && level(p,8,2)==[
        0x8bbf7429,0x4276ab5f,0x9145baae,0xb8ac6155,0x776ba094,0x4e82776b,
        0x7660cb75,0xb9634eb8,0x54be6953,0x87719c86,0x527c6751,0x755f4a74,
        0xa18162c2,0x70907151,0x97779878,0x56b657b7,0xad4dae8e,0x5c7c9d7d,
        0x4ca2794f,0xa73d946a,0x5ab0479d,0xa57b9268,0x889e758b,0x83997086];
}
fn test_quarter_uses_original_red_samples_once()->Bool {
    let p=source(8);
    let direct=level(p,8,4);
    let twice=level(level(p,8,2),4,2);
    return direct==[0x7f7e8e6e,0x89888877,0x63727271,0x817c7873,0x7b96728d,0x85808c87] &&
        twice==[0x7f7e8e6d,0x89888877,0x63727271,0x817c7873,0x7b96728d,0x85808c87] && direct!=twice;
}
fn test_non_power_of_two_scale_and_identity()->Bool {
    let p=source(6);
    return level(p,6,1)==p && level(p,6,3)==[0x6c909749,0x806a8e96,0x9098836d,0x9f7b73a5,0x788d8661,0x6b80788d];
}
fn rejects(p:List<u32>,side:u32,scale:u32)->Bool {
    return paint.mip(p,side,scale).fold(fn(words)=>false,fn(e)=>e=="Invalid packed paint atlas or mip scale");
}
fn test_bad_extent_scale_and_truncated_texels()->Bool {
    let p=source(6);
    return rejects([],0,1) && rejects(p,6,0) && rejects(p,6,2) && rejects(p,6,6) &&
        rejects(p,6,4294967295) && rejects(p,4294967294,1) && rejects(p.drop(1),6,1);
}
fn test_byte_offsets_and_rounding_ties_still_work()->Bool {
    let samples=[0f64,1f64,2f64,255f64,1f64,2f64,2f64,255f64,90f64,80f64,70f64,60f64];
    return kernel.mip(samples.concat(samples),12,2,[0])==[1f64,2f64,2f64,255f64];
}
