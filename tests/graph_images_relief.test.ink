module Studio.GraphImageReliefTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_relief.ink" as a;
import "../src/graph_images_normals.ink" as n;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn height(data:List<f64>)->g.Image {return f.height(data,"art-px");}
fn bands(result:Result<a.Bands,String>)->a.Bands {
    return result.fold(fn(v)=>v,fn(e)=>a.Bands{value:f.empty(),fine:f.empty(),mid:f.empty(),coarse:f.empty()});
}
fn worn(result:Result<a.Worn,String>)->a.Worn {
    return result.fold(fn(v)=>v,fn(e)=>a.Worn{value:f.empty(),height:f.empty()});
}
fn test_original_bevel_inside_outside_and_seam()->Bool {
    let source=f.mask([0f64,1f64,1f64,1f64,0f64]);
    let o=a.Bevel{..a.bevelOptions(),width:2f64,height:4f64,profile:"linear"};
    let linear=f.image(a.bevel(source,o));
    let sunk=f.image(a.bevel(source,a.Bevel{..o,height:-4f64}));
    let outside=f.image(a.bevel(source,a.Bevel{..o,side:"outside"}));
    let wrappedMask=f.mask([1f64,1f64,0f64,0f64,1f64]);
    let wrapped=f.image(a.bevel(wrappedMask,a.Bevel{..o,border:g.Border{u:Some("wrap"),v:None}}));
    let round=f.image(a.bevel(source,a.Bevel{..o,profile:"round"}));
    return linear.raster.data==[0f64,1f64,3f64,1f64,0f64] &&
        sunk.raster.data==[-0f64,-1f64,-3f64,-1f64,-0f64] &&
        outside.raster.data==[3f64,4f64,4f64,4f64,3f64] &&
        wrapped.raster.data==[3f64,1f64,0f64,0f64,1f64] &&
        round.raster.data.at_or(1,0f64)>1f64 && wrapped.descriptor.units=="art-px";
}
fn test_original_emboss_light_spacing_and_baseline()->Bool {
    let flat=f.image(a.emboss(height([5f64,5f64,5f64]),a.embossOptions()));
    let rise=height([0f64,1f64,2f64,3f64,4f64]);
    let o=a.Emboss{..a.embossOptions(),azimuth:0f64,elevation:0f64,strength:0.5f64};
    let forward=f.image(a.emboss(rise,o));
    let reverse=f.image(a.emboss(rise,a.Emboss{..o,azimuth:180f64}));
    let wide=a.Emboss{..o,strength:1f64,spacing:Some(g.pair(10f64,1f64))};
    let shallow=f.image(a.emboss(rise,wide)).raster.data.at_or(2,0f64);
    return flat.raster.data==[0.5f64,0.5f64,0.5f64] && forward.raster.data.at_or(2,1f64)<0.5f64 &&
        reverse.raster.data.at_or(2,0f64)>0.5f64 && shallow>0.35f64 && shallow<0.5f64;
}
fn light()->a.Shadow {
    return a.Shadow{..a.shadowOptions(),azimuth:0f64,elevation:35f64,filter:"nearest",bias:0f64,reach:6f64};
}
fn test_original_shadow_direction_reach_and_penumbra()->Bool {
    let ridge=height([0f64,0f64,3f64,0f64,0f64]);
    let forward=f.image(a.heightShadow(ridge,light()));
    let reverse=f.image(a.heightShadow(ridge,a.Shadow{..light(),azimuth:180f64}));
    let short=f.image(a.heightShadow(ridge,a.Shadow{..light(),reach:1f64}));
    let soft=a.Shadow{..light(),elevation:45f64,softness:10f64};
    let penumbra=f.image(a.heightShadow(height([0f64,1f64,0f64]),soft)).raster.data.at_or(0,0f64);
    return forward.raster.data==[1f64,1f64,0f64,0f64,0f64] && reverse.raster.data==[0f64,0f64,0f64,1f64,1f64] &&
        short.raster.data==[0f64,1f64,0f64,0f64,0f64] && penumbra>0f64 && penumbra<1f64;
}
fn test_original_shadow_seam_and_negative_transparent_plane()->Bool {
    let ridge=height([4f64,0f64,0f64,0f64,0f64]);
    let clamped=f.image(a.heightShadow(ridge,light()));
    let wrapped=f.image(a.heightShadow(ridge,a.Shadow{..light(),border:g.Border{u:Some("wrap"),v:None}}));
    let low=height([-20f64,-20f64,-20f64]);
    let open=f.image(a.heightShadow(low,a.Shadow{..light(),border:g.border("transparent")}));
    return clamped.raster.data.at_or(4,1f64)==0f64 && wrapped.raster.data.at_or(4,0f64)==1f64 &&
        open.raster.data==[0f64,0f64,0f64];
}
fn test_mm_pitch_and_opacity_affect_shadow_and_emboss()->Bool {
    let s=g.Settings{..g.settings("height"),units:Some("mm"),pixelPitchMm:Some(g.pair(3f64,1f64))};
    let ridge=f.lift([0f64,1f64,2f64],1,s);
    let options=a.Shadow{..light(),reach:1f64,opacity:0.75f64};
    let spaced=f.image(a.heightShadow(ridge,options));
    let unit=f.image(a.heightShadow(ridge,a.Shadow{..options,spacing:Some(g.pair(1f64,1f64))}));
    let emboss=f.image(a.emboss(ridge,a.embossOptions()));
    let explicit=f.image(a.emboss(ridge,a.Emboss{..a.embossOptions(),spacing:Some(g.pair(3f64,1f64))}));
    return spaced.raster.data==[0f64,0f64,0f64] && unit.raster.data==[0.75f64,0.75f64,0f64] &&
        emboss==explicit && emboss.descriptor.pixelPitchMm==s.pixelPitchMm && unit.raster.pivot==ridge.raster.pivot;
}
fn test_original_signed_height_bands_and_gain_reconstruction()->Bool {
    let s=g.Settings{..g.settings("height"),units:Some("mm"),pixelPitchMm:Some(g.pair(0.2f64,0.4f64))};
    let source=f.lift([0f64,2f64,-2f64,4f64,-1f64,0f64],1,s);
    let options=a.Frequency{..a.frequencyOptions(),fineRadius:1,coarseRadius:3,border:g.border("wrap")};
    let result=bands(a.heightFrequency(source,options));
    let combined=result.fine.raster.data.map_indexed(fn(i)=>fn(x)=>x+result.mid.raster.data.at_or(i,0f64)+result.coarse.raster.data.at_or(i,0f64));
    let low=bands(a.heightFrequency(source,a.Frequency{..options,fineGain:0f64,midGain:0f64}));
    return result.value.raster.data==source.raster.data && f.near(combined,source.raster.data,1e-12f64) &&
        result.fine.raster.data.at_or(2,0f64)<0f64 && low.value==result.coarse &&
        result.fine.descriptor.units=="mm" && result.mid.descriptor.pixelPitchMm==s.pixelPitchMm;
}
fn test_original_edge_wear_response_depth_and_mask()->Bool {
    let relief=height([0f64,0f64,2f64,0f64,0f64,-2f64,0f64,0f64]);
    let options=a.Wear{..a.wearOptions(),radius:1,threshold:0.12f64,softness:0f64,depth:0.5f64};
    let convex=worn(a.edgeWear(relief,options,None));
    let concave=worn(a.edgeWear(relief,a.Wear{..options,edge:"concave"},None));
    let gate=f.mask([1f64,1f64,0f64,1f64,1f64,1f64,1f64,1f64]);
    let protected=worn(a.edgeWear(relief,options,Some(gate)));
    let flat=height([0.3f64,0.3f64,0.3f64]);
    let noWear=worn(a.edgeWear(flat,a.Wear{..a.wearOptions(),threshold:0f64,softness:0f64},None));
    return convex.value.raster.data.at_or(2,0f64)==1f64 && concave.value.raster.data.at_or(2,1f64)==0f64 &&
        concave.value.raster.data.at_or(5,0f64)==1f64 && convex.height.raster.data.at_or(2,0f64)==1.5f64 &&
        noWear.value.raster.data==[0f64,0f64,0f64] && noWear.height==flat && protected.height.raster.data.at_or(2,0f64)==2f64;
}
fn test_wear_uses_the_exposed_float32_mask_for_removal()->Bool {
    let relief=height([0f64,2f64,0f64]);
    let spec=g.Settings{..g.settings("mask"),precision:Some("unorm8")};
    let gate=f.lift([0f64,128f64,255f64],1,spec);
    let o=a.Wear{..a.wearOptions(),radius:1,threshold:0.12f64,softness:0f64,depth:0.5f64};
    let result=worn(a.edgeWear(relief,o,Some(gate)));
    return result.value.raster.data.at_or(1,0f64)==m.fround(128f64/255f64) &&
        result.height.raster.data==[0f64,1.749019593000412f64,0f64];
}
fn test_rejects_invalid_bevel_light_and_spacing()->Bool {
    let source=f.mask([1f64,0f64,1f64]);
    let relief=height([0f64,1f64,0f64]);
    return f.failed(a.bevel(source,a.Bevel{..a.bevelOptions(),width:0.12f64})) &&
        f.failed(a.bevel(source,a.Bevel{..a.bevelOptions(),profile:"flat"})) &&
        f.failed(a.bevel(source,a.Bevel{..a.bevelOptions(),side:"left"})) &&
        f.failed(a.emboss(source,a.embossOptions())) &&
        f.failed(a.emboss(relief,a.Emboss{..a.embossOptions(),strength:9f64})) &&
        f.failed(a.emboss(relief,a.Emboss{..a.embossOptions(),spacing:Some(g.pair(0f64,1f64))})) &&
        f.failed(a.emboss(relief,a.Emboss{..a.embossOptions(),method:"nearest"}));
}
fn test_shadow_budget_sampling_and_disabled_opacity()->Bool {
    let ridge=height([0f64,1f64,2f64]);
    let costly=a.Shadow{..a.shadowOptions(),reach:512f64,step:0.25f64};
    let disabled=a.Shadow{..costly,opacity:0f64};
    let huge=a.Shadow{..light(),elevation:89.9f64,spacing:Some(g.pair(1e308f64,1f64))};
    return a.tapCount(costly,15625)==Ok(2048) && a.tapCount(costly,15626).fold(fn(count)=>false,fn(e)=>true) &&
        a.tapCount(disabled,4000000)==Ok(0) && f.image(a.heightShadow(ridge,disabled)).raster.data==[0f64,0f64,0f64] &&
        f.failed(a.heightShadow(ridge,huge)) && f.failed(a.heightShadow(ridge,a.Shadow{..light(),step:0f64})) &&
        f.failed(a.heightShadow(ridge,a.Shadow{..light(),elevation:90f64})) &&
        f.failed(a.heightShadow(ridge,a.Shadow{..light(),filter:"cubic"}));
}
fn test_rejects_band_limits_and_bad_wear_mask()->Bool {
    let relief=height([0f64,1f64,0f64]);
    let reversed=a.Frequency{..a.frequencyOptions(),coarseRadius:2};
    let excess=a.Frequency{..a.frequencyOptions(),fineGain:17f64};
    let depth=a.Frequency{..a.frequencyOptions(),precision:"unorm8"};
    let short=f.mask([1f64,1f64]);
    let bad=a.Wear{..a.wearOptions(),edge:"all"};
    return a.heightFrequency(relief,reversed).fold(fn(v)=>false,fn(e)=>true) &&
        a.heightFrequency(relief,excess).fold(fn(v)=>false,fn(e)=>true) &&
        a.heightFrequency(relief,depth).fold(fn(v)=>false,fn(e)=>true) &&
        a.edgeWear(relief,bad,None).fold(fn(v)=>false,fn(e)=>true) &&
        a.edgeWear(relief,a.wearOptions(),Some(short)).fold(fn(v)=>false,fn(e)=>true) &&
        a.edgeWear(relief,a.wearOptions(),Some(relief)).fold(fn(v)=>false,fn(e)=>true);
}
fn test_original_editable_relief_graph_outputs()->Bool {
    let source=f.image(g.uniform([1f64],5,5,g.settings("mask")));
    let relief=f.value(a.runBevel(source,a.Bevel{..a.bevelOptions(),border:g.border("transparent")}));
    let frequency=a.Frequency{..a.frequencyOptions(),fineRadius:1,coarseRadius:3};
    let freq=bands(a.runHeightFrequency(relief,frequency));
    let chips=worn(a.runEdgeWear(freq.value,None,a.Wear{..a.wearOptions(),depth:0.5f64}));
    let normal=f.value(n.runHeightToNormal(chips.height,n.derivative()));
    let shadow=f.value(a.runHeightShadow(chips.height,a.shadowOptions()));
    let emboss=f.value(a.runEmboss(chips.height,a.embossOptions()));
    return normal.descriptor.intent=="normal" && shadow.descriptor.intent=="mask" && freq.fine.descriptor.units=="art-px" &&
        f.close(freq.fine.raster.data.at_or(12,0f64),0.09134750469034669f64,1e-12f64) &&
        chips.height.raster.data.at_or(12,0f64)==1.4720265865325928f64 &&
        normal.raster.data.at_or(2,0f64)==0.999750018119812f64 &&
        shadow.raster.data.at_or(12,1f64)==0f64 && emboss.raster.data.at_or(0,0f64)==0.5136569738388062f64;
}
fn test_physical_graph_feeds_frequency_bands_into_wear()->Bool {
    let grid=g.raster(3,3,1,[-1f64,0f64,1f64,2f64,0f64,1f64,3f64,1f64,-2f64]);
    let spec=g.Settings{..g.settings("height"),units:Some("mm"),pixelPitchMm:Some(g.pair(0.5f64,0.6f64))};
    let z=f.image(g.declare(grid,spec));
    let border=g.Border{u:Some("wrap"),v:Some("mirror")};
    let split=a.Frequency{..a.frequencyOptions(),fineRadius:1,coarseRadius:2,midGain:0.7f64,border:border};
    let channels=bands(a.runHeightFrequency(z,split));
    let chips=a.Wear{..a.wearOptions(),threshold:0.09f64,depth:0.46f64,border:border};
    let result=worn(a.runEdgeWear(channels.value,None,chips));
    return result.value.raster.data==[0f64,0f64,1f64,1f64,0f64,1f64,1f64,0.9983769059181213f64,0f64] &&
        f.close(result.height.raster.data.at_or(7,0f64),0.5074191518074507f64,1e-12f64) &&
        f.close(result.height.raster.data.at_or(8,0f64),-1.5573571635783647f64,1e-12f64);
}
