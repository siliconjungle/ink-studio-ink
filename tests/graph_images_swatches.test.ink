module Studio.GraphImageSwatchTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_adjust.ink" as adjust;
import "../src/graph_images_histogram.ink" as h;
import "../src/graph_images_swatches.ink" as s;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn rgba()->g.Image {
    return f.lift([0.25f64,0f64,0f64,0.5f64,0.5f64,0f64,0f64,1f64,1f64,0f64,0f64,0f64],4,g.settings("color"));
}
fn p3()->g.Image {
    let data=[0.2f64,0.55f64,0.9f64,0.8f64,0.24f64,0.2f64,0.6f64,0.5f64,0.1f64,0.7f64,0.8f64,1f64];
    return f.lift(data,4,g.Settings{..g.settings("color"),colorSpace:Some("display-p3-linear")});
}
fn exact()->s.Match {return s.Match{metric:"rgb",tolerance:0f64,softness:0f64};}
fn test_original_exact_selection_weights_by_alpha_and_replaces_half()->Bool {
    let red=s.rgb(0.25f64,0f64,0f64);
    let source=rgba();
    let rgb=f.image(s.colorSelect(source,red,exact(),h.mask()));
    let perceptual=f.value(s.runColorSelect(source,red,s.Match{..exact(),metric:"perceptual"},h.mask()));
    let replaced=f.image(s.colorReplace(source,red,s.Swatch.Hex("#0000ff"),exact(),0.5f64,adjust.output()));
    return rgb.raster.data==[0.5f64,0f64,0f64] && perceptual==rgb &&
        replaced.raster.data==[0.125f64,0f64,0.5f64,0.5f64,0.5f64,0f64,0f64,1f64,1f64,0f64,0f64,0f64] &&
        replaced.descriptor==source.descriptor && rgb.raster.pivot==source.raster.pivot;
}
fn test_original_posterize_half_steps_and_palette_coverage()->Bool {
    let source=f.gray([-0.3f64,0.24f64,0.25f64,0.74f64,0.75f64,2f64]);
    let steps=f.image(s.posterize(source,s.Posterize{..s.posterOptions(),steps:3}));
    let palette=[s.rgb(0f64,0f64,0f64),s.rgb(1f64,1f64,1f64)];
    let chosen=f.value(s.runPosterize(rgba(),s.Posterize{..s.posterOptions(),palette:Some(palette)}));
    return steps.raster.data==[0f64,0f64,0.5f64,0.5f64,1f64,1f64] && chosen.raster.data.at_or(3,0f64)==0.5f64 &&
        chosen.raster.data==[0f64,0f64,0f64,0.5f64,0f64,0f64,0f64,1f64,1f64,0f64,0f64,0f64];
}
fn test_original_display_p3_swatch_metrics()->Bool {
    let source=p3();
    let rgb=s.Match{metric:"rgb",tolerance:0.02f64,softness:0.5f64};
    let swatch:s.Swatch=s.Swatch.Hex("#0099cc");
    let native=f.image(s.colorSelect(source,swatch,rgb,h.mask()));
    let lab=f.image(s.colorSelect(source,swatch,s.Match{..rgb,metric:"perceptual"},h.mask()));
    let chroma=f.image(s.colorSelect(source,swatch,s.Match{..rgb,metric:"chroma"},h.mask()));
    return f.near(native.raster.data,[0.06634485281355458f64,0.3317596897140904f64,0.04609605464336397f64],1e-12f64) &&
        f.near(lab.raster.data,[0.673137248739864f64,0.44262880843407343f64,0.7384003506064276f64],1e-12f64) &&
        f.near(chroma.raster.data,[0.8f64,0.44291397296252544f64,0.9687177216748021f64],1e-12f64);
}
fn test_mixed_hex_and_packed_palette_converts_from_srgb()->Bool {
    let list:List<s.Swatch>=[s.Swatch.Hex("#00cccc"),s.Swatch.Packed(3364266),s.Swatch.Hex("#336699")];
    let chosen=f.image(s.posterize(p3(),s.Posterize{..s.posterOptions(),palette:Some(list)}));
    let expected=[0.10720231697682232f64,0.5837837740977266f64,0.5935123794063555f64,0.8f64,
        0.04335527004984023f64,0.08892517956289263f64,0.3731510032952465f64,0.5f64,
        0.10720231697682232f64,0.5837837740977266f64,0.5935123794063555f64,1f64];
    return f.near(chosen.raster.data,expected,1e-12f64) && chosen.descriptor.colorSpace=="display-p3-linear";
}
fn test_swatch_no_match_keeps_unmodified_input_and_denies_bad_color()->Bool {
    let source=rgba();
    let red=s.rgb(0.25f64,0f64,0f64);
    let blue:s.Swatch=s.Swatch.Packed(255);
    let untouched=f.value(s.runColorReplace(source,blue,red,exact(),1f64,adjust.output()));
    let bad=s.Match{..exact(),metric:"other"};
    return untouched==source && f.failed(s.colorSelect(source,red,bad,h.mask())) &&
        f.failed(s.colorReplace(source,red,blue,exact(),-1f64,adjust.output())) &&
        f.failed(s.colorSelect(source,s.Swatch.Packed(16777216),exact(),h.mask())) &&
        f.failed(s.colorSelect(source,s.Swatch.Hex("#fffffg"),exact(),h.mask())) &&
        f.failed(s.colorSelect(source,s.rgb(0f64,0f64,m.nan()),exact(),h.mask()));
}
fn test_posterize_rejects_empty_palette_and_invalid_step_counts()->Bool {
    let source=rgba();
    let options=s.posterOptions();
    let large=buffer_fill(257,s.rgb(0f64,0f64,0f64)).freeze();
    return f.failed(s.posterize(source,s.Posterize{..options,palette:Some([])})) &&
        f.failed(s.posterize(source,s.Posterize{..options,palette:Some(large)})) &&
        f.failed(s.posterize(source,s.Posterize{..options,steps:1})) && f.failed(s.posterize(source,s.Posterize{..options,steps:65537})) &&
        g.valid(f.image(s.posterize(source,s.Posterize{..options,steps:65536})),Some("color"));
}
