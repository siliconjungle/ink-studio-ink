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
    // Local lower-left and the three displaced taps of a 641x359
    // quadrant. The original uses the first tap in every pane.
    if values.at_or(0,0)!=493 || values.at_or(1,0)!=593 ||
        values.at_or(224,0)!=819 || values.at_or(225,0)!=25 {return false;}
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

// Rebirth tests/rebirth-display-reference.mjs executes p73 with a
// negative seed and a rectangular, odd-width torus.
fn test_blue_noise_signed_seed_and_work()->Bool {
    let result=noise.blueNoise(5,4,1.4f64,0.13f64,40,-7f64,105000000);
    return result.fold(fn(t)=>t.converged && t.swaps==1 && t.comparisons==1280 &&
        t.ranks==[16,13,18,15,3,10,2,4,9,6,19,14,12,17,1,5,7,0,8,11],fn(e)=>false);
}
fn test_blue_noise_rejects_invalid_options_before_allocating()->Bool {
    let message="Blue-noise ranks need a bounded periodic grid, Gaussian width and seed";
    return noise.blueNoise(97,32,1.4f64,0.13f64,0,0f64,105000000)==Err(message) &&
        noise.blueNoise(4,4,1.4f64,0.13f64,0,0.5f64,105000000)==Err(message) &&
        noise.blueNoise(4,4,1.4f64,0.13f64,0,0f64,1)==Err("Blue-noise ranks exceed their work budget");
}

// p73-blue-noise.js ee23e527e767bd90a47edc8a817c6774dbfd7a83,
// sampled directly on the returned tile, before PixelLook's Float32 cast.
fn test_rectangular_blue_noise_samples()->Bool {
    let t=noise.tile(5,4,1.4f64,0.13f64,40,4294967289,105000000);
    let bound=9007199254740991f64;
    return t.width==5 && t.height==4 &&
        noise.sample(t,0f64,0f64)==Ok(0.825f64) &&
        noise.sample(t,-0.125f64,-0.99f64)==Ok(0.575f64) &&
        noise.sample(t,5.9f64,4.7f64)==Ok(0.825f64) &&
        noise.sample(t,-6f64,6.77f64)==Ok(0.075f64) &&
        noise.sample(t,bound,-bound)==Ok(0.125f64);
}
fn test_blue_noise_coordinate_limits()->Bool {
    let t=noise.tile(4,4,1.4f64,0.13f64,0,0,105000000);
    let issue="Blue-noise coordinates must be finite";
    return noise.sample(t,9007199254740992f64,0f64)==Err(issue) &&
        noise.sample(t,0f64,f64_from_bits(9218868437227405312))==Err(issue) &&
        noise.sample(t,f64_from_bits(9221120237041090560),0f64)==Err(issue) &&
        noise.sample(noise.tile(4,4,1.4f64,0.13f64,0,0,1),0f64,0f64)==Err("Invalid blue-noise tile");
}
fn test_minimum_work_still_produces_a_sampleable_tile()->Bool {
    let t=noise.tile(5,5,0.35f64,0.13f64,50,5412,1197);
    return t.comparisons==1197 && t.swaps==0 && !t.converged &&
        t.ranks==[0,19,5,16,11,2,13,24,1,21,18,6,12,14,9,10,22,3,20,4,15,7,17,8,23] &&
        noise.sample(t,5.9f64,4.7f64)==Ok(0.62f64);
}
