module Studio.GraphImageHistogramTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_adjust.ink" as adjust;
import "../src/graph_images_histogram.ink" as h;
import "../src/graph_images_blend.ink" as blend;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn auto(result:Result<h.AutoResult,String>)->h.AutoResult {
    let missing=h.Report{channel:"",percentiles:g.pair(0f64,0f64),bounds:None,count:0,flat:false};
    return result.fold(fn(q)=>q,fn(e)=>h.AutoResult{value:f.empty(),report:missing});
}
fn test_original_histogram_and_interpolated_percentiles()->Bool {
    let image=f.gray([-0.5f64,0f64,0.125f64,0.33f64,0.5f64,1f64,3f64]);
    let histogram=h.histogram(image,h.Options{..h.options(),bins:4});
    let expected=h.Histogram{channel:"luminance",range:adjust.unitRange(),counts:[2,1,1,1],count:7,below:1,above:1,
        min:Some(-0.5f64),max:Some(3f64),inRange:Some(adjust.unitRange())};
    let gray=f.gray([0.2f64,0.3f64,0.4f64,0.45f64,0.7f64]);
    let result=auto(h.autoLevels(gray,h.AutoOptions{..h.autoOptions(),percentiles:g.pair(0.125f64,0.875f64)}));
    return result.report.bounds==Some(g.pair(0.25f64,0.575f64)) && histogram==Ok(expected) &&
        f.near(result.value.raster.data,[0f64,0.05f64/0.325f64,0.15f64/0.325f64,0.2f64/0.325f64,1f64],1e-12f64);
}
fn test_visible_only_includes_hidden_rgb_on_request()->Bool {
    let data=[0f64,1f64,0f64,0f64,0.25f64,0.25f64,0.25f64,0.5f64,0.75f64,0.75f64,0.75f64,1f64];
    let image=f.lift(data,4,g.settings("color"));
    let result=auto(h.runAutoLevels(image,h.AutoOptions{..h.autoOptions(),channel:"r",percentiles:adjust.unitRange()}));
    let rgb=h.histogram(image,h.Options{..h.options(),channel:"all",bins:4});
    let all=h.runHistogram(image,h.Options{..h.options(),channel:"r",bins:4,includeTransparent:true});
    let count=all.fold(fn(out)=>out.value.count,fn(e)=>0);
    return result.report.count==2 && result.report.bounds==Some(g.pair(0.25f64,0.75f64)) && !result.report.flat &&
        rgb.fold(fn(info)=>info.count,fn(e)=>0)==6 && count==3 &&
        result.value.raster.data.take(4)==data.take(4);
}
fn test_empty_views_flat_bounds_and_out_of_range_only()->Bool {
    let hidden=f.lift([0.8f64,0.5f64,0.5f64,0f64],4,g.settings("color"));
    let absent=auto(h.autoLevels(hidden,h.autoOptions()));
    let flat=f.gray([0.4f64,0.4f64]);
    let same=auto(h.autoLevels(flat,h.autoOptions()));
    let previous=h.histogram(hidden,h.Options{..h.options(),bins:2});
    let outside=h.histogram(f.gray([-0.5f64,2f64]),h.Options{..h.options(),bins:2});
    return absent.report.bounds==None && absent.report.flat && absent.value==hidden && same.report.flat && same.value==flat &&
        previous.fold(fn(q)=>q.min==None && q.max==None && q.inRange==None && q.counts==[0,0],fn(e)=>false) &&
        outside.fold(fn(q)=>q.inRange==None && q.above==1 && q.below==1,fn(e)=>false);
}
fn test_signed_percentiles_sort_numerically_and_interpolate()->Bool {
    let input=f.gray([1f64,-5f64,2f64,-1f64,0f64]);
    let options=h.AutoOptions{..h.autoOptions(),percentiles:g.pair(0.125f64,0.875f64)};
    let result=auto(h.runAutoLevels(input,options));
    return result.report.bounds==Some(g.pair(-3f64,1.5f64)) && result.report.count==5 &&
        f.near(result.value.raster.data,[4f64/4.5f64,0f64,1f64,2f64/4.5f64,3f64/4.5f64],1e-12f64);
}
fn test_original_histogram_remap_shift_scan_and_band()->Bool {
    let image=f.gray([0f64,0.25f64,0.5f64,0.75f64,1f64]);
    let range=h.Adjustment{..h.adjustment(),mode:"range",position:0.6f64,span:0.4f64};
    let shift=h.Adjustment{..h.adjustment(),mode:"shift",offset:0.25f64};
    let scan=h.Adjustment{..h.adjustment(),mode:"scan",softness:0.5f64};
    let band=h.Adjustment{..h.adjustment(),mode:"select",span:0.25f64,softness:0.25f64};
    let remapped=f.image(h.histogramAdjust(image,range));
    let forward=f.image(h.histogramAdjust(image,shift));
    let backwards=f.value(h.runHistogramAdjust(image,h.Adjustment{..shift,offset:-0.25f64}));
    let scanned=f.value(h.runHistogramAdjust(image,scan));
    let selected=f.image(h.histogramAdjust(image,band));
    let invalid=h.histogramAdjust(image,h.Adjustment{..h.adjustment(),mode:"unsupported"});
    return invalid==Err("Unknown material histogram adjustment unsupported") &&
        f.near(remapped.raster.data,[0.4f64,0.5f64,0.6f64,0.7f64,0.8f64],1e-12f64) &&
        forward.raster.data==[0.25f64,0.5f64,0.75f64,0f64,0.25f64] && backwards.raster.data==[0.75f64,0f64,0.25f64,0.5f64,0.75f64] &&
        scanned.raster.data==[0f64,0.5f64,1f64,1f64,1f64] && selected.raster.data==[0f64,0.5f64,1f64,0.5f64,0f64];
}
fn test_original_equalization_preserves_outliers_and_flat_histogram()->Bool {
    let image=f.gray([0.2f64,0.2f64,0.5f64,0.8f64,2f64]);
    let flat=f.gray([0.21f64,0.22f64]);
    let o=h.Adjustment{..h.adjustment(),bins:4};
    let equal=f.image(h.histogramAdjust(image,o));
    return equal.raster.data==[0f64,0f64,0.25f64,1f64,2f64] && h.histogramAdjust(flat,o)==Ok(flat) &&
        f.failed(h.histogramAdjust(image,h.Adjustment{..o,span:0f64}));
}
fn test_original_threshold_reusable_coverage_mask()->Bool {
    let image=f.lift([0.25f64,0f64,0f64,0.5f64,0.5f64,0f64,0f64,1f64,1f64,0f64,0f64,0f64],4,g.settings("color"));
    let result=f.image(h.threshold(image,h.Threshold{..h.thresholdOptions(),channel:"r",softness:0.5f64}));
    let controls=h.Mask{..h.mask(),invert:true,useAlpha:false};
    let inverse=f.value(h.runThreshold(image,h.Threshold{..h.thresholdOptions(),channel:"r",mask:controls}));
    return result.descriptor.intent=="mask" && result.raster.data==[0.25f64,1f64,0f64] &&
        inverse.raster.data==[1f64,0f64,0f64] && result.raster.pivot==image.raster.pivot;
}
fn test_original_exposure_histogram_threshold_and_blend_chain()->Bool {
    let s=g.Settings{..g.settings("color"),layout:Some("rgba"),colorSpace:Some("srgb-linear"),precision:Some("float32")};
    let image=f.image(g.uniform([1.5f64,0.25f64,0.1f64,0.75f64],2,1,s));
    let graded=f.value(adjust.runExposure(image,1f64,adjust.output()));
    let bins=h.runHistogram(graded,h.Options{..h.options(),channel:"r"});
    let above=bins.fold(fn(b)=>b.value.above,fn(e)=>0);
    let selected=f.value(h.runThreshold(graded,h.Threshold{..h.thresholdOptions(),channel:"r",level:2f64}));
    let coat=f.value(blend.runBlend(image,graded,blend.Options{..blend.options(),mask:Some(selected)}));
    return above==2 && g.valid(coat,Some("color")) && selected.raster.data==[0.75f64,0.75f64] && g.valid(selected,Some("mask"));
}
fn test_invalid_histogram_selectors_percentiles_and_bin_limits()->Bool {
    let image=f.gray([0f64,1f64]);
    let bad=h.Options{..h.options(),channel:"r"};
    let empty=h.AutoOptions{..h.autoOptions(),percentiles:g.pair(0.5f64,0.5f64)};
    let invalid=h.Threshold{..h.thresholdOptions(),channel:"all"};
    return h.histogram(image,bad)==Err("Material correction channel does not match the image") &&
        h.histogram(image,h.Options{..h.options(),bins:4096}).fold(fn(info)=>length(info.counts)==4096,fn(e)=>false) &&
        h.runHistogram(image,h.Options{..h.options(),bins:4097}).fold(fn(v)=>false,fn(e)=>true) &&
        h.autoLevels(image,empty)==Err("Auto levels needs increasing percentiles from 0 to 1") &&
        f.failed(h.threshold(image,invalid)) && f.failed(h.threshold(image,h.Threshold{..h.thresholdOptions(),level:m.nan()}));
}
