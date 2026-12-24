module Studio.RenderRanksTests;
import "../src/render_ranks.ink" as render;
import "../src/portcolor_noise.ink" as noise;

// Slate Crossing scene.js:101, color-stages.js:104, pixel-look.js:439.
// Project the reference by loading kit/p00-procedural.js and ko-grow.js
// into KIT, then kit/p73-blue-noise.js with KIT.procedural.materials = {}.
// Array.from(KIT.procedural.materials.blueNoise({seed:5412}).ranks)
// is row-major, with rank zero at the first dot, not the first texel.
fn test_original_ranks_on_eight_by_eight_tile()->Bool {
    let tile=noise.tile(8,8,1.4f64,0.13f64,128,5412,105000000);
    return tile.ranks==[23,5,12,31,42,21,28,63,33,52,46,60,1,51,7,41,
        2,19,27,9,24,35,56,14,61,36,54,40,47,17,29,43,
        25,16,3,13,62,4,50,10,39,49,57,32,26,38,20,58,
        30,8,22,45,6,53,34,0,44,55,37,18,59,11,48,15];
}
fn test_empty_palette_has_no_tile()->Bool {return length(render.paletteTail([],5412))==0;}

// The full 32x32 grow exceeds the per-test interpreter budget. Run with
// ink run tests/render_ranks.test.ink slatePermutation ARGS --evaluation-budget 10000000000
// using [] as ARGS. Rebirth's compiled asset test also checks every rank.
fn slatePermutation()->Bool {
    let values=render.ranks(5412);
    if length(values)!=1024 {return false;}
    var seen:Buffer<Bool>=buffer_fill(1024,false);
    var valid:Bool=true;
    for value in values {
        if seen.at_or(value,true) {valid=false;}
        else {seen=seen.set(value,true);}
        // The original Float32Array stores exact odd multiples of 1/2048.
        let tap=f32_from_f64(noise.threshold(f64_from_u32(value),32f64,32f64));
        if f64_from_f32(tap)*2048f64!=2f64*f64_from_u32(value)+1f64 {valid=false;}
    }
    return valid;
}

fn test_sample_floors_before_toroidal_wrap()->Bool {
    return noise.pixel(-0.125f64,-0.5f64,32f64,32f64)==1023f64 &&
        noise.pixel(32f64,-32f64,32f64,32f64)==0f64 &&
        noise.pixel(-33f64,33.2f64,32f64,32f64)==63f64;
}
