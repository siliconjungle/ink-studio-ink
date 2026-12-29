module Studio.PaletteStatsTests;
import "../src/portcolor_palette_stats.ink" as p;
import "../src/portcolor_palette_raster.ink" as r;
fn fixture()->r.Image {
    return r.raster(5,1,[0,0,128,255,255,255,0,255,255,0,0,255,123,125,122,128,0,255,0,0]);
}
fn test_visible_bins_and_tonal_families()->Bool {
    let report=p.distributions(fixture(),p.Settings{..p.defaults(),bins:8});
    let blue=p.Family{family:"blue",swatch:"#000080",pixels:1,share:1f64};
    let yellow=p.Family{family:"yellow",swatch:"#ffff00",pixels:1,share:1f64};
    return report.map(fn(row)=>length(row.brightness))==Ok(8) &&
        report.map(fn(row)=>row.brightness.map(fn(b)=>b.pixels))==Ok([0,0,1,0,1,1,0,1]) &&
        report.map(fn(row)=>row.saturation.map(fn(b)=>b.pixels))==Ok([1,0,0,0,0,0,0,3]) &&
        report.map(fn(row)=>row.hue.map(fn(b)=>b.pixels))==Ok([1,0,1,0,0,0,0,0,1,0,0,0,1]) &&
        report.map(fn(row)=>row.tones.shadows.families)==Ok([blue]) &&
        report.map(fn(row)=>row.tones.highlights.families)==Ok([yellow]) &&
        report.map(fn(row)=>row.tones.midtones.pixels)==Ok(2) && report.map(fn(row)=>row.tones.midtones.swatches)==Ok(2) &&
        report.map(fn(row)=>row.tones.accents.pixels)==Ok(3);
}
fn test_resolution_and_separate_alpha_deltas()->Bool {
    let reference=r.raster(1,1,[255,255,255]);
    let studio=r.Image{..r.raster(3,1,[255,0,0,255,0,0,0,255,0]),alpha:Some([255,255,0])};
    let report=p.compareDistributions(reference,studio,p.defaults());
    let red=p.HueDelta{family:"red",referenceShare:0f64,studioShare:1f64,change:1f64};
    return report.map(fn(row)=>row.differences.tones.highlights)==Ok(-1f64) &&
        report.map(fn(row)=>row.differences.tones.midtones)==Ok(1f64) &&
        report.map(fn(row)=>row.differences.tones.accents)==Ok(1f64) &&
        report.map(fn(row)=>row.reference.alpha.included)==Ok(1) && report.map(fn(row)=>row.studio.alpha.included)==Ok(2) &&
        report.map(fn(row)=>row.differences.hue.filter(fn(f)=>f.family=="red"))==Ok([red]) &&
        report.map(fn(row)=>foldl(row.differences.brightness,0f64,fn(b)=>fn(v)=>v+b.change))==Ok(0f64) &&
        report.map(fn(row)=>foldl(row.differences.saturation,0f64,fn(b)=>fn(v)=>v+b.change))==Ok(0f64) &&
        report.map(fn(row)=>foldl(row.differences.hue,0f64,fn(b)=>fn(v)=>v+b.change))==Ok(0f64);
}
fn test_indexed_merged_histogram()->Bool {
    let input=r.indexed(6,1,[255,0,0,255,0,0,5,35,159,255,255,255,0,0,0],[2,1,1,0,2],[255,255,255,255,0]);
    let rgba=r.raster(6,1,[255,0,0,255,255,0,0,255,255,0,0,255,5,35,159,255,0,0,0,0,0,0,0,0]);
    let report=p.distributions(input,p.defaults());
    let red=p.Family{family:"red",swatch:"#e45d62",pixels:3,share:0.75f64};
    return report.map(fn(row)=>row.sourceSwatches)==Ok(2) &&
        report.map(fn(row)=>row.alpha.included)==Ok(4) && report.map(fn(row)=>row.hue.filter(fn(f)=>f.family=="red"))==Ok([red]) &&
        report==p.distributions(rgba,p.defaults());
}
fn test_empty_bins_and_inclusion_modes()->Bool {
    let clear=r.raster(1,1,[255,0,0,0]);
    let empty=p.distributions(clear,p.Settings{..p.defaults(),bins:2});
    let all=p.distributions(fixture(),p.Settings{..p.defaults(),alpha:"all"});
    let opaque=p.distributions(fixture(),p.Settings{..p.defaults(),alpha:"opaque"});
    return empty.map(fn(row)=>row.tones.accents.share)==Ok(0f64) &&
        empty.map(fn(row)=>row.tones.shadows.families)==Ok([]) &&
        empty.map(fn(row)=>row.brightness.map(fn(x)=>x.range))==Ok([[0f64,0.5f64],[0.5f64,1f64]]) &&
        empty.map(fn(row)=>row.saturation.map(fn(x)=>x.share))==Ok([0f64,0f64]) &&
        all.map(fn(row)=>row.tones.accents.pixels)==Ok(4) && opaque.map(fn(row)=>row.alpha.included)==Ok(3);
}
fn test_tone_peak_is_most_frequent_then_lowest_rgb()->Bool {
    let input=r.indexed(9,1,[255,0,0,254,0,0,253,0,0,0,255,0],[3,3,1,2],[]);
    let report=p.distributions(input,p.Settings{..p.defaults(),bins:32,shadow:0f64,highlight:1f64});
    let neutral=p.distributions(input,p.Settings{..p.defaults(),neutralChroma:1f64});
    return report.map(fn(row)=>row.tones.accents.families.map(fn(f)=>f.swatch))==Ok(["#fe0000","#00ff00"]) &&
        report.map(fn(row)=>row.tones.accents.families.map(fn(f)=>f.pixels))==Ok([7,2]) &&
        report.map(fn(row)=>row.tones.midtones.swatches)==Ok(4) &&
        report.map(fn(row)=>length(row.brightness))==Ok(32) &&
        neutral.map(fn(row)=>row.tones.accents.pixels)==Ok(0);
}
fn test_thresholds_and_bin_limits()->Bool {
    let invalid="Use 2–32 bins, an alpha mode, and valid distribution thresholds with shadow below highlight";
    let nonfinite=f64_from_bits(0x7ff8000000000000);
    return p.distributions(fixture(),p.Settings{..p.defaults(),shadow:0.8f64,highlight:0.2f64})==Err(invalid) &&
        p.distributions(fixture(),p.Settings{..p.defaults(),shadow:0.75f64})==Err(invalid) &&
        p.distributions(fixture(),p.Settings{..p.defaults(),bins:1})==Err(invalid) &&
        p.distributions(fixture(),p.Settings{..p.defaults(),bins:33})==Err(invalid) &&
        p.distributions(fixture(),p.Settings{..p.defaults(),accentChroma:nonfinite})==Err(invalid) &&
        p.compareDistributions(fixture(),fixture(),p.Settings{..p.defaults(),alpha:"hidden"})==Err(invalid) &&
        p.compareDistributions(fixture(),r.raster(1,1,[0,0,256]),p.defaults())==Err("Reference sample exceeds its maximum");
}
