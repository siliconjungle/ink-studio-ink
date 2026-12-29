module Studio.GraphImageFilterTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_filters.ink" as a;
import "../src/graph_images_color.ink" as color;
import "../src/graph_images_ports.ink" as ports;
import "../src/portimages_core.ink" as k;
import "graph_images_fixtures.ink" as f;

fn test_original_gaussian_borders_and_separability()->Bool {
    let source=f.gray([1f64,0f64,0f64]);
    let kernel=a.Gaussian{radius:1,sigma:Some(1f64)};
    let tiled=f.image(a.gaussianBlur(source,kernel,a.Options{..a.options(),border:g.border("wrap")}));
    let uOnly=g.Border{u:Some("transparent"),v:None};
    let transparent=f.image(a.gaussianBlur(source,kernel,a.Options{..a.options(),border:uOnly}));
    let clamped=f.image(a.gaussianBlur(source,kernel,a.options()));
    let gain=0.274068619061197f64;
    let center=1f64-2f64*gain;
    return f.near(tiled.raster.data,[center,gain,gain],1e-12f64) &&
        f.near(transparent.raster.data,[center,gain,0f64],1e-12f64) &&
        f.near(clamped.raster.data,[center+gain,gain,0f64],1e-12f64) &&
        tiled.descriptor.tiling==source.descriptor.tiling;
}
fn test_original_gaussian_identity_and_reencoding()->Bool {
    let s=g.Settings{..g.settings("data"),precision:Some("unorm16"),pixelPitchMm:Some(g.pair(0.5f64,0.75f64))};
    let raw=g.Raster{..g.raster(2,1,1,[30001f64,30002f64]),pivot:Some(g.pair(0.5f64,1f64))};
    let source=f.image(g.declare(raw,s));
    let result=f.image(a.gaussianBlur(source,a.gaussian(2),a.Options{..a.options(),precision:Some("float64")}));
    let recoded=f.image(a.gaussianBlur(source,a.gaussian(0),a.Options{..a.options(),precision:Some("float32")}));
    let disabled=f.image(a.gaussianBlur(source,a.gaussian(2),a.Options{..a.options(),intensity:0f64}));
    return f.image(a.gaussianBlur(source,a.gaussian(0),a.options()))==source && disabled==source &&
        result.descriptor.precision=="float64" && result.descriptor.pixelPitchMm==s.pixelPitchMm &&
        result.raster.pivot==raw.pivot && recoded.descriptor.precision=="float32" &&
        f.near(recoded.raster.data,[30001f64/65535f64,30002f64/65535f64],1e-7f64);
}
fn impulse(at:u32)->g.Image {
    let data=k.seq(25).map(fn(i)=>if i==at {1f64} else {0f64});
    return f.image(g.declare(g.raster(5,5,1,data),g.settings("data")));
}
fn test_original_directional_and_rotated_gaussian_axes()->Bool {
    let source=impulse(12);
    let row=a.Line{radius:1f64,angle:0f64,samples:3};
    let h=f.image(a.directionalBlur(source,row,a.options())).raster.data;
    let v=f.image(a.directionalBlur(source,a.Line{..row,angle:90f64},a.options())).raster.data;
    let axes=a.Axes{..a.axes(),along:2,across:0,angle:90f64};
    let along=f.image(a.anisotropicBlur(source,axes,a.options())).raster.data;
    let both=f.image(a.anisotropicBlur(source,a.Axes{..a.axes(),along:2},a.options()));
    let gaussian=f.image(a.gaussianBlur(source,a.gaussian(2),a.options()));
    return h.at_or(11,0f64)==1f64/3f64 && h.at_or(7,1f64)==0f64 && v.at_or(7,0f64)==1f64/3f64 &&
        v.at_or(11,1f64)==0f64 && along.at_or(2,0f64)>0f64 && along.at_or(7,0f64)>along.at_or(2,1f64) &&
        along.at_or(12,0f64)>along.at_or(7,1f64) && along.at_or(11,1f64)==0f64 && both==gaussian;
}
fn test_original_radial_spin_and_zoom_preserve_center()->Bool {
    let source=impulse(13);
    let opts=a.Radial{..a.radial(),radius:2f64,samples:9};
    let spin=f.image(a.radialBlur(source,opts,a.options()));
    let zoom=f.image(a.radialBlur(source,a.Radial{..opts,mode:"zoom"},a.options()));
    return spin.raster.data!=zoom.raster.data && spin.raster.data.at_or(12,1f64)==0f64 &&
        zoom.raster.data.at_or(12,1f64)==0f64 && spin.raster.data.at_or(8,0f64)>0f64 &&
        zoom.raster.data.at_or(14,0f64)>0f64;
}
fn test_original_variable_blur_support_and_fractional_map()->Bool {
    let source=f.gray([0f64,0f64,1f64,0f64,0f64]);
    let zero=f.mask([0f64,0f64,0f64,0f64,0f64]);
    let full=f.mask([1f64,1f64,1f64,1f64,1f64]);
    let mixed=f.mask([0f64,0f64,0.5f64,1f64,0f64]);
    let kernel=a.gaussian(2);
    let maximum=f.image(a.gaussianBlur(source,kernel,a.options()));
    let result=f.image(a.variableBlur(source,mixed,kernel,a.options()));
    return f.image(a.variableBlur(source,zero,kernel,a.options()))==source &&
        f.image(a.variableBlur(source,full,kernel,a.options()))==maximum &&
        result.raster.data.at_or(1,1f64)==0f64 &&
        f.near(result.raster.data,[0f64,0f64,0.6468212888974806f64,0.2442013420032333f64,0f64],1e-12f64);
}
fn test_variable_blur_validates_samples_alignment_and_budgets()->Bool {
    let source=f.gray([0f64,1f64]);
    let bad=f.gray([0f64,2f64]);
    let kernel=a.gaussian(2);
    let visits=1f64+33f64*33f64*4f64;
    let grid=g.grid(256,256,1,g.edges("clamp","clamp"));
    let huge=g.grid(4096,4096,4,g.edges("wrap","wrap"));
    return f.failed(a.variableBlur(source,bad,kernel,a.options())) &&
        f.failed(a.variableBlur(source,f.gray([1f64]),kernel,a.options())) &&
        f.failed(a.variableBlur(source,source,a.gaussian(17),a.options())) &&
        f.failed(a.variableBlur(source,f.height([0f64,1f64],"mm"),kernel,a.options())) &&
        a.checkWork(grid,"float64",visits,2)==Err("Material filter exceeds its sample budget") &&
        a.checkWork(huge,"float64",1f64,3)==Err("Material filter exceeds its working memory budget");
}
fn test_original_linear_light_and_associated_coverage()->Bool {
    let row=a.Line{radius:0.5f64,samples:2,angle:0f64};
    let rgb=f.lift([0f64,0f64,0f64,1f64,1f64,1f64],3,g.settings("color"));
    let native=f.image(a.directionalBlur(rgb,row,a.Options{..a.options(),space:"native"}));
    let linear=f.image(a.directionalBlur(rgb,row,a.options()));
    let s=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")};
    let rgba=f.lift([1f64,0f64,0f64,1f64,0f64,0f64,1f64,0f64],4,s);
    let straight=f.image(a.directionalBlur(rgba,row,a.options()));
    let target=color.Target{..color.target("color"),alpha:Some("premultiplied")};
    let premul=f.image(color.convert(rgba,target,color.strict()));
    let associated=f.image(a.directionalBlur(premul,row,a.options()));
    return native.raster.data==[0.25f64,0.25f64,0.25f64,0.75f64,0.75f64,0.75f64] &&
        linear.raster.data.at_or(0,0f64)>0.5f64 &&
        straight.raster.data==[1f64,0f64,0f64,0.75f64,1f64,0f64,0f64,0.25f64] &&
        associated.descriptor.alpha=="premultiplied" &&
        associated.raster.data==[0.75f64,0f64,0f64,0.75f64,0.25f64,0f64,0f64,0.25f64];
}
fn test_hdr_and_zero_stored_coverage()->Bool {
    let s=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")};
    let hdr=f.lift([3f64,-0.5f64,1f64,2f64,-1f64,0.5f64],3,s);
    let filtered=f.image(a.gaussianBlur(hdr,a.gaussian(1),a.options()));
    let tiny=f.lift([1f64,0.5f64,0.25f64,0.0001f64],4,s);
    let encoded=f.image(a.gaussianBlur(tiny,a.gaussian(1),a.Options{..a.options(),precision:Some("unorm8")}));
    return filtered.raster.data.at_or(0,0f64)>2f64 && filtered.raster.data.at_or(1,0f64)< -0.5f64 &&
        encoded.raster.data==[0f64,0f64,0f64,0f64];
}
fn test_original_signed_high_pass_unsharp_and_cross()->Bool {
    let source=f.mask([0f64,1f64,0f64]);
    let d=a.detail(1);
    let high=f.image(a.highPass(source,d,a.options()));
    let data=f.gray(source.raster.data);
    let unsharp=f.image(a.unsharpMask(data,d,a.Options{..a.options(),intensity:0.75f64}));
    let combined=high.raster.data.map_indexed(fn(i)=>fn(x)=>(if i==1 {1f64} else {0f64})+0.75f64*x);
    let suppressed=f.image(a.unsharpMask(data,a.Detail{..d,threshold:2f64},a.options()));
    let sharp=f.image(a.sharpen(data,d,a.options()));
    return high.descriptor.intent=="data" && high.descriptor.precision=="float64" &&
        high.raster.data.at_or(0,0f64)<0f64 && high.raster.data.at_or(1,0f64)>0f64 &&
        f.near(unsharp.raster.data,combined,1e-12f64) && suppressed.raster.data==data.raster.data &&
        sharp.raster.data==[-0.25f64,1.5f64,-0.25f64];
}
fn test_original_detail_in_linear_space_retains_alpha()->Bool {
    let input=f.lift([1f64,1f64,1f64,0.5f64,0f64,0f64,0f64,0.25f64],4,g.settings("color"));
    let high=f.image(a.highPass(input,a.detail(2),a.options()));
    let sharp=f.image(a.sharpen(input,a.detail(1),a.options()));
    return high.descriptor.colorSpace=="srgb-linear" && high.raster.data.at_or(4,0f64)<0f64 &&
        sharp.raster.data.at_or(3,0f64)==0.5f64 && sharp.raster.data.at_or(7,0f64)==0.25f64;
}
fn test_zero_gain_signed_bias_and_strict_output_policy()->Bool {
    let input=f.mask([0f64,1f64,0f64]);
    let opts=a.Options{..a.options(),intensity:0f64,precision:Some("unorm8")};
    let bias=f.image(a.highPass(input,a.Detail{..a.detail(1),bias:0.5f64},opts));
    let signed=a.Options{..a.options(),precision:Some("unorm8")};
    let clamp=f.image(a.highPass(input,a.detail(1),a.Options{..signed,outOfRange:Some("clamp")}));
    return bias.raster.data==[128f64,128f64,128f64] && f.failed(a.highPass(input,a.detail(1),signed)) &&
        clamp.raster.data==[0f64,54f64,0f64] && f.image(a.sharpen(input,a.detail(0),a.options()))==input;
}
fn coverage(diagonal:Bool)->g.Image {
    var data:Buffer<f64>=Buffer.empty();
    for i in k.seq(25) {
        let aside=rem_or(i,5,0)>=(if diagonal {quot_or(i,5,0)} else {2});
        data=data.push(1f64).push(0.125f64).push(0f64).push(if aside {1f64} else {0f64});
    }
    let s=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")};
    return f.image(g.declare(g.raster(5,5,4,data.freeze()),s));
}
fn alpha(image:g.Image)->List<f64> {
    let input=buffer(image.raster.data);
    return k.seq(image.raster.width*image.raster.height).map(fn(i)=>input.at_or(i*4+3,0f64));
}
fn test_original_diagonal_antialias_and_aligned_step()->Bool {
    let diagonal=coverage(true);
    let result=f.image(a.antialias(diagonal,a.edge(),a.options()));
    let aligned=coverage(false);
    let flat=f.image(a.antialias(aligned,a.edge(),a.options()));
    let opts=a.Options{..a.options(),precision:Some("unorm16")};
    let encoded=f.image(a.antialias(diagonal,a.edge(),opts));
    return f.close(alpha(result).at_or(12,0f64),0.5795842359914347f64,1e-12f64) &&
        f.close(alpha(result).at_or(5,0f64),0.21284866713122316f64,1e-12f64) &&
        alpha(flat)==alpha(aligned) && encoded.descriptor.precision=="unorm16" && g.valid(encoded,Some("color"));
}
fn test_rejects_invalid_parameters_before_noop()->Bool {
    let source=f.gray([0f64,0.5f64,1f64]);
    let off=a.Options{..a.options(),intensity:0f64};
    return f.failed(a.gaussianBlur(source,a.gaussian(65),off)) &&
        f.failed(a.gaussianBlur(source,a.Gaussian{radius:0,sigma:Some(0f64)},off)) &&
        f.failed(a.gaussianBlur(source,a.gaussian(0),a.Options{..off,border:g.border("zero")})) &&
        f.failed(a.directionalBlur(source,a.Line{..a.line(),samples:1},off)) &&
        f.failed(a.radialBlur(source,a.Radial{..a.radial(),center:g.pair(1.1f64,0f64)},off)) &&
        f.failed(a.radialBlur(source,a.Radial{..a.radial(),mode:"offset"},off)) &&
        f.failed(a.anisotropicBlur(source,a.Axes{..a.axes(),sigma:Some(g.pair(1f64,-1f64))},off)) &&
        f.failed(a.variableBlur(source,source,a.gaussian(17),off));
}
fn test_rejects_invalid_detail_and_association()->Bool {
    let source=f.mask([0f64,1f64]);
    let raw=f.lift([1f64,0f64,0f64,1f64],4,g.Settings{..g.settings("data"),alpha:Some("straight")});
    return g.valid(raw,None) && f.failed(a.sharpen(raw,a.detail(1),a.options())) &&
        f.failed(a.highPass(source,a.detail(2),a.Options{..a.options(),space:"native"})) &&
        f.failed(a.unsharpMask(source,a.Detail{..a.detail(2),threshold:-1f64},a.options())) &&
        f.failed(a.sharpen(source,a.detail(65),a.options())) &&
        f.failed(a.sharpen(source,a.detail(1),a.Options{..a.options(),intensity:16.1f64})) &&
        f.failed(a.antialias(f.normal([0f64,0f64,1f64]),a.edge(),a.options())) &&
        f.failed(a.antialias(source,a.Edge{..a.edge(),radius:2.1f64},a.options()));
}
fn test_original_height_graph_preserves_units_and_kind()->Bool {
    let s=g.Settings{..g.settings("height"),units:Some("art-px")};
    let plane=ports.specializeUniform(ports.node(s)).fold(fn(p)=>f.value(ports.runUniform(p,[-3f64],3,3,s)),fn(e)=>f.empty());
    let smooth=f.value(a.runGaussianBlur(plane,a.gaussian(2),a.options()));
    let result=f.value(a.runHighPass(smooth,a.detail(2),a.options()));
    return result.descriptor.units=="art-px" && g.valid(result,Some("height")) &&
        f.near(result.raster.data,buffer_fill(9,0f64).freeze(),1e-10f64);
}
fn test_rotated_and_variable_nodes_match_original_samples()->Bool {
    let source=f.gray([0.125f64,0.5f64,0.25f64,0.75f64,1f64]);
    let mask=f.mask([0f64,0f64,0.5f64,1f64,0f64]);
    let row=f.value(a.runDirectionalBlur(source,a.line(),a.options()));
    let spin=f.value(a.runRadialBlur(source,a.radial(),a.options()));
    let axes=f.value(a.runAnisotropicBlur(source,a.axes(),a.options()));
    let local=f.value(a.runVariableBlur(source,mask,a.gaussian(4),a.options()));
    return f.close(row.raster.data.at_or(1,0f64),0.4375f64,1e-12f64) &&
        f.close(spin.raster.data.at_or(0,0f64),0.6057586435399234f64,1e-12f64) &&
        f.close(axes.raster.data.at_or(3,0f64),0.636179082453306f64,1e-12f64) &&
        f.near(local.raster.data,[0.125f64,0.5f64,0.47327697397978463f64,0.6697392458001827f64,1f64],1e-12f64);
}
fn test_detail_and_edge_nodes_match_original_samples()->Bool {
    let source=f.gray([0.125f64,0.5f64,0.25f64,0.75f64,1f64]);
    let unsharp=f.value(a.runUnsharpMask(source,a.detail(2),a.options()));
    let cross=f.value(a.runSharpen(source,a.detail(1),a.options()));
    let aa=f.value(a.runAntialias(coverage(true),a.edge(),a.options()));
    return f.close(unsharp.raster.data.at_or(4,0f64),1.1019168489130409f64,1e-12f64) &&
        cross.raster.data==[0.03125f64,0.65625f64,0.0625f64,0.8125f64,1.0625f64] &&
        f.close(alpha(aa).at_or(0,0f64),0.8656031994428439f64,1e-12f64);
}
