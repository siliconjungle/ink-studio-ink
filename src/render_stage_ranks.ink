module Studio.RenderStageRanks;

import "portcolor_noise.ink" as noise;
import "render_shadow_art.ink" as art;

// pixel-look.js prepares one threshold texture from materials.blueNoise.
// A caller can retain this immutable upload across look-input snapshots.
// Supplying no tiles builds the native p73 pattern on first preparation.
record Tile {seed:f64,thresholds:List<f32>,}
fn convert(seed:f64,ranks:List<u32>)->Tile {
    let cells=ranks.map(fn(rank)=>f32_from_f64(noise.threshold(f64_from_u32(rank),32f64,32f64)));
    return Tile{seed:seed,thresholds:cells};
}
pub fn generate(seed:f64)->Result<Tile,String> {
    let data=noise.blueNoise(32,32,1.4f64,0.13f64,2048,seed,105000000)?;
    return Ok(convert(seed,data.ranks));
}
// An offline rank bank carries integers, never sampled / rotated taps.
// Validate the full permutation once before attaching it to a scene.
pub fn restore(seed:f64,ranks:List<u32>)->Result<Tile,String> {
    if !art.safe(seed) || length(ranks)!=1024 {return Err("Expected a seed and a complete 32 by 32 tile");}
    var used:Buffer<Bool>=buffer_fill(1024,false);
    var valid:Bool=true;
    for rank in ranks {
        let duplicate=used.at_or(rank,true);
        if duplicate {valid=false;} else {used=used.set(rank,true);}
    }
    if !valid {return Err("Invalid or repeated blue-noise rank");}
    return Ok(convert(seed,ranks));
}
pub fn acquire(tiles:List<Tile>,seed:f64)->Result<Tile,String> {
    if !art.safe(seed) {return Err("Expected an integer dither seed");}
    var found:Option<Tile>=None;
    for tile in tiles {if tile.seed==seed {found=Some(tile);}}
    return match found {
        Some(tile)=>if length(tile.thresholds)==1024 {Ok(tile)} else {Err("Incomplete dither tile")},
        None=>generate(seed),
    };
}
