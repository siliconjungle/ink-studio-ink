module Studio.GraphImageColorTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_color.ink" as c;
import "../src/graph_images_ports.ink" as ports;
import "../src/js_math.ink" as m;
import "../src/js_number.ink" as number;
import "graph_images_fixtures.ink" as f;

fn raster(value:Result<g.Raster,String>)->g.Raster {return value.fold(fn(r)=>r,fn(e)=>g.raster(0,0,0,[]));}
fn conversion(value:Result<c.Conversion,String>)->c.Conversion {
    return value.fold(fn(out)=>out,fn(e)=>c.Conversion{value:f.empty(),materialClips:[]});
}
fn plan(value:Result<ports.Plan,String>)->ports.Plan {
    return value.fold(fn(p)=>p,fn(e)=>ports.Plan{operation:"",inputs:[],outputs:[]});
}
fn hdr()->g.Image {
    let raw=g.raster(2,1,4,[2f64,-0.125f64,0.25f64,0.5f64,0.25f64,0.125f64,0.0625f64,0.25f64]);
    let spec=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear"),alpha:Some("premultiplied"),
        tiling:g.edges("wrap","clamp"),sampling:"linear",pixelPitchMm:Some(g.pair(0.4f64,0.8f64)),materialSeed:Some(53f64)};
    return f.image(g.declare(g.Raster{..raw,pivot:Some(g.pair(1.5f64,0.25f64))},spec));
}
fn straightTarget()->c.Target {return c.Target{..c.target("color"),precision:Some("float32"),alpha:Some("straight")};}
fn unorm()->c.Target {return c.Target{..c.target("color"),precision:Some("unorm8"),colorSpace:Some("srgb-linear")};}
fn clamp()->c.Options {return c.Options{..c.strict(),outOfRange:"clamp"};}
fn test_original_display_p3_premultiplied_at_both_depths()->Bool {
    let image=f.p3();
    let eight=raster(c.toDisplay(image,"clamp"));
    let sixteen=raster(c.displaySamples(image,16,"clamp"));
    return eight.data==[137f64,59f64,0f64,128f64] && sixteen.data==[35247f64,15213f64,0f64,32768f64] &&
        sixteen.colorSpace==Some("srgb") && sixteen.storage=="unorm16" && eight.storage=="unorm8" &&
        c.displaySamples(image,8,"error").fold(fn(x)=>false,fn(e)=>true);
}
fn test_original_display_adapter_preserves_native_srgb()->Bool {
    let data=[73f64,127f64,163f64];
    let raw=g.raster(1,1,3,data);
    let source=f.image(g.declare(raw,g.Settings{..g.settings("color"),precision:Some("unorm8")}));
    let display=c.runToDisplay(source,None).fold(fn(v)=>v.value,fn(e)=>g.raster(0,0,0,[]));
    return display.data==raw.data && display.colorSpace==Some("srgb") && display.channels==3;
}
fn test_display_rejects_invalid_contract_and_range()->Bool {
    let image=f.p3();
    return c.displaySamples(image,12,"clamp")==Err("Display output needs 8 or 16 bits and clamp or error range handling") &&
        c.toDisplay(image,"preserve")==Err("Display output needs 8 or 16 bits and clamp or error range handling") &&
        c.runToDisplay(f.gray([0f64]),None)==Err("Expected a valid typed color image");
}
fn test_original_linear_luminance_height_mapping()->Bool {
    let raw=g.Raster{..g.raster(2,1,4,[128f64,128f64,128f64,255f64,128f64,128f64,128f64,255f64]),storage:"unorm8"};
    let image=f.image(g.declare(raw,g.Settings{..g.settings("color"),tiling:g.edges("wrap","clamp"),sampling:"linear"}));
    let resized=f.image(g.resize(image,2,1));
    let relief=f.value(c.runToHeight(resized,c.Relief{..c.relief(5f64),offset:-0.5f64}));
    let height=relief.raster.data.at_or(0,0f64);
    return m.abs(height-(0.21586050011389926f64*5f64-0.5f64))<1e-12f64 &&
        relief.descriptor.units=="art-px" && relief.descriptor.tiling==image.descriptor.tiling &&
        relief.descriptor.sampling=="linear" && relief.descriptor.precision=="float64" && g.valid(relief,Some("height"));
}
fn test_original_precise_unorm16_height_ramp()->Bool {
    let data=[30001f64,30001f64,30001f64,65535f64,30002f64,30002f64,30002f64,65535f64];
    let input=g.Raster{..g.raster(2,1,4,data),storage:"unorm16"};
    let image=f.image(g.declare(input,g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")}));
    let height=f.image(c.toHeight(image,c.relief(65535f64)));
    let rounded=height.raster.data.map(fn(x)=>number.round(x));
    return rounded==[30001f64,30002f64] && image.descriptor.precision=="unorm16";
}
fn test_height_scalar_channel_and_physical_metadata()->Bool {
    let image=hdr();
    let red=f.image(c.toHeight(image,c.Relief{..c.relief(-2f64),channel:"r",units:"mm"}));
    let alpha=f.image(c.toHeight(image,c.Relief{..c.relief(1f64),channel:"alpha"}));
    let mask=f.image(g.uniform([0.5f64],2,1,g.Settings{..g.settings("mask"),precision:Some("unorm8")}));
    let scalar=f.image(c.toHeight(mask,c.relief(255f64)));
    return red.raster.data==[-8f64,-2f64] && alpha.raster.data==[0.5f64,0.25f64] &&
        scalar.raster.data==[128f64,128f64] && red.raster.pivot==image.raster.pivot &&
        red.descriptor.units=="mm" && red.descriptor.materialSeed==Some(53f64) &&
        red.descriptor.pixelPitchMm==image.descriptor.pixelPitchMm;
}
fn test_height_rejects_extra_channels_missing_units_and_overflow()->Bool {
    let scalar=f.gray([1e308f64]);
    let pair=f.image(g.declare(g.raster(1,1,2,[1f64,1f64]),g.settings("data")));
    return c.toHeight(scalar,c.relief(10f64))==Err("Height conversion produced a nonfinite sample") &&
        c.toHeight(pair,c.relief(1f64))==Err("Height conversion needs RGB(A) or one scalar channel") &&
        f.failed(c.toHeight(scalar,c.Relief{..c.relief(1f64),channel:"b"})) &&
        f.failed(c.toHeight(scalar,c.Relief{..c.relief(1f64),units:""})) &&
        f.failed(c.toHeight(scalar,c.relief(m.infinity())));
}
fn test_original_hdr_conversion_preserves_alignment_and_requires_clamping()->Bool {
    let source=hdr();
    let straight=f.image(c.convert(source,straightTarget(),c.strict()));
    let clipped=f.image(c.convert(straight,unorm(),clamp()));
    return clipped.raster.data==[255f64,0f64,128f64,128f64,255f64,128f64,64f64,64f64] &&
        straight.raster.data==[4f64,-0.25f64,0.5f64,0.5f64,1f64,0.5f64,0.25f64,0.25f64] &&
        straight.raster.pivot==source.raster.pivot && straight.descriptor.tiling==source.descriptor.tiling &&
        straight.descriptor.sampling==source.descriptor.sampling && straight.descriptor.pixelPitchMm==source.descriptor.pixelPitchMm &&
        straight.descriptor.materialSeed==source.descriptor.materialSeed && f.failed(c.convert(straight,unorm(),c.strict()));
}
fn test_original_convert_drop_alpha_acknowledgment_and_luminance()->Bool {
    let source=f.image(c.convert(hdr(),straightTarget(),c.strict()));
    let rgb=c.Target{..c.target("color"),layout:Some("rgb")};
    let data=f.image(c.convert(source,c.target("data"),c.Options{..c.strict(),dropAlpha:true}));
    let image=f.image(g.uniform([1f64,0.5f64,0f64],1,1,g.settings("color")));
    let decode=f.image(c.convert(image,c.target("data"),c.strict()));
    return c.convert(source,rgb,c.strict())==Err("Image conversion would discard coverage. Set dropAlpha to acknowledge it.") &&
        m.abs(data.raster.data.at_or(0,0f64)-(4f64*0.2126f64-0.25f64*0.7152f64+0.5f64*0.0722f64))<1e-7f64 &&
        m.abs(decode.raster.data.at_or(0,0f64)-(0.2126f64+0.7152f64*0.21404114048223255f64))<1e-12f64;
}
fn test_original_scalar_expansion_and_incompatible_units()->Bool {
    let gray=f.image(g.uniform([0.25f64],2,1,g.Settings{..g.settings("data"),precision:Some("unorm16")}));
    let dest=c.Target{..c.target("color"),layout:Some("rgba"),precision:Some("float64")};
    let opaque=f.image(c.convert(gray,dest,c.strict()));
    let q=16384f64/65535f64;
    let measured=f.image(g.declare(g.raster(1,1,1,[1f64]),g.Settings{..g.settings("data"),units:Some("mm")}));
    return opaque.raster.data==[q,q,q,1f64,q,q,q,1f64] && opaque.descriptor.colorSpace=="srgb-linear" &&
        c.convert(gray,c.target("height"),c.strict())==Err("Image conversion needs compatible layouts and units. Use image.toHeight for relief.") &&
        f.failed(c.convert(measured,dest,c.strict())) && f.failed(c.convert(gray,dest,c.Options{..c.strict(),outOfRange:"ignore"}));
}
fn test_underflowed_associated_alpha_zeros_entire_pixel()->Bool {
    let options=g.Settings{..g.settings("color"),layout:Some("rgba"),colorSpace:Some("srgb-linear"),alpha:Some("premultiplied")};
    let near=f.image(g.uniform([8e-40f64,-0.25f64,0f64,f64_from_bits(1)],1,1,options));
    let dest=c.Target{..c.target("color"),precision:Some("float32")};
    let attenuated=f.image(c.convert(near,dest,c.strict()));
    return attenuated.raster.data==[0f64,0f64,0f64,0f64] && g.valid(attenuated,None);
}
fn test_convert_preserves_native_normal_sign_and_channel_convention()->Bool {
    let raw=g.raster(1,1,4,[25f64,90f64,212f64,47f64]);
    let image=f.image(g.declare(raw,g.Settings{..g.settings("normal"),precision:Some("unorm8"),normalOrientation:Some("opengl")}));
    let dest=c.Target{..c.target("normal"),precision:Some("float64")};
    let signed=f.image(c.convert(image,dest,c.strict()));
    let back=f.image(c.convert(signed,c.Target{..dest,precision:Some("unorm16")},c.strict()));
    return back.raster.data==[6425f64,23130f64,54484f64,12079f64] && signed.descriptor.normalOrientation==Some("opengl") &&
        c.convert(image,c.Target{..dest,alpha:Some("none")},c.strict())==Err("Non-color image conversion must keep its alpha convention") &&
        c.convert(image,c.target("normal"),c.strict())==Ok(image);
}
fn test_conversion_node_reports_only_requested_unassociated_clip_bounds()->Bool {
    let compiled=plan(c.specializeConvert(ports.node(g.settings("color"))));
    let marked=conversion(c.runConvert(compiled,hdr(),unorm(),clamp(),true));
    let plain=conversion(c.runConvert(compiled,hdr(),unorm(),clamp(),false));
    let measured=conversion(c.measured(hdr(),unorm(),clamp()));
    return marked.value.raster.data==[128f64,0f64,64f64,128f64,64f64,32f64,16f64,64f64] &&
        marked.materialClips==[c.Clip{pixel:0,low:-0.25f64,high:4f64}] && measured==marked &&
        plain.materialClips==[] && plain.value==marked.value && compiled.outputs==[ports.port("value","colorImage")];
}
fn test_conversion_node_rejects_link_and_encodes_srgb()->Bool {
    let invalid=ports.Node{inputs:ports.Binding.Link("descriptor"),params:ports.Binding.Missing};
    let s=g.Settings{..g.settings("color"),layout:Some("rgb"),colorSpace:Some("srgb")};
    let compiled=plan(c.specializeConvert(ports.node(s)));
    let dest=c.Target{..c.target("color"),layout:s.layout,colorSpace:s.colorSpace};
    let rgb=conversion(c.runConvert(compiled,f.gray([0.25f64,0.25f64]),dest,c.strict(),false));
    let display=raster(c.toDisplay(rgb.value,"clamp"));
    return display.data==[137f64,137f64,137f64,137f64,137f64,137f64] &&
        c.specializeConvert(invalid)==Err("image.convert needs a literal descriptor with an image intent");
}
