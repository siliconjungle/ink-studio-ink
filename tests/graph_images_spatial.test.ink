module Studio.GraphImageSpatialTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_maps.ink" as maps;
import "../src/graph_images_resample.ink" as res;
import "../src/graph_images_spatial.ink" as a;
import "../src/graph_images_color.ink" as color;
import "../src/portimages_core.ink" as k;
import "../src/rig.ink" as r;
import "graph_images_fixtures.ink" as f;

fn plane(w:u32,h:u32,data:List<f64>)->g.Image {
    return f.image(g.declare(g.raster(w,h,1,data),g.settings("data")));
}
fn coordinates(w:u32,h:u32)->g.Image {return plane(w,h,k.seq(w*h).map(fn(i)=>f64_from_u32(i+1)));}
fn impulse(w:u32,h:u32,at:u32)->g.Image {
    return plane(w,h,k.seq(w*h).map(fn(i)=>if i==at {1f64} else {0f64}));
}
fn test_original_affine_clockwise_reflection_pivot_and_order()->Bool {
    let source=impulse(5,5,8);
    let rotation=maps.Affine{..maps.transform(),rotation:90f64};
    let clockwise=f.image(a.transform(source,rotation,res.output()));
    let authored=f.image(a.transform(source,maps.Affine{..rotation,pivot:Some(g.pair(2.5f64,1.5f64))},res.output()));
    let flipped=f.image(a.transform(source,maps.Affine{..maps.transform(),scale:g.pair(-1f64,1f64)},res.output()));
    let matrix=maps.Affine{..maps.transform(),x:r.point(1f64,0f64,-1f64),y:r.point(0f64,1f64,1f64),offset:g.pair(-1f64,0f64)};
    let shifted=f.image(a.transform(source,matrix,res.output()));
    let normalized=maps.Affine{..maps.transform(),units:"normalized",offset:g.pair(0f64,0.4f64)};
    let scaled=f.image(a.transform(source,normalized,res.output()));
    let ordered=maps.Affine{..rotation,x:r.point(1f64,0f64,1f64),offset:g.pair(-1f64,0f64)};
    let combined=f.image(a.transform(source,ordered,res.output()));
    return clockwise.raster.data.at_or(18,0f64)==1f64 && authored.raster.data.at_or(12,0f64)==1f64 &&
        flipped.raster.data.at_or(6,0f64)==1f64 && shifted.raster.data.at_or(11,0f64)==1f64 &&
        scaled.raster.data.at_or(18,0f64)==1f64 && combined.raster.data.at_or(22,0f64)==1f64;
}
fn test_original_nearest_native_16_bit_and_hidden_codes()->Bool {
    let s=g.Settings{..g.settings("color"),precision:Some("unorm16")};
    let rgba=f.lift([55555f64,43114f64,1f64,0f64,16f64,510f64,48590f64,65535f64],4,s);
    let options=maps.Affine{..maps.transform(),offset:g.pair(1f64,0f64)};
    let shifted=f.image(a.transform(rgba,options,res.Output{..res.output(),border:g.border("wrap")}));
    let raw=k.seq(20).map(fn(i)=>if rem_or(i,4,0)==3 {0f64} else {f64_from_u32(i*2)});
    let odd=f.lift(raw,4,s);
    let level=f.image(a.transform(odd,maps.transform(),res.Output{..res.output(),mip:res.Mip.Auto("linear")}));
    return shifted.raster.data==[16f64,510f64,48590f64,65535f64,55555f64,43114f64,1f64,0f64] &&
        shifted.descriptor==rgba.descriptor && level==odd;
}
fn test_original_per_axis_read_borders_and_non_square_rotation()->Bool {
    let raw=g.raster(3,2,1,[1f64,2f64,3f64,4f64,5f64,6f64]);
    let source=f.image(g.declare(raw,g.Settings{..g.settings("data"),tiling:g.edges("wrap","clamp")}));
    let o=maps.Affine{..maps.transform(),offset:g.pair(1f64,1f64)};
    let inherited=f.image(a.transform(source,o,res.output()));
    let mirror=f.image(a.transform(source,o,res.Output{..res.output(),border:g.border("mirror")}));
    let edges=g.Border{u:Some("clamp"),v:Some("wrap")};
    let mixed=f.image(a.transform(source,o,res.Output{..res.output(),border:edges}));
    let open=res.Output{..res.output(),border:g.border("transparent")};
    let empty=f.image(a.transform(source,o,open));
    let rotated=f.image(a.transform(impulse(5,3,4),maps.Affine{..maps.transform(),rotation:90f64},open));
    return inherited.raster.data==[3f64,1f64,2f64,3f64,1f64,2f64] && mirror.raster.data==[1f64,1f64,2f64,1f64,1f64,2f64] &&
        mixed.raster.data==[4f64,4f64,5f64,1f64,1f64,2f64] && empty.raster.data==[0f64,0f64,0f64,0f64,1f64,2f64] &&
        rotated.raster.data==buffer_fill(15,0f64).freeze();
}
fn test_original_bilinear_and_mips_interpolate_in_linear_light()->Bool {
    let bw=f.bytes(4,[0f64,0f64,0f64,255f64,255f64,255f64,255f64,255f64]);
    let blue=f.bytes(4,[0f64,0f64,255f64,255f64,255f64,0f64,0f64,0f64]);
    let linear=res.Output{..res.size(1,1),filter:Some("linear")};
    let mip=res.Output{..res.size(1,1),mip:res.Mip.Fixed(1f64)};
    let gray=f.image(a.transform(bw,maps.transform(),linear));
    let hidden=f.image(a.transform(blue,maps.transform(),linear));
    let low=f.image(a.transform(bw,maps.transform(),mip));
    let associated=f.image(a.transform(blue,maps.transform(),mip));
    return gray.raster.data==[188f64,188f64,188f64,255f64] && hidden.raster.data==[0f64,0f64,255f64,128f64] &&
        low==gray && associated==hidden;
}
fn test_original_premultiplied_hdr_and_unorm_endpoint()->Bool {
    let s=g.Settings{..g.settings("color"),alpha:Some("premultiplied")};
    let hdr=f.lift([4f64,-0.25f64,2f64,0.5f64,0f64,0f64,0f64,0f64],4,g.Settings{..s,colorSpace:Some("srgb-linear")});
    let encoded=f.lift([0f64,0f64,34001f64,34001f64,0f64,0f64,0f64,0f64],4,g.Settings{..s,precision:Some("unorm16")});
    let mip=res.Output{..res.size(1,1),mip:res.Mip.Fixed(1f64)};
    let signed=f.image(a.transform(hdr,maps.transform(),mip));
    let midpoint=f.image(a.transform(encoded,maps.transform(),mip));
    return midpoint.raster.data==[0f64,0f64,17001f64,17001f64] && g.valid(midpoint,Some("color")) &&
        signed.raster.data==[2f64,-0.125f64,1f64,0.25f64];
}
fn test_original_automatic_mips_bias_and_odd_extents()->Bool {
    let source=f.gray([0f64,1f64,0f64,1f64,0f64,1f64,0f64,1f64]);
    let o=res.size(2,1);
    let nearest=res.Output{..o,mip:res.Mip.Auto("nearest")};
    let base=f.image(a.transform(source,maps.transform(),o));
    let adaptive=f.image(a.transform(source,maps.transform(),nearest));
    let linear=f.image(a.transform(source,maps.transform(),res.Output{..o,mip:res.Mip.Auto("linear")}));
    let fractional=f.image(a.transform(source,maps.transform(),res.Output{..o,mip:res.Mip.Fixed(0.5f64)}));
    let biased=f.image(a.transform(source,maps.transform(),res.Output{..nearest,mipBias:-2f64}));
    let odd=f.gray([0f64,0f64,1f64,0f64,1f64]);
    let area=f.image(a.transform(odd,maps.transform(),res.Output{..o,mip:res.Mip.Fixed(1f64)}));
    return adaptive.raster.data==[0.5f64,0.5f64] && base.raster.data==[0f64,0f64] &&
        linear==adaptive && fractional.raster.data==[0.25f64,0.25f64] && biased==base &&
        f.near(area.raster.data,[0.2f64,0.6f64],1e-10f64);
}
fn test_original_crop_updates_pivot_pitch_and_seed()->Bool {
    let raw=g.raster(4,1,1,[100f64,200f64,300f64,400f64]);
    let settings=g.Settings{..g.settings("data"),pixelPitchMm:Some(g.pair(0.4f64,0.8f64)),materialSeed:Some(13f64)};
    let source=f.image(g.declare(g.Raster{..raw,pivot:Some(g.pair(1.5f64,0.5f64))},settings));
    let rect=maps.Crop{units:"pixels",rect:Some(maps.rect(1f64,0f64,2f64,1f64))};
    let cropped=f.image(a.crop(source,rect,res.output()));
    let extended=maps.Crop{units:"normalized",rect:Some(maps.rect(-0.25f64,0f64,0.5f64,1f64))};
    let output=res.Output{..res.output(),width:Some(4),border:g.Border{u:Some("wrap"),v:None}};
    let resampled=f.image(a.crop(source,extended,output));
    return cropped.raster.data==[200f64,300f64] && cropped.raster.pivot==Some(g.pair(0.5f64,0.5f64)) &&
        cropped.descriptor.pixelPitchMm==settings.pixelPitchMm && cropped.descriptor.materialSeed==Some(13f64) &&
        resampled.raster.data==[400f64,400f64,100f64,100f64] && resampled.raster.pivot==Some(g.pair(5f64,0.5f64)) &&
        resampled.descriptor.pixelPitchMm==Some(g.pair(0.2f64,0.8f64));
}
fn test_original_symmetry_low_high_and_offset_wrap()->Bool {
    let source=coordinates(4,3);
    let low=f.image(a.symmetry(source,maps.symmetry(),res.output()));
    let high=f.image(a.symmetry(source,maps.Symmetry{..maps.symmetry(),axis:"both",side:"high"},res.output()));
    let offset=maps.Symmetry{..maps.symmetry(),pivot:g.pair(0.25f64,0.5f64)};
    let wrapped=f.image(a.symmetry(source,offset,res.Output{..res.output(),border:g.border("wrap")}));
    return low.raster.data==[1f64,2f64,2f64,1f64,5f64,6f64,6f64,5f64,9f64,10f64,10f64,9f64] &&
        high.raster.data==[12f64,11f64,11f64,12f64,8f64,7f64,7f64,8f64,12f64,11f64,11f64,12f64] &&
        wrapped.raster.data==[1f64,1f64,4f64,3f64,5f64,5f64,8f64,7f64,9f64,9f64,12f64,11f64];
}
fn test_original_polar_directions_and_angular_seam()->Bool {
    let strip=f.gray([1f64,2f64,3f64,4f64]);
    let projection=maps.Polar{..maps.polar(),mode:"fromPolar"};
    let disc=res.Output{..res.size(9,5),filter:Some("linear")};
    let value=f.image(a.polar(strip,projection,disc)).raster.data;
    let rotated=f.image(a.polar(strip,maps.Polar{..projection,rotation:90f64},res.size(9,5)));
    let output=maps.Polar{..maps.polar(),radius:0.8f64,rotation:-45f64};
    let flat=f.image(a.polar(coordinates(9,5),output,res.size(4,1)));
    return flat.raster.data==[25f64,41f64,21f64,5f64] && f.close(value.at_or(24,0f64),2.5f64,1e-10f64) &&
        f.close(value.at_or(40,0f64),1.5f64,1e-10f64) && f.close(value.at_or(20,0f64),2.5f64,1e-10f64) &&
        f.close(value.at_or(4,0f64),3.5f64,1e-10f64) && value.at_or(19,1f64)==0f64 &&
        rotated.raster.data.at_or(24,0f64)==4f64;
}
fn test_original_projective_trapezoid_identity_and_clip()->Bool {
    let source=coordinates(5,5);
    let identity=f.image(a.perspective(source,maps.perspective(),res.output()));
    let corners=maps.quad(g.pair(1f64,0f64),g.pair(4f64,0f64),g.pair(5f64,5f64),g.pair(0f64,5f64));
    let o=maps.Perspective{..maps.perspective(),corners:corners,units:"pixels"};
    let projected=f.image(a.perspective(source,o,res.output())).raster.data;
    let unclipped=f.image(a.perspective(source,maps.Perspective{..o,clip:false},res.output()));
    return projected.at_or(12,0f64)==18f64 && identity==source && projected.at_or(0,1f64)==0f64 &&
        projected.at_or(4,1f64)==0f64 && projected.at_or(20,0f64)==21f64 && projected.at_or(24,0f64)==25f64 &&
        unclipped.raster.data.at_or(0,0f64)!=0f64;
}
fn test_original_perspective_local_minification_varies_with_position()->Bool {
    let pattern=k.seq(4096).map(fn(i)=>f64_from_u32(rem_or(rem_or(i,64,0)+quot_or(i,64,0),2,0)));
    let wide=plane(64,64,pattern);
    let corners=maps.quad(g.pair(0.33f64,0f64),g.pair(0.67f64,0f64),g.pair(1f64,1f64),g.pair(0f64,1f64));
    let options=maps.Perspective{..maps.perspective(),corners:corners};
    let output=res.Output{..res.output(),mip:res.Mip.Auto("nearest")};
    let warped=f.image(a.perspective(wide,options,output)).raster.data;
    let last=warped.at_or(4064,0.5f64);
    return warped.at_or(32,0f64)==0.5f64 && (last==0f64 || last==1f64);
}
fn test_rejects_singular_affine_invalid_filter_and_excessive_extent()->Bool {
    let source=f.gray([0f64,1f64]);
    let matrix=maps.Affine{..maps.transform(),x:r.point(1f64,1f64,0f64),y:r.point(1f64,1f64,1f64)};
    let flat=maps.Affine{..maps.transform(),scale:g.pair(1f64,0f64)};
    let invalid=res.Output{..res.output(),mip:res.Mip.Auto("wrong")};
    let bias=res.Output{..res.output(),mip:res.Mip.Fixed(1f64),mipBias:0.1f64};
    let rgb=f.lift([0f64,0f64,0f64],3,g.settings("color"));
    return a.transform(source,matrix,res.output())==Err("Image transform matrix must be invertible") &&
        f.failed(a.transform(source,flat,res.output())) && f.failed(a.transform(source,maps.transform(),invalid)) &&
        f.failed(a.transform(source,maps.transform(),bias)) && f.failed(a.transform(source,maps.transform(),res.size(8193,1))) &&
        a.transform(rgb,maps.transform(),res.size(4096,4096))==Err("Image transform exceeds its working memory budget");
}
fn test_rejects_degenerate_crop_symmetry_and_perspective()->Bool {
    let source=coordinates(4,1);
    let tiny=maps.Crop{..maps.crop(),rect:Some(maps.rect(0f64,0f64,f64_from_bits(1),1f64))};
    let reversed=maps.Crop{..maps.crop(),rect:Some(maps.rect(0f64,0f64,-1f64,1f64))};
    let folded=maps.Symmetry{..maps.symmetry(),side:"center"};
    let outside=maps.Symmetry{..maps.symmetry(),pivot:g.pair(1.1f64,0f64)};
    let corners=maps.quad(g.pair(0f64,0f64),g.pair(1f64,1f64),g.pair(0f64,1f64),g.pair(1f64,0f64));
    let crossed=maps.Perspective{..maps.perspective(),corners:corners};
    return a.crop(source,tiny,res.output())==Err("Image crop grid is degenerate") &&
        f.failed(a.crop(source,reversed,res.output())) && f.failed(a.symmetry(source,folded,res.output())) &&
        f.failed(a.symmetry(source,outside,res.output())) && f.failed(a.perspective(source,crossed,res.output())) &&
        f.failed(a.polar(source,maps.Polar{..maps.polar(),radius:0f64},res.output())) &&
        f.failed(a.polar(source,maps.Polar{..maps.polar(),mode:"cartesian"},res.output()));
}
fn test_original_transform_crop_and_display_graph()->Bool {
    let source=f.image(g.uniform([1f64,0.5f64,0.1f64],5,3,g.settings("color")));
    let move=maps.Affine{..maps.transform(),offset:g.pair(1f64,0f64)};
    let shifted=f.value(a.runTransform(source,move,res.output()));
    let bounds=maps.Crop{..maps.crop(),rect:Some(maps.rect(2f64,0f64,2f64,3f64))};
    let trimmed=f.value(a.runCrop(shifted,bounds,res.output()));
    let result=color.runToDisplay(trimmed,None).fold(fn(v)=>v.value,fn(e)=>f.empty().raster);
    return result.width==2 && result.height==3 && trimmed.descriptor.intent=="color" &&
        result.data.at_or(0,0f64)==255f64 && result.data.at_or(1,0f64)==128f64 && result.data.at_or(2,0f64)==26f64;
}
fn test_spatial_runners_keep_source_contract_and_authored_geometry()->Bool {
    let source=coordinates(9,5);
    let circle=maps.Polar{..maps.polar(),radius:0.8f64,rotation:-45f64};
    let flat=f.value(a.runPolar(source,circle,res.size(4,1)));
    let reflected=f.value(a.runSymmetry(flat,maps.symmetry(),res.output()));
    let perspective=f.value(a.runPerspective(reflected,maps.perspective(),res.output()));
    return flat.raster.data==[25f64,41f64,21f64,5f64] &&
        reflected.raster.data==[25f64,41f64,41f64,25f64] && perspective==reflected && perspective.descriptor==source.descriptor;
}
