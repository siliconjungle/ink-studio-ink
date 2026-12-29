module Studio.GraphImageTests;
import "../src/graph_images.ink" as g;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn test_original_color_descriptor()->Bool {
    let raw=g.Raster{..g.raster(1,1,4,[16384f64,8192f64,0f64,32768f64]),storage:"unorm16"};
    let wrapped=f.image(g.declare(raw,g.Settings{..g.settings("color"),colorSpace:Some("display-p3"),alpha:Some("premultiplied")}));
    let extent=g.inspect(wrapped).fold(fn(v)=>v.extent,fn(e)=>g.Extent{width:0,height:0});
    let legacy=g.toRaster(wrapped).fold(fn(r)=>r,fn(e)=>g.raster(0,0,0,[]));
    return wrapped.descriptor.precision=="unorm16" && wrapped.descriptor.domain=="unit" &&
        extent==g.Extent{width:1,height:1} && legacy.colorSpace==Some("display-p3") &&
        legacy.data==raw.data && wrapped.raster==raw && g.valid(wrapped,Some("color"));
}
fn test_storage_mismatch_and_retagging()->Bool {
    let raw=f.p3().raster;
    let color=g.settings("color");
    let tagged=g.Raster{..raw,colorSpace:Some("display-p3")};
    let bad=g.declare(tagged,g.Settings{..color,colorSpace:Some("srgb")});
    let wrong=g.declare(raw,g.Settings{..color,precision:Some("float32")});
    return bad==Err("Graph image declaration cannot change an existing color space tag") &&
        wrong==Err("Graph image samples do not match float32 unit") &&
        f.failed(g.declare(raw,g.Settings{..color,tiling:g.edges("bogus","clamp")})) &&
        g.valid(f.image(g.declare(tagged,color)),Some("color"));
}
fn test_original_portable_float32()->Bool {
    let raw=g.raster(1,1,3,[-0.6f64,0.25f64,1f64]);
    let signed=f.image(g.declare(raw,g.Settings{..g.settings("normal"),precision:Some("float32")}));
    let portable=g.Image{..signed,raster:g.Raster{..signed.raster,storage:"array"}};
    let changed=g.Image{..signed,raster:raw};
    return signed.descriptor.layout=="xyz" && signed.descriptor.domain=="signed-unit" &&
        signed.raster.data.at_or(0,0f64)==m.fround(-0.6f64) && g.valid(portable,None) &&
        g.valid(changed,None)==false && !g.valid(signed,Some("color"));
}
fn test_extent_shape_and_pivot_limits()->Bool {
    let data=g.settings("data");
    let raw=g.infer(1,2,[0f64,1f64,2f64,3f64]);
    let badPivot=g.Raster{..raw,pivot:Some(g.pair(0f64,m.infinity()))};
    return g.valid(f.image(g.declare(raw,data)),None) &&
        f.failed(g.declare(g.Raster{..raw,channels:3},data)) && f.failed(g.declare(badPivot,data)) &&
        f.failed(g.declare(g.Raster{..raw,width:0},data)) && f.failed(g.declare(g.raster(1,1,1,[m.nan()]),data)) &&
        g.dimensions(8192,2048) && !g.dimensions(8192,2049) && !g.dimensions(8193,1);
}
fn test_invalid_typed_image_rejected_at_adapters()->Bool {
    let image=f.gray([0f64]);
    let bad=g.Image{..image,version:2};
    return !g.valid(bad,None) && !g.valid(g.Image{..image,format:"unknown"},None) &&
        g.inspect(bad)==Err("Expected a valid typed image") && g.toRaster(bad)==Err("Expected a valid typed image") &&
        !g.valid(g.Image{..image,descriptor:g.Descriptor{..image.descriptor,domain:"unit"}},None);
}
fn test_grayscale_requires_valid_unitless_scalar()->Bool {
    let raw=g.raster(2,1,1,[0f64,4f64]);
    let measured=f.image(g.declare(raw,g.Settings{..g.settings("data"),units:Some("mm")}));
    let mixed=f.image(g.declare(g.raster(1,1,2,raw.data),g.settings("data")));
    let good=f.mask([0f64,1f64]);
    return g.validGray(f.image(g.declare(raw,g.settings("data")))) && g.validGray(good) &&
        !g.validGray(measured) && !g.validGray(mixed) && !g.validGray(g.Image{..good,raster:raw}) &&
        g.declare(raw,g.settings("mask"))==Err("Graph image samples do not match float64 unit");
}
fn test_height_units_and_utf16_boundary()->Bool {
    let raw=g.raster(1,1,1,[0f64]);
    let height=g.settings("height");
    let prefix="01234567890123456789012345678901234567890123456789012345678912";
    let unit=string_concat(prefix,"🌫");
    let accepted=g.Settings{..height,units:Some(unit)};
    return g.valid(f.image(g.declare(raw,accepted)),Some("height")) && f.failed(g.declare(raw,height)) &&
        f.failed(g.declare(raw,g.Settings{..accepted,precision:Some("unorm16")})) &&
        f.failed(g.declare(raw,g.Settings{..height,units:Some(string_concat(unit,"x"))})) &&
        f.failed(g.declare(raw,g.Settings{..height,units:Some("mm　")})) &&
        f.failed(g.declare(raw,g.Settings{..height,units:Some(" px")}));
}
fn test_pitch_seed_normal_metadata()->Bool {
    let raw=g.raster(1,1,3,[0f64,0f64,1f64]);
    let d=g.Settings{..g.settings("normal"),normalSpace:Some("tangent"),normalOrientation:Some("directx"),
        materialSeed:Some(-9007199254740991f64),pixelPitchMm:Some(g.pair(1f64,0.2f64))};
    return g.valid(f.image(g.declare(raw,d)),Some("normal")) &&
        f.failed(g.declare(raw,g.Settings{..d,normalSpace:Some("world")})) &&
        f.failed(g.declare(raw,g.Settings{..d,materialSeed:Some(9007199254740992f64)})) &&
        f.failed(g.declare(raw,g.Settings{..d,materialSeed:Some(0.1f64)})) &&
        f.failed(g.declare(raw,g.Settings{..d,pixelPitchMm:Some(g.pair(0f64,1f64))})) &&
        f.failed(g.declare(raw,g.Settings{..d,intent:"color"}));
}
fn test_unorm_and_alpha_domains()->Bool {
    let raw=g.raster(1,1,4,[255f64,0f64,0f64,128f64]);
    let s=g.Settings{..g.settings("color"),precision:Some("unorm8"),alpha:Some("premultiplied")};
    let data=g.Settings{..g.settings("data"),precision:Some("unorm8")};
    return f.failed(g.declare(raw,s)) && f.failed(g.declare(g.raster(1,1,1,[1.5f64]),data)) &&
        f.failed(g.declare(g.raster(1,1,1,[256f64]),data)) && f.failed(g.declare(g.raster(1,1,1,[-1f64]),data)) &&
        f.failed(g.declare(raw,g.Settings{..s,alpha:Some("none")})) &&
        f.failed(g.declare(raw,g.Settings{..s,domain:Some("finite")}));
}
fn test_uniform_original_scalar_promotion()->Bool {
    let signed=g.Settings{..g.settings("height"),units:Some("art-px")};
    let first=f.image(g.uniform([-2.75f64],3,2,signed));
    let changed=f.image(g.uniform([7.25f64],3,2,signed));
    let gray=f.image(g.uniform([0.375f64],3,2,g.Settings{..g.settings("data"),precision:Some("unorm16")}));
    return changed.raster.data.at_or(0,0f64)==7.25f64 && first.raster.data.at_or(0,0f64)==-2.75f64 &&
        gray.raster.data==[24576f64,24576f64,24576f64,24576f64,24576f64,24576f64] &&
        first.raster.width==3 && first.raster.height==2 && g.valid(first,Some("height"));
}
fn test_uniform_encoded_and_hdr_pixels()->Bool {
    let color=g.Settings{..g.settings("color"),precision:Some("unorm8")};
    let rgb=f.image(g.uniform([1f64,0.5f64,0.25f64],3,2,color));
    let rgba=g.Settings{..color,layout:Some("rgba"),alpha:Some("premultiplied")};
    let premul=f.image(g.uniform([0.5f64,0.25f64,0.125f64,0.5f64],3,2,rgba));
    let hdr=g.Settings{..color,layout:Some("rgba"),precision:Some("float32"),colorSpace:Some("srgb-linear")};
    let result=f.image(g.uniform([4f64,0.375f64,-0.25f64,0.625f64],3,2,hdr));
    return length(rgb.raster.data)==18 && rgb.raster.data.drop(15)==[255f64,128f64,64f64] &&
        g.valid(premul,Some("color")) && premul.raster.data.drop(20)==[128f64,64f64,32f64,128f64] &&
        g.valid(result,Some("color")) && result.raster.data.drop(20)==[4f64,0.375f64,-0.25f64,0.625f64];
}
fn test_uniform_rejects_raw_bytes_overflow_extent_and_bad_tuple()->Bool {
    let mask=g.Settings{..g.settings("mask"),precision:Some("unorm8")};
    let single=g.Settings{..g.settings("data"),precision:Some("float32")};
    let rgba=g.Settings{..g.settings("color"),layout:Some("rgba")};
    return g.uniform([255f64],1,1,mask)==Err("Image sample 255 is outside [0, 1]") &&
        g.uniform([1e40f64],1,1,single)==Err("Image sample exceeds float32 range") &&
        g.uniform([0.5f64],8192,8192,mask)==Err("Uniform image extent exceeds the raster budget") &&
        g.uniform([1f64,0f64,0f64],1,1,rgba)==Err("Uniform rgba image needs 4 finite sample values") &&
        f.failed(g.uniform([0f64],0,1,mask)) && f.failed(g.uniform([m.infinity()],1,1,single));
}
fn test_uniform_premultiplied_before_and_after_rounding()->Bool {
    let s=g.Settings{..g.settings("color"),layout:Some("rgba"),alpha:Some("premultiplied")};
    let linear=g.Settings{..s,colorSpace:Some("srgb-linear"),precision:Some("float32")};
    return f.failed(g.uniform([0.7f64,0f64,0f64,0.5f64],1,1,s)) &&
        f.failed(g.uniform([1f64,0f64,0f64,0f64],1,1,linear)) &&
        g.uniform([1f64,0f64,0f64,1e-50f64],1,1,linear)==Err("Uniform image samples do not match its alpha encoding");
}
