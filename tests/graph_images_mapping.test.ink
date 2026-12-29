module Studio.GraphImageMappingTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_mapping.ink" as a;
import "../src/graph_images_texels.ink" as tex;
import "../src/graph_images_scatter.ink" as s;
import "../src/graph_images_swatches.ink" as swatch;
import "../src/portimages_core.ink" as k;
import "graph_images_fixtures.ink" as f;
import "graph_images_scatter_fixtures.ink" as example;

fn mapped(result:Result<a.Mapped,String>)->a.Mapped {return result.fold(fn(v)=>v,fn(e)=>a.Mapped{value:f.empty(),mask:f.empty()});}
fn failed(result:Result<a.Mapped,String>)->Bool {return result.fold(fn(v)=>false,fn(e)=>true);}
fn sample(im:g.Image,start:u32,n:u32)->List<f64> {return k.seq(n).map(fn(i)=>im.raster.data.at_or(i+start,-1f64));}
fn bytes(pixel:List<f64>,alpha:String)->g.Image {
    let d=g.Settings{..g.settings("color"),layout:Some("rgba"),precision:Some("unorm8"),alpha:Some(alpha)};
    return f.image(g.uniform(pixel,4,2,d));
}
fn plane(values:List<f64>)->g.Image {return example.plane(values,length(values),1,g.settings("data"));}
fn test_original_white_stamp_in_linear_light_with_and_without_base()->Bool {
    let source=example.fixture();
    let q=example.select([1]);
    let base=bytes([0f64,0f64,0f64,1f64],"straight");
    let layer=mapped(a.color(source,None,[],q,a.pigment(),0f64));
    let result=mapped(a.color(source,Some(base),[],q,a.pigment(),0f64));
    return sample(result.value,0,8)==[255f64,255f64,255f64,255f64,188f64,188f64,188f64,255f64] &&
        sample(layer.value,0,12)==[255f64,255f64,255f64,255f64,255f64,255f64,255f64,128f64,0f64,0f64,0f64,0f64] &&
        sample(result.value,8,24)==sample(base,8,24) && result.value.descriptor==base.descriptor &&
        layer.mask==result.mask && result.mask.raster.data==[1f64,0.5f64,0f64,0f64,0f64,0f64,0f64,0f64];
}
fn test_original_tint_and_transparent_texture_filtering()->Bool {
    let source=example.fixture();
    let q=example.select([1]);
    let base=bytes([0.32f64,0.14f64,0.28f64,0.4f64],"premultiplied");
    let o=a.Options{..a.options(),mode:"tint"};
    let tinted=mapped(a.color(source,Some(base),[],q,a.Color{options:o,value:tex.hex("#00ffff")},0f64));
    let r=g.Raster{..g.raster(2,1,4,[255f64,0f64,0f64,255f64,0f64,255f64,0f64,0f64]),storage:"unorm8"};
    let tile=f.image(g.declare(r,g.Settings{..g.settings("color"),sampling:"linear"}));
    let transform=a.Options{..a.options(),uvOffset:g.pair(0.25f64,0f64)};
    let filtered=mapped(a.color(source,None,[tile],q,a.Color{..a.pigment(),options:transform},0f64));
    return sample(filtered.value,0,4)==[255f64,0f64,0f64,128f64] &&
        tinted.value.raster.data.at_or(0,1f64)==0f64 && tinted.value.raster.data.at_or(3,0f64)==base.raster.data.at_or(3,1f64) &&
        sample(tinted.value,8,24)==sample(base,8,24);
}
fn test_original_grayscale_texture_slots_and_inherited_wrap()->Bool {
    let source=example.fixture();
    let left=plane([0.25f64,0.75f64]);
    let right=plane([0.5f64,1f64]);
    let byShape=mapped(a.grayscale(source,None,[left,right],s.all(),a.gray(),0f64));
    let instance=a.Gray{..a.gray(),options:a.Options{..a.options(),textureBy:"instance"}};
    let byInstance=mapped(a.grayscale(source,None,[left,right,plane([1f64,1f64])],s.all(),instance,0f64));
    let tile=g.Image{..left,descriptor:g.Descriptor{..left.descriptor,tiling:g.edges("wrap","clamp")}};
    let shift=a.Gray{..a.gray(),options:a.Options{..a.options(),uvOffset:g.pair(1f64,0f64)}};
    let wrapped=mapped(a.grayscale(source,None,[tile],example.select([1]),shift,0f64));
    return byShape.value.raster.data==[0.25f64,0.375f64,0.5f64,0f64,0.25f64,0.1875f64,1f64,0f64] &&
        sample(byInstance.value,4,2)==[1f64,0.25f64] && sample(wrapped.value,0,2)==[0.25f64,0.375f64] &&
        byShape.value.descriptor.precision=="float32" && byShape.value.descriptor.intent=="data";
}
fn random(seed:f64)->a.Gray {
    return a.Gray{..a.gray(),options:a.Options{..a.options(),textureBy:"random",seed:Some(seed)}};
}
fn test_random_texture_slots_are_stable_per_stamp_and_independent_of_selection_seed()->Bool {
    let source=example.fixture();
    let tiles=[plane([0.5f64]),plane([1f64])];
    let plain=mapped(a.grayscale(source,None,tiles,s.all(),random(27f64),0f64));
    let mixed=mapped(a.grayscale(source,None,tiles,s.all(),random(8f64),0f64));
    let query=s.Query.Filter(s.Options{..s.options(),fraction:0.5f64});
    let selected=mapped(a.grayscale(source,None,tiles,query,random(27f64),0f64));
    return plain.value.raster.data==[1f64,0.5f64,1f64,0f64,1f64,0.25f64,1f64,0f64] &&
        mixed.value.raster.data==[0.5f64,0.25f64,1f64,0f64,0.5f64,0.125f64,1f64,0f64] &&
        selected.value.raster.data==[0f64,0f64,0f64,0f64,1f64,0.25f64,0f64,0f64];
}
fn test_gray_tint_uses_rotated_local_uv_and_fractional_weight()->Bool {
    let source=example.fixture();
    let base=example.plane([0.2f64,0.4f64,0.6f64,0.8f64,0.2f64,0.4f64,0.6f64,0.8f64],4,1,g.settings("data"));
    let options=a.Options{..a.options(),mode:"tint",opacity:0.75f64,uvAngle:180f64};
    let result=mapped(a.grayscale(source,Some(base),[plane([0f64,1f64])],s.all(),a.Gray{value:0.5f64,options:options},0f64));
    return result.value.raster.data==[0.125f64,0.25f64,0.375f64,0.800000011920929f64,0.125f64,
        0.32500001788139343f64,0.15000000596046448f64,0.800000011920929f64] && result.value.descriptor==base.descriptor;
}
fn test_original_mappers_reject_tint_without_base_and_mismatched_textures()->Bool {
    let source=example.fixture();
    let q=s.all();
    let tint=a.Color{..a.pigment(),options:a.Options{..a.options(),mode:"tint"}};
    let color=f.image(g.uniform([1f64,0f64,0f64],1,1,g.settings("color")));
    let gray=plane([0.5f64]);
    return a.color(source,None,[],q,tint,0f64)==Err("Scatter tint needs a base image") &&
        a.grayscale(source,None,[color],q,a.gray(),0f64)==Err("Scatter gray texture has an incompatible image type") &&
        a.color(source,None,[gray],q,a.pigment(),0f64)==Err("Scatter color texture has an incompatible image type") &&
        failed(a.grayscale(source,Some(gray),[],q,a.gray(),0f64)) && failed(a.color(source,Some(color),[],q,a.pigment(),0f64));
}
fn test_rejects_out_of_range_colors_texture_counts_and_uv_options()->Bool {
    let source=example.fixture();
    let q=s.all();
    let over=a.Gray{..a.gray(),value:1.1f64};
    let scale=a.Gray{..a.gray(),options:a.Options{..a.options(),uvScale:g.pair(0f64,1f64)}};
    let bad=a.Color{..a.pigment(),value:tex.rgba(1f64,1f64,-1f64,0.5f64)};
    let mode=a.Color{..a.pigment(),options:a.Options{..a.options(),textureBy:"index"}};
    let tooMany=buffer_fill(33,plane([1f64])).freeze();
    let edge=a.Gray{..a.gray(),options:a.Options{..a.options(),border:g.border("tile")}};
    return a.grayscale(source,None,[],q,over,0f64)==Err("Scatter grayscale value must be in [0,1]") &&
        failed(a.grayscale(source,None,[],q,scale,0f64)) && failed(a.color(source,None,[],q,bad,0f64)) &&
        failed(a.color(source,None,[],q,mode,0f64)) && failed(a.grayscale(source,None,[],q,edge,0f64)) &&
        a.grayscale(source,None,tooMany,q,a.gray(),0f64)==Err("Scatter mapper supports up to 32 textures");
}
fn test_zero_alpha_tint_and_unselected_pixels_are_exact_native_copies()->Bool {
    let source=example.fixture();
    let base=bytes([0.5f64,0.15f64,0.25f64,0f64],"straight");
    let tint=a.Color{options:a.Options{..a.options(),mode:"tint"},value:tex.Pigment.Swatch(swatch.Swatch.Packed(65280))};
    let painted=mapped(a.color(source,Some(base),[],s.all(),tint,0f64));
    let disabled=mapped(a.color(source,Some(base),[],s.all(),a.Color{..a.pigment(),value:tex.rgba(1f64,0f64,0f64,0f64)},0f64));
    let outside=mapped(a.color(source,Some(base),[],example.select([]),a.pigment(),0f64));
    return painted.value==base && disabled.value==base && outside.value==base && painted.mask.raster.data==source.coverage.raster.data;
}
fn test_graph_ports_share_one_mask_with_color_and_grayscale_outputs()->Bool {
    let surface=example.fixture();
    let select=s.Query.Filter(s.Options{..s.options(),fraction:0.5f64,seed:Some(19f64)});
    let chosen=example.result(s.runScatterMask(surface,select,40f64));
    let q=s.Query.Saved(chosen.selection);
    let ink=mapped(a.runScatterColor(surface,None,[],q,a.Color{..a.pigment(),value:tex.hex("#da8166")},40f64));
    let glaze=mapped(a.runScatterGrayscale(surface,None,[],q,a.Gray{..a.gray(),value:0.65f64},40f64));
    return chosen.value==ink.mask && chosen.value==glaze.mask && sample(ink.value,0,4)==[218f64,129f64,102f64,255f64] &&
        f.near(glaze.value.raster.data,[0.65f64,0.325f64,0.65f64,0f64,0f64,0f64,0.65f64,0f64],1e-7f64);
}
