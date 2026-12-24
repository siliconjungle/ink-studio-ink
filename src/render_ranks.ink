module Studio.RenderRanks;
import "portcolor_noise.ink" as noise;

// pixel-look.js requests blueNoise({seed}). Studio's p73 kernel hashes
// "void-and-cluster" before seeding the grow dice. Keep its stock 32x32
// preset and row order. The palette shader applies the half-rank offset, so
// no threshold conversion or byte rounding here.
pub fn ranks(seed:u32)->List<u32> {
    return noise.ranks(seed);
}

// renderStagePalette reads packed swatches first and a row-major 32x32
// rank tile immediately after them. The caller chooses the starting word.
pub fn paletteTail(colors:List<u32>,seed:u32)->List<u32> {
    if length(colors)==0 {return [];}
    return colors.concat(ranks(seed));
}
