module Studio.GraphImageBlendTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_blend.ink" as b;
import "../src/graph_images_color.ink" as color;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn mode(name:String,clamp:String,opacity:f64)->b.Options {
    return b.Options{..b.options(),mode:name,clamp:clamp,opacity:opacity};
}
fn rgb(v:List<f64>)->g.Image {
    let layout=if length(v)==4 {"rgba"} else {"rgb"};
    return f.image(g.uniform(v,1,1,g.Settings{..g.settings("color"),layout:Some(layout),colorSpace:Some("srgb-linear")}));
}
fn premul(image:g.Image)->g.Image {
    return f.image(color.convert(image,color.Target{..color.target("color"),alpha:Some("premultiplied")},color.strict()));
}
fn samples(a:g.Image,z:g.Image,o:b.Options)->List<f64> {return f.image(b.blend(a,z,o)).raster.data;}
fn test_original_designer_modes_on_scalar_planes()->Bool {
    let back=f.gray([0.25f64,0.75f64,0.5f64]);
    let front=f.gray([0.75f64,0.25f64,0.5f64]);
    let names=["copy","add","subtract","multiply","addSub","max","min","switch","divide","overlay","screen","softLight"];
    let expected=[[0.75f64,0.25f64,0.5f64],[1f64,1f64,1f64],[0f64,0.5f64,0f64],[0.1875f64,0.1875f64,0.25f64],
        [0.5f64,0.5f64,0.5f64],[0.75f64,0.75f64,0.5f64],[0.25f64,0.25f64,0.5f64],[0.75f64,0.25f64,0.5f64],
        [1f64/3f64,1f64,1f64],[0.375f64,0.625f64,0.5f64],[0.8125f64,0.8125f64,0.75f64],[0.375f64,0.65625f64,0.5f64]];
    var i:u32=0;
    var valid:Bool=true;
    for name in names {
        let out=f.image(b.blend(back,front,mode(name,"mode",1f64)));
        if !f.near(out.raster.data,expected.at_or(i,[]),1e-12f64) {valid=false;}
        i=i+1;
    }
    return valid && i==12;
}
fn test_original_byte_formulas_for_all_legacy_pairs()->Bool {
    let back=f.bytes(4,[44f64,115f64,203f64,255f64]);
    let front=f.bytes(4,[180f64,94f64,78f64,255f64]);
    let names=["copy","add","subtract","multiply","max","min","overlay","screen","softLight","hardLight","difference","exclusion"];
    // Exact R.blend results from ee23e527, including the normal, lighten and darken legacy names.
    let expected=[[126f64,102f64,128f64,255f64],[152f64,171f64,234f64,255f64],[18f64,59f64,156f64,255f64],
        [36f64,71f64,118f64,255f64],[126f64,115f64,203f64,255f64],[44f64,102f64,128f64,255f64],
        [55f64,97f64,191f64,255f64],[133f64,146f64,213f64,255f64],[59f64,105f64,193f64,255f64],
        [96f64,97f64,156f64,255f64],[99f64,59f64,156f64,255f64],[115f64,121f64,175f64,255f64]];
    let result=names.map(fn(name)=>f.image(b.blend(back,front,mode(name,"auto",0.6f64))).raster.data);
    return result==expected;
}
fn test_original_masked_crop_and_pixel_centers()->Bool {
    let back=f.image(g.uniform([0.25f64],4,4,g.settings("data")));
    let front=f.image(g.uniform([0.75f64],4,4,g.settings("data")));
    let data=[255f64,255f64,255f64,255f64,255f64,255f64,128f64,255f64,255f64,0f64,255f64,255f64,255f64,255f64,255f64,255f64];
    let mask=f.image(g.declare(g.Raster{..g.raster(4,4,1,data),storage:"unorm8"},g.settings("mask")));
    let crop=b.Crop{left:0.375f64,right:0.875f64,top:0.375f64,bottom:0.875f64};
    let mixed=f.image(b.blend(back,front,b.Options{..b.options(),mask:Some(mask),crop:crop,opacity:0.5f64}));
    let expected=buffer_fill(16,0.25f64).set(5,0.5f64).set(6,0.25f64+0.25f64*128f64/255f64).set(10,0.5f64).freeze();
    let minus=samples(back,front,mode("subtract","auto",1f64));
    return f.near(mixed.raster.data,expected,1e-12f64) && minus==buffer_fill(16,-0.5f64).freeze() &&
        b.blend(back,front,mode("switch","auto",0f64))==Ok(back) &&
        b.blend(back,front,mode("switch","auto",1f64))==Ok(front);
}
fn test_original_associated_source_and_ignore_compositing()->Bool {
    let back=rgb([1f64,0f64,0f64,0.5f64]);
    let front=rgb([0f64,0f64,1f64,0.5f64]);
    let o=b.Options{..b.options(),opacity:0.5f64};
    let straight=f.image(b.blend(back,front,b.Options{..o,alpha:"straight"}));
    let ignore=samples(back,front,b.Options{..o,alpha:"ignore"});
    let premultiplied=f.image(b.blend(premul(back),premul(front),b.Options{..o,alpha:"premultiplied"}));
    return premultiplied.descriptor.alpha=="premultiplied" &&
        f.near(straight.raster.data,[0.6f64,0f64,0.4f64,0.625f64],1e-12f64) &&
        ignore==[0.5f64,0f64,0.5f64,0.5f64] && premultiplied.raster.data==[0.375f64,0f64,0.25f64,0.625f64] &&
        samples(back,premul(front),o)==straight.raster.data &&
        f.near(samples(back,front,mode("multiply","auto",1f64)),[1f64/3f64,0f64,1f64/3f64,0.75f64],1e-12f64);
}
fn test_transparency_hidden_rgb_and_alpha_promotion()->Bool {
    let back=rgb([1f64,0f64,0f64,0.5f64]);
    let front=rgb([0f64,0f64,1f64,0.5f64]);
    let hidden=rgb([0f64,0.25f64,1f64,0f64]);
    let promoted=f.image(b.blend(rgb([1f64,0f64,0f64]),front,b.options()));
    return b.blend(back,hidden,b.options())==Ok(back) &&
        samples(back,hidden,b.Options{..b.options(),alpha:"ignore"})==[0f64,0.25f64,1f64,0.5f64] &&
        samples(hidden,front,mode("multiply","auto",1f64))==[0f64,0f64,1f64,0.5f64] &&
        promoted.raster.data==[0.5f64,0f64,0.5f64,1f64] && promoted.descriptor.layout=="rgba" &&
        f.failed(b.blend(back,premul(front),b.Options{..b.options(),alpha:"straight"}));
}
fn test_original_range_policies_before_and_after_mix()->Bool {
    let back=f.gray([0.75f64,0.25f64,0f64]);
    let front=f.gray([0.75f64,0.75f64,0f64]);
    let unit=f.image(g.declare(g.raster(1,1,1,[204f64]),g.Settings{..g.settings("data"),precision:Some("unorm8")}));
    let limited=f.image(b.blend(unit,unit,mode("add","auto",0.5f64)));
    return limited.raster.data==[230f64] && samples(back,front,mode("add","auto",0.5f64))==[1.125f64,0.625f64,0f64] &&
        samples(back,front,mode("add","mode",0.5f64))==[0.875f64,0.625f64,0f64] &&
        samples(back,front,mode("add","output",0.5f64))==[1f64,0.625f64,0f64] &&
        samples(back,front,mode("subtract","none",0.5f64))==[0.375f64,-0.125f64,0f64] &&
        samples(back,front,mode("subtract","mode",0.5f64))==[0.375f64,0.125f64,0f64] &&
        samples(back,front,mode("subtract","output",0.5f64))==[0.375f64,0f64,0f64] &&
        f.failed(b.blend(unit,unit,mode("add","none",1f64)));
}
fn test_divide_zero_and_outside_crop_preserve_inactive_pixels()->Bool {
    let back=f.gray([0.75f64,0.25f64,0f64]);
    let zeros=f.gray([0f64,0f64,0f64]);
    let hdr=rgb([3.5f64,-0.125f64,0.5f64,0.75f64]);
    let outside=b.Options{..mode("add","output",1f64),crop:b.Crop{..b.crop(),right:0f64}};
    return samples(back,zeros,mode("divide","mode",1f64))==[1f64,1f64,0f64] &&
        b.blend(back,zeros,mode("divide","auto",1f64))==Err("Image conversion needs finite samples") &&
        b.blend(back,zeros,mode("divide","auto",0f64))==Ok(back) && b.blend(hdr,hdr,outside)==Ok(hdr);
}
fn test_original_height_node_retains_background_metadata()->Bool {
    let d=g.Settings{..g.settings("height"),precision:Some("float32"),units:Some("art-px"),tiling:g.edges("wrap","clamp"),
        sampling:"linear",pixelPitchMm:Some(g.pair(0.5f64,1f64)),materialSeed:Some(12f64)};
    let background=f.image(g.uniform([-2f64],2,1,d));
    let foreground=f.image(g.uniform([4f64],2,1,d));
    let relief=f.value(b.runBlend(background,foreground,b.Options{..b.options(),opacity:0.25f64}));
    return relief.raster.data==[-0.5f64,-0.5f64] && relief.descriptor==background.descriptor &&
        relief.descriptor.precision=="float32" && g.valid(relief,Some("height"));
}
fn test_invalid_crop_modes_opacity_mask_and_alignment()->Bool {
    let a=f.gray([0.1f64,0.2f64]);
    let crop=b.Crop{..b.crop(),left:0.8f64,right:0.6f64};
    return b.runBlend(a,a,b.Options{..b.options(),crop:crop})==Err("Image blend crop needs ordered edges from 0 to 1") &&
        b.blend(a,a,b.Options{..b.options(),mask:Some(a)})==Err("Expected a valid typed mask image") &&
        b.blend(a,a,b.Options{..b.options(),mask:Some(f.mask([1f64]))})==Err("Image blend opacity mask must match the image extent") &&
        f.failed(b.blend(a,a,mode("power","auto",1f64))) && f.failed(b.blend(a,a,mode("copy","auto",m.nan()))) &&
        f.failed(b.blend(a,f.gray([0f64]),b.options())) && f.failed(b.blend(a,f.mask([0f64,1f64]),b.options()));
}
