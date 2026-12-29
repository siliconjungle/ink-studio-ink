module Studio.GraphImageAdjustTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_adjust.ink" as a;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn test_original_levels_contrast_exposure_invert_on_signed_data()->Bool {
    let scalar=f.lift([-0.25f64,0.25f64,0.5f64,0.75f64,1.5f64],1,g.settings("data"));
    let o=a.Levels{..a.levelOptions(),inputRange:g.pair(0.25f64,0.75f64),outputRange:g.pair(-1f64,3f64),gamma:2f64};
    let levels=f.image(a.levels(scalar,o));
    let contrast=f.image(a.contrast(scalar,2f64,0.25f64,a.output()));
    let exposure=f.image(a.exposure(scalar,1f64,a.output()));
    let invert=f.image(a.invert(scalar,0.5f64,a.output()));
    return f.near(levels.raster.data,[-1f64,-1f64,4f64*sqrt(0.5f64)-1f64,3f64,3f64],1e-12f64) &&
        contrast.raster.data==[-0.75f64,0.25f64,0.75f64,1.25f64,2.75f64] &&
        exposure.raster.data==[-0.5f64,0.5f64,1f64,1.5f64,3f64] &&
        invert.raster.data==[1.25f64,0.75f64,0.5f64,0.25f64,-0.5f64];
}
fn test_original_bounded_contrast_and_nonlinear_exposure()->Bool {
    let nonlinear=f.lift([0.5f64,0.5f64,0.5f64],3,g.settings("color"));
    let brighter=f.value(a.runExposure(nonlinear,1f64,a.output()));
    let bounded=f.lift([45000f64,25000f64,100f64],3,g.Settings{..g.settings("color"),precision:Some("unorm16")});
    let grade=f.value(a.runContrast(bounded,2f64,0.4f64,a.output()));
    let strict=a.Output{..a.output(),outOfRange:"error"};
    return grade.raster.data==[63786f64,23786f64,0f64] && grade.descriptor.precision=="unorm16" &&
        f.near(brighter.raster.data,buffer_fill(3,0.6858361190643691f64).freeze(),1e-12f64) &&
        f.failed(a.contrast(bounded,2f64,0.5f64,strict));
}
fn test_original_associated_hdr_noop_precision_and_hidden_data()->Bool {
    let s=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear"),alpha:Some("premultiplied"),
        pixelPitchMm:Some(g.pair(0.25f64,0.5f64)),materialSeed:Some(12f64)};
    let image=f.lift([2f64,-0.125f64,0.25f64,0.5f64,0f64,0f64,0f64,0f64],4,s);
    let exposed=f.image(a.exposure(image,1f64,a.output()));
    let encoded=f.image(a.exposure(image,0f64,a.Output{..a.output(),precision:Some("unorm16")}));
    let hidden=f.lift([0.7f64,0.1f64,0.2f64,0f64],4,g.settings("color"));
    return encoded.raster.data==[32768f64,0f64,16384f64,32768f64,0f64,0f64,0f64,0f64] &&
        exposed.raster.data==[4f64,-0.25f64,0.5f64,0.5f64,0f64,0f64,0f64,0f64] &&
        exposed.descriptor==image.descriptor && exposed.raster.pivot==image.raster.pivot &&
        g.valid(encoded,None) && f.value(a.runInvert(hidden,0.5f64,a.output()))==hidden;
}
fn test_invalid_manual_levels_and_extreme_operators()->Bool {
    let image=f.gray([0f64,0.5f64,1f64]);
    let flat=a.Levels{..a.levelOptions(),inputRange:g.pair(1f64,1f64)};
    let reversed=a.Levels{..a.levelOptions(),outputRange:g.pair(1f64,0f64)};
    let illegal=a.Output{..a.output(),outOfRange:"preserve"};
    return f.value(a.runLevels(image,reversed)).raster.data==[1f64,0.5f64,0f64] &&
        a.levels(image,flat)==Err("Material levels need finite input and output ranges and positive gamma") &&
        f.failed(a.levels(image,a.Levels{..a.levelOptions(),gamma:f64_from_bits(1)})) &&
        f.failed(a.exposure(image,1024f64,a.output())) && f.failed(a.contrast(image,-1f64,0f64,a.output())) &&
        f.failed(a.invert(image,m.nan(),a.output())) && a.exposure(image,0f64,illegal)==Err("Unknown material correction range policy");
}
fn test_original_hsl_hsv_keep_coverage_and_rotate_display_hue()->Bool {
    let red=f.lift([1f64,0f64,0f64,0.6f64],4,g.settings("color"));
    let green=f.image(a.hsl(red,a.Hue{..a.hue(),degrees:120f64}));
    let desaturated=f.value(a.runHsl(red,a.Hue{..a.hue(),saturation:0f64}));
    let lighter=f.image(a.hsl(red,a.Hue{..a.hue(),lightness:0.25f64}));
    let blue=f.image(a.hsv(red,a.Hue{..a.hue(),degrees:-120f64,valueFactor:0.5f64}));
    return green.raster.data==[0f64,1f64,0f64,0.6f64] && desaturated.raster.data==[0.5f64,0.5f64,0.5f64,0.6f64] &&
        lighter.raster.data==[1f64,0.5f64,0.5f64,0.6f64] && blue.raster.data==[0f64,0f64,0.5f64,0.6f64];
}
fn test_original_display_p3_hue_needs_explicit_input_clamp()->Bool {
    let wide=f.lift([2f64,0f64,0f64],3,g.Settings{..g.settings("color"),colorSpace:Some("display-p3-linear")});
    let shift=a.Hue{..a.hue(),degrees:120f64};
    let clipped=f.value(a.runHsv(wide,a.Hue{..shift,inputRange:"clamp"}));
    return clipped.descriptor.colorSpace=="display-p3-linear" && f.near(clipped.raster.data,[0f64,1f64,0f64],1e-12f64) &&
        f.failed(a.hsv(wide,shift)) && a.hsv(wide,a.hue())==Ok(wide) &&
        a.hsl(f.gray([0f64]),a.hue())==Err("Material correction needs a typed color image") &&
        f.failed(a.hsl(wide,a.Hue{..shift,saturation:-1f64}));
}
fn test_scalar_and_color_node_validation()->Bool {
    let image=f.normal([0f64,0f64,1f64]);
    let color=f.bytes(3,[127f64,0f64,255f64]);
    return a.runExposure(image,0f64,a.output())==Err("Material correction needs a typed color image or scalar plane") &&
        a.runLevels(color,a.Levels{..a.levelOptions(),gamma:0f64})==Err("Material levels need finite input and output ranges and positive gamma") &&
        a.runHsl(color,a.Hue{..a.hue(),lightness:2f64})==Err("Invalid HSL or HSV adjustment") &&
        a.runHsv(color,a.Hue{..a.hue(),valueFactor:-0.1f64})==Err("Invalid HSL or HSV adjustment") &&
        a.runContrast(color,m.infinity(),0f64,a.output())==Err("Material contrast needs a nonnegative factor and finite pivot") &&
        a.runInvert(color,m.infinity(),a.output())==Err("Material inversion needs a finite pivot");
}
