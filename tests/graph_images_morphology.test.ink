module Studio.GraphImageMorphologyTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_morphology.ink" as a;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn mask(w:u32,h:u32,data:List<f64>)->g.Image {
    return f.image(g.declare(g.raster(w,h,1,data),g.settings("mask")));
}
fn sites(result:Result<a.Distance,String>)->a.Distance {
    return result.fold(fn(v)=>v,fn(e)=>a.Distance{value:f.empty(),nearest:f.empty(),valid:f.empty()});
}
fn sides(result:Result<a.Outline,String>)->a.Outline {
    return result.fold(fn(v)=>v,fn(e)=>a.Outline{value:f.empty(),outer:f.empty(),inner:f.empty()});
}
fn edges(result:Result<a.Edges,String>)->a.Edges {
    return result.fold(fn(v)=>v,fn(e)=>a.Edges{value:f.empty(),magnitude:f.empty()});
}
fn wrapped()->a.Options {return a.Options{..a.options(),border:g.border("wrap")};}
fn corner()->g.Image {return mask(3,3,[1f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64]);}
fn test_original_distance_owner_validity_and_normalized_cap()->Bool {
    let raw=g.raster(4,2,1,[1f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64]);
    let s=g.Settings{..g.settings("mask"),tiling:g.edges("wrap","clamp"),pixelPitchMm:Some(g.pair(0.5f64,0.25f64))};
    let source=f.image(g.declare(g.Raster{..raw,pivot:Some(g.pair(0.5f64,1f64))},s));
    let result=sites(a.distance(source,a.options()));
    let o=a.Options{..a.options(),units:"normalized",precision:"float32",maxDistance:Some(0.6f64)};
    let normalized=sites(a.distance(source,o));
    let cap=m.fround(0.6f64);
    return result.value.raster.data==[0f64,1f64,2f64,1f64,1f64,sqrt(2f64),sqrt(5f64),sqrt(2f64)] &&
        result.value.descriptor.units=="art-px" && result.nearest.raster.data==buffer_fill(16,0f64).freeze() &&
        result.valid.raster.data==buffer_fill(8,255f64).freeze() && normalized.value.descriptor.units=="normalized" &&
        normalized.value.raster.data==[0f64,0.5f64,cap,0.5f64,0.5f64,cap,cap,cap] &&
        normalized.nearest==result.nearest && normalized.value.raster.pivot==source.raster.pivot &&
        normalized.value.descriptor.pixelPitchMm==s.pixelPitchMm;
}
fn test_missing_seeds_have_paired_sentinels_and_zero_validity()->Bool {
    let source=f.mask([0f64,0f64]);
    let result=sites(a.distance(source,a.Options{..a.options(),maxDistance:Some(9f64)}));
    let paint=f.bytes(3,[127f64,0f64,33f64,200f64,55f64,1f64]);
    let unchanged=f.image(a.propagate(paint,result.nearest));
    return result.value.raster.data==[9f64,9f64] && result.nearest.raster.data==[-1f64,-1f64,-1f64,-1f64] &&
        result.valid.raster.data==[0f64,0f64] && unchanged==paint && g.valid(unchanged,Some("color"));
}
fn test_periodic_owner_ties_keep_original_site_coordinates()->Bool {
    let x=f.mask([0f64,1f64,0f64,1f64]);
    let xy=mask(4,2,[0f64,1f64,0f64,1f64,1f64,0f64,1f64,0f64]);
    let u=sites(a.distance(x,wrapped()));
    let both=sites(a.distance(xy,wrapped()));
    return u.nearest.raster.data==[3f64,0f64,1f64,0f64,1f64,0f64,3f64,0f64] &&
        both.nearest.raster.data==[0f64,1f64,1f64,0f64,2f64,1f64,3f64,0f64,0f64,1f64,1f64,0f64,2f64,1f64,3f64,0f64];
}
fn test_original_propagate_preserves_16_bit_premultiplied_codes()->Bool {
    let seeds=mask(4,2,[0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64]);
    let options=a.Options{..a.options(),border:g.Border{u:Some("wrap"),v:None}};
    let nearest=sites(a.distance(seeds,options)).nearest;
    let red=[30001f64,1f64,0f64,32001f64];
    let blue=[2f64,0f64,30002f64,32002f64];
    let gap=buffer_fill(12,0f64).freeze();
    let raster=g.raster(4,2,4,gap.concat(red).concat(gap).concat(blue));
    let s=g.Settings{..g.settings("color"),precision:Some("unorm16"),alpha:Some("premultiplied")};
    let paint=f.image(g.declare(raster,s));
    let filled=f.image(a.propagate(paint,nearest));
    let expected=red.concat(red).concat(red).concat(red).concat(blue).concat(blue).concat(blue).concat(blue);
    return filled.descriptor==paint.descriptor && filled.raster.data==expected && g.valid(filled,None);
}
fn owners(data:List<f64>)->g.Image {
    let s=g.Settings{..g.settings("data"),units:Some("art-px")};
    return f.image(g.declare(g.raster(2,1,2,data),s));
}
fn test_rejects_malformed_and_misaligned_owners()->Bool {
    let paint=f.gray([0.25f64,0.75f64]);
    let bad=owners([0f64,0f64,1.25f64,0f64]);
    let shifted=f.lift(paint.raster.data,1,g.settings("data"));
    let ok=owners([1f64,0f64,0f64,0f64]);
    let pitch=g.Image{..paint,descriptor:g.Descriptor{..paint.descriptor,pixelPitchMm:Some(g.pair(1f64,1f64))}};
    return a.propagate(paint,bad)==Err("Invalid nearest-seed coordinate at index 1") &&
        f.failed(a.propagate(paint,owners([-1f64,0f64,0f64,0f64]))) &&
        f.failed(a.propagate(paint,owners([2f64,0f64,0f64,0f64]))) &&
        f.failed(a.propagate(shifted,ok)) && f.failed(a.propagate(pitch,ok)) &&
        f.image(a.propagate(paint,ok)).raster.data==[0.75f64,0.25f64];
}
fn test_original_signed_distance_and_open_border_erosion()->Bool {
    let full=mask(3,3,buffer_fill(9,1f64).freeze());
    let periodic=f.image(a.signedDistance(full,a.Options{..wrapped(),maxDistance:Some(5f64)}));
    let mixed=a.Options{..wrapped(),border:g.Border{u:Some("wrap"),v:Some("transparent")}};
    let signed=f.image(a.signedDistance(full,mixed));
    let transparent=a.Options{..a.options(),border:g.border("transparent")};
    let eroded=f.image(a.erode(full,1f64,transparent));
    let unchanged=f.image(a.erode(full,10f64,wrapped()));
    return periodic.raster.data==buffer_fill(9,-5f64).freeze() &&
        signed.raster.data==[-1f64,-1f64,-1f64,-2f64,-2f64,-2f64,-1f64,-1f64,-1f64] &&
        eroded.raster.data==[0f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,0f64] && unchanged==full;
}
fn test_original_wrapped_dilation_and_feathered_outline()->Bool {
    let source=corner();
    let grown=f.image(a.dilate(source,1f64,wrapped()));
    let normalized=a.Options{..wrapped(),units:"normalized"};
    let diagonal=f.image(a.dilate(source,sqrt(2f64)/3f64,normalized));
    let widths=a.Widths{inner:1f64,outer:1f64,feather:2f64};
    let outline=sides(a.outline(source,widths,wrapped()));
    let full=mask(3,3,buffer_fill(9,1f64).freeze());
    let empty=sides(a.outline(full,a.Widths{..a.widths(),inner:10f64},wrapped()));
    return grown.raster.data==[1f64,1f64,1f64,1f64,0f64,0f64,1f64,0f64,0f64] &&
        diagonal.raster.data==buffer_fill(9,1f64).freeze() && outline.inner.raster.data.at_or(0,0f64)==0.5f64 &&
        outline.outer.raster.data.at_or(2,0f64)==0.5f64 && outline.value.raster.data.at_or(0,0f64)==0.5f64 &&
        outline.outer.raster.data.at_or(8,1f64)<0.5f64 && outline.outer.raster.data.at_or(8,0f64)>0f64 &&
        empty.value.raster.data==buffer_fill(9,0f64).freeze();
}
fn test_original_sobel_scharr_and_alpha_selection()->Bool {
    let source=f.mask([1f64,0f64,0f64,0f64]);
    let opts=a.Edge{..a.edge(),border:g.border("wrap"),threshold:0.2f64,softness:0.3f64};
    let wrapped=edges(a.edgeDetect(source,opts));
    let scharr=edges(a.edgeDetect(source,a.Edge{..a.edge(),method:"scharr"}));
    let color=f.lift([1f64,0f64,0f64,1f64,1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64],4,g.settings("color"));
    let grown=f.image(a.dilate(color,1f64,a.options()));
    let alpha=edges(a.edgeDetect(color,a.Edge{..opts,precision:"unorm16"}));
    return wrapped.magnitude.raster.data==[0f64,0.5f64,0f64,0.5f64] &&
        wrapped.value.raster.data==[0f64,1f64,0f64,1f64] && scharr.magnitude.raster.data==[0.5f64,0.5f64,0f64,0f64] &&
        grown.raster.data==[1f64,1f64,0f64] && alpha.magnitude.raster.data==[0f64,0.5f64,0.5f64] &&
        alpha.value.raster.data==[0f64,65535f64,65535f64];
}
fn test_threshold_decodes_unorm_and_suppresses_hidden_color()->Bool {
    let source=f.bytes(4,[255f64,0f64,0f64,0f64,128f64,0f64,0f64,255f64,64f64,0f64,0f64,255f64]);
    let red=a.Options{..a.options(),channel:Some("r"),threshold:128f64/255f64};
    let selected=f.image(a.dilate(source,0f64,red));
    let inverse=f.image(a.erode(source,0f64,a.Options{..red,invert:true,precision:"unorm8"}));
    let height=f.height([-1f64,0f64,1f64],"mm");
    let measured=edges(a.edgeDetect(height,a.edge()));
    return selected.raster.data==[0f64,1f64,0f64] && inverse.raster.data==[255f64,0f64,255f64] &&
        measured.magnitude.descriptor.units=="mm" && measured.magnitude.raster.data==[0.5f64,1f64,0.5f64];
}
fn test_invalid_distance_units_cap_precision_and_channel()->Bool {
    let source=corner();
    let badUnits=a.Options{..a.options(),units:"percent"};
    let badDepth=a.Options{..a.options(),precision:"unorm16"};
    let tooLarge=a.Options{..a.options(),precision:"float32",maxDistance:Some(1e49f64)};
    return a.distance(source,badUnits).fold(fn(v)=>false,fn(e)=>true) &&
        a.distance(source,badDepth).fold(fn(v)=>false,fn(e)=>true) &&
        f.failed(a.signedDistance(source,tooLarge)) &&
        f.failed(a.signedDistance(source,a.Options{..a.options(),channel:Some("r")})) &&
        f.failed(a.signedDistance(source,a.Options{..a.options(),maxDistance:Some(-1f64)})) &&
        f.failed(a.signedDistance(source,a.Options{..a.options(),border:g.border("black")})) &&
        f.failed(a.signedDistance(f.normal([0f64,0f64,1f64]),a.options()));
}
fn test_rejects_invalid_morphology_and_edge_options()->Bool {
    let source=corner();
    let bad=a.Widths{..a.widths(),feather:-1f64};
    let options=a.Options{..a.options(),precision:"int8"};
    let scheme=a.Edge{..a.edge(),method:"central"};
    let sharp=a.Edge{..a.edge(),softness:-0.1f64};
    return f.failed(a.dilate(source,-1f64,a.options())) && f.failed(a.erode(source,1f64,options)) &&
        a.outline(source,bad,a.options()).fold(fn(v)=>false,fn(e)=>true) &&
        a.edgeDetect(source,scheme).fold(fn(v)=>false,fn(e)=>true) &&
        a.edgeDetect(source,sharp).fold(fn(v)=>false,fn(e)=>true);
}
fn test_original_distance_graph_reuses_owners_and_signed_result()->Bool {
    let source=f.image(g.uniform([1f64,0.25f64,0.5f64],2,1,g.Settings{..g.settings("color"),precision:Some("unorm16")}));
    let seeds=f.mask([1f64,0f64]);
    let distance=sites(a.runDistance(seeds,a.options()));
    let signed=f.value(a.runSignedDistance(seeds,a.options()));
    let painted=f.value(a.runPropagate(source,distance.nearest));
    return painted.raster.data==[65535f64,16384f64,32768f64,65535f64,16384f64,32768f64] &&
        g.valid(painted,Some("color")) && signed.raster.data==[-1f64,1f64] &&
        distance.nearest.raster.data==[0f64,0f64,0f64,0f64] && distance.valid.raster.data==[255f64,255f64];
}
fn test_mask_nodes_keep_distinct_output_ports()->Bool {
    let source=f.mask([0f64,0f64,1f64,0f64,0f64]);
    let grown=f.value(a.runDilate(source,1f64,a.options()));
    let shrunk=f.value(a.runErode(grown,1f64,a.options()));
    let outline=sides(a.runOutline(grown,a.Widths{..a.widths(),inner:1f64},a.options()));
    let slope=edges(a.runEdgeDetect(grown,a.edge()));
    return grown.raster.data==[0f64,1f64,1f64,1f64,0f64] && shrunk==source &&
        outline.inner.raster.data==[0f64,1f64,0f64,1f64,0f64] &&
        outline.outer.raster.data==[1f64,0f64,0f64,0f64,1f64] &&
        outline.value.raster.data==[1f64,1f64,0f64,1f64,1f64] && slope.value==outline.value &&
        slope.magnitude.raster.data==[0.5f64,0.5f64,0f64,0.5f64,0.5f64];
}
