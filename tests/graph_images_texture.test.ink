module Studio.GraphImageTextureTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_texture.ink" as a;
import "../src/portimages_core.ink" as k;
import "graph_images_fixtures.ink" as f;

fn cleaned(result:Result<a.Cleaned,String>)->a.Cleaned {
    return result.fold(fn(v)=>v,fn(e)=>a.Cleaned{value:f.empty(),repaired:f.empty()});
}
fn rgba()->g.Image {
    return f.bytes(4,[255f64,0f64,0f64,0f64,10f64,20f64,30f64,255f64,0f64,0f64,255f64,255f64]);
}
fn height(data:List<f64>)->g.Image {return f.height(data,"art-px");}
fn test_original_signed_slope_trails_and_stopped_paths()->Bool {
    let source=height([0f64,2f64,4f64,6f64,10f64,16f64,24f64]);
    let ramp=height([0f64,1f64,2f64,3f64,4f64,5f64,6f64]);
    let options=a.Slope{..a.slopeOptions(),distance:2f64,samples:3,filter:"nearest"};
    let average=f.image(a.slopeBlur(source,ramp,options));
    let lo=f.image(a.slopeBlur(source,ramp,a.Slope{..options,mode:"min"}));
    let hi=f.image(a.slopeBlur(source,ramp,a.Slope{..options,mode:"max"}));
    let reverse=f.image(a.slopeBlur(source,ramp,a.Slope{..options,distance:-2f64}));
    let wrapped=f.image(a.slopeBlur(source,ramp,a.Slope{..options,distance:4f64,border:g.border("wrap")}));
    let flat=f.image(a.slopeBlur(source,height([5f64,5f64,5f64]),options));
    return lo.raster.data.at_or(4,0f64)==4f64 && hi.raster.data.at_or(4,0f64)==10f64 &&
        f.close(average.raster.data.at_or(4,0f64),20f64/3f64,1e-12f64) &&
        f.close(reverse.raster.data.at_or(3,0f64),32f64/3f64,1e-12f64) &&
        f.close(wrapped.raster.data.at_or(0,0f64),16f64,1e-12f64) && flat==source &&
        f.image(a.slopeBlur(source,ramp,a.Slope{..options,distance:0f64}))==source;
}
fn test_slope_interpolates_a_different_resolution_map_in_linear_light()->Bool {
    let source=rgba();
    let ramp=height([0f64,1f64]);
    let options=a.Slope{..a.slopeOptions(),samples:3,distance:-1f64};
    let result=f.image(a.slopeBlur(source,ramp,options));
    let flat=f.image(a.slopeBlur(source,height([0f64,0f64]),options));
    return result.raster.data==[10f64,20f64,30f64,34f64,8f64,16f64,139f64,255f64,0f64,0f64,255f64,255f64] &&
        result.descriptor==source.descriptor && flat==source;
}
fn test_original_seam_edges_interior_and_alpha()->Bool {
    let r=g.raster(5,5,1,k.seq(25).map(fn(i)=>f64_from_u32(i)/7f64));
    let s=g.Settings{..g.settings("height"),units:Some("art-px"),pixelPitchMm:Some(g.pair(0.22f64,0.32f64))};
    let h=f.image(g.declare(r,s));
    let result=f.image(a.seamRepair(h,a.Seam{..a.seamOptions(),widthU:1,widthV:1}));
    let data=result.raster.data;
    let joined=f.image(a.seamRepair(rgba(),a.Seam{..a.seamOptions(),axes:"u"}));
    var same:Bool=true;
    for i in 0..5 {
        same=same && data.at_or(i,0f64)==data.at_or(20+i,1f64) && data.at_or(i*5,0f64)==data.at_or(i*5+4,1f64);
    }
    return joined.raster.data==[0f64,0f64,255f64,128f64,10f64,20f64,30f64,255f64,0f64,0f64,255f64,128f64] &&
        same && data.at_or(12,0f64)==h.raster.data.at_or(12,1f64) && result.descriptor==h.descriptor &&
        f.image(a.seamRepair(h,a.Seam{..a.seamOptions(),strength:0f64}))==h;
}
fn test_seam_axis_and_hidden_interior_are_respected()->Bool {
    let raw=g.raster(3,3,1,[1f64,2f64,3f64,4f64,5f64,6f64,7f64,8f64,9f64]);
    let grid=f.image(g.declare(raw,g.settings("data")));
    let vertical=f.image(a.seamRepair(grid,a.Seam{..a.seamOptions(),axes:"v",widthV:1}));
    let hidden=f.bytes(4,[0f64,0f64,0f64,255f64,17f64,32f64,99f64,0f64,255f64,255f64,255f64,255f64]);
    let interior=f.image(a.seamRepair(hidden,a.seamOptions()));
    return vertical.raster.data==[4f64,5f64,6f64,4f64,5f64,6f64,4f64,5f64,6f64] &&
        interior.raster.data==[188f64,188f64,188f64,255f64,17f64,32f64,99f64,0f64,188f64,188f64,188f64,255f64];
}
fn test_original_cleanup_removes_dust_and_keeps_strokes_and_protection()->Bool {
    let data=k.seq(49).map(fn(i)=>if i==26 {1f64} else {if rem_or(i,7,0)==1 {0.85f64} else {0.2f64}});
    let scan=f.image(g.declare(g.raster(7,7,1,data),g.Settings{..g.settings("data"),tiling:g.edges("clamp","wrap")}));
    let result=cleaned(a.scanCleanup(scan,a.cleanupOptions(),None,None));
    let protection=k.seq(49).map(fn(i)=>if i==26 {0f64} else {1f64});
    let mask=f.image(g.declare(g.raster(7,7,1,protection),g.settings("mask")));
    let protected=cleaned(a.scanCleanup(scan,a.cleanupOptions(),Some(mask),None));
    return result.repaired.raster.data.at_or(26,0f64)==1f64 && result.value.raster.data.at_or(26,0f64)==0.2f64 &&
        result.value.raster.data.at_or(22,0f64)==0.85f64 && protected.value.raster.data.at_or(26,0f64)==1f64 &&
        result.repaired.descriptor.tiling==scan.descriptor.tiling && result.repaired.descriptor.precision=="float32";
}
fn test_original_hdr_illumination_keeps_alpha_and_hidden_color()->Bool {
    let s=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")};
    let source=f.lift([0.5f64,0.2f64,1.5f64,0.5f64,4f64,0f64,0f64,0f64],4,s);
    let opts=a.Cleanup{..a.cleanupOptions(),amount:0f64};
    let corrected=cleaned(a.scanCleanup(source,opts,None,Some(f.gray([0.5f64,1f64]))));
    return corrected.value.raster.data==[1f64,0.4f64,3f64,0.5f64,4f64,0f64,0f64,0f64] &&
        corrected.repaired.raster.data==[0f64,0f64] && corrected.value.descriptor==source.descriptor &&
        corrected.repaired.raster.pivot==source.raster.pivot;
}
fn test_cleanup_selection_checks_only_visible_illumination()->Bool {
    let source=rgba();
    let options=a.Cleanup{..a.cleanupOptions(),amount:0f64};
    let observed=f.gray([0f64,0.5f64,1f64]);
    let result=cleaned(a.scanCleanup(source,options,None,Some(observed)));
    let invalid=f.gray([1f64,0f64,1f64]);
    let gate=f.mask([1f64,0f64,1f64]);
    let skipped=cleaned(a.scanCleanup(source,options,Some(gate),Some(invalid)));
    let rejected=a.scanCleanup(source,options,None,Some(invalid));
    return result.value.raster.data==[255f64,0f64,0f64,0f64,18f64,31f64,45f64,255f64,0f64,0f64,255f64,255f64] &&
        skipped.value==source && rejected==Err("Scan illumination multipliers must be in [1/32, 32]");
}
fn test_slope_and_seam_validate_disabled_inputs_and_limits()->Bool {
    let source=rgba();
    let slope=height([1f64,0f64]);
    let off=a.Slope{..a.slopeOptions(),distance:0f64};
    let stationary=a.Seam{..a.seamOptions(),strength:0f64};
    return f.failed(a.slopeBlur(source,source,off)) &&
        f.failed(a.slopeBlur(source,slope,a.Slope{..off,samples:1})) &&
        f.failed(a.slopeBlur(source,slope,a.Slope{..off,mode:"sum"})) &&
        f.failed(a.slopeBlur(source,slope,a.Slope{..off,mapBorder:g.border("skip")})) &&
        f.failed(a.seamRepair(source,a.Seam{..stationary,widthU:0})) &&
        f.failed(a.seamRepair(source,a.Seam{..stationary,widthV:257})) &&
        f.failed(a.seamRepair(source,a.Seam{..stationary,axes:"x"})) &&
        a.slopeCost(200000,32,true) && !a.slopeCost(200001,32,true);
}
fn test_rejects_scan_settings_and_auxiliary_type_mismatches()->Bool {
    let source=f.gray([1f64,0f64]);
    let opts=a.cleanupOptions();
    let invalid=a.Cleanup{..opts,radius:5};
    let weak=a.Cleanup{..opts,support:0.49f64};
    let wrong=f.mask([0f64,1f64]);
    return a.scanCleanup(source,invalid,None,None).fold(fn(v)=>false,fn(e)=>true) &&
        a.scanCleanup(source,weak,None,None).fold(fn(v)=>false,fn(e)=>true) &&
        a.scanCleanup(source,opts,None,Some(source))==Err("Scan illumination compensation needs a color source") &&
        a.scanCleanup(source,opts,Some(source),None)==Err("Scan cleanup mask must be an aligned unitless scalar image") &&
        a.scanCleanup(rgba(),opts,Some(wrong),None).fold(fn(v)=>false,fn(e)=>true) &&
        a.scanCleanup(rgba(),opts,None,Some(wrong)).fold(fn(v)=>false,fn(e)=>true);
}
fn test_texture_graph_runner_outputs_and_fractional_repairs()->Bool {
    let image=rgba();
    let opts=a.Slope{..a.slopeOptions(),samples:3,distance:-1f64};
    let slope=f.value(a.runSlopeBlur(image,height([0f64,1f64]),opts));
    let seam=f.value(a.runSeamRepair(image,a.Seam{..a.seamOptions(),axes:"u",strength:0.5f64}));
    let grid=g.raster(3,3,1,[0f64,1f64,1f64,1f64,10f64,1f64,1f64,1f64,0f64]);
    let scan=f.image(g.declare(grid,g.settings("data")));
    let clean=cleaned(a.runScanCleanup(scan,None,None,a.Cleanup{..a.cleanupOptions(),amount:0.5f64}));
    return slope.raster.data==[10f64,20f64,30f64,34f64,8f64,16f64,139f64,255f64,0f64,0f64,255f64,255f64] &&
        seam.raster.data==[0f64,0f64,255f64,64f64,10f64,20f64,30f64,255f64,0f64,0f64,255f64,191f64] &&
        clean.value.raster.data==[0.5f64,1f64,1f64,1f64,5.5f64,1f64,1f64,1f64,0.5f64] &&
        clean.repaired.raster.data==[0.5f64,0f64,0f64,0f64,0.5f64,0f64,0f64,0f64,0.5f64];
}
fn test_nonlinear_cleanup_to_seam_to_slope_graph()->Bool {
    let data=k.seq(27).map(fn(i)=>f64_from_u32(rem_or(i*83+15,256,0)));
    let spec=g.Settings{..g.settings("color"),precision:Some("unorm8")};
    let image=f.image(g.declare(g.raster(3,3,3,data),spec));
    let grid=g.raster(3,3,1,[-1f64,0f64,1f64,2f64,0f64,1f64,3f64,1f64,-2f64]);
    let heightSpec=g.Settings{..g.settings("height"),units:Some("mm"),pixelPitchMm:Some(g.pair(0.5f64,0.6f64))};
    let z=f.image(g.declare(grid,heightSpec));
    let gain=f.image(g.uniform([0.74f64],3,3,g.settings("data")));
    let border=g.Border{u:Some("wrap"),v:Some("mirror")};
    let clean=cleaned(a.runScanCleanup(image,None,Some(gain),a.Cleanup{..a.cleanupOptions(),border:border,threshold:0.2f64}));
    let seam=f.value(a.runSeamRepair(clean.value,a.Seam{..a.seamOptions(),strength:0.83f64}));
    let slope=a.Slope{..a.slopeOptions(),border:border,distance:1.15f64,samples:4,filter:"nearest"};
    let result=f.value(a.runSlopeBlur(seam,z,slope));
    return result.raster.data==[170f64,91f64,183f64,171f64,90f64,182f64,170f64,88f64,180f64,
        218f64,87f64,180f64,255f64,81f64,175f64,228f64,80f64,173f64,200f64,82f64,175f64,
        199f64,81f64,173f64,198f64,82f64,174f64] && result.descriptor==image.descriptor;
}
