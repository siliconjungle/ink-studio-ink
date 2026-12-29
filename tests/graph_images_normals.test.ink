module Studio.GraphImageNormalTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_normals.ink" as n;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn rockMap()->g.Raster {
    let raw=g.raster(2,1,4,[25f64,165f64,212f64,47f64,152f64,252f64,1f64,238f64]);
    return g.Raster{..raw,storage:"unorm8",colorSpace:Some("srgb")};
}
fn rock()->g.Image {
    return f.image(n.normalDecode(rockMap(),n.Import{..n.defaults(),orientation:Some("directx")}));
}
fn test_original_normal_import_flip_only_green()->Bool {
    let options=n.Import{..n.defaults(),orientation:Some("directx")};
    let dx=f.image(n.normalDecode(rockMap(),options));
    let gl=f.image(n.normalOrientation(dx,"opengl",None));
    let again=f.value(n.runNormalOrientation(gl,Some("directx"),None));
    let signed=f.image(n.reencode(gl,"float64","error"));
    let sixteen=f.image(n.reencode(signed,"unorm16","error"));
    return gl.raster.data==[25f64,90f64,212f64,47f64,152f64,3f64,1f64,238f64] &&
        dx.descriptor.colorSpace=="none" && dx.descriptor.normalOrientation==Some("directx") &&
        again==dx && sixteen.raster.data==gl.raster.data.map(fn(x)=>x*257f64) &&
        f.near(signed.raster.data.take(4),[-0.803921568627451f64,-0.2941176470588235f64,
            0.6627450980392158f64,0.1843137254901961f64],1e-15f64);
}
fn test_reader_and_writer_cover_orientation_and_native_stride()->Bool {
    let image=rock();
    let read=n.reader(image,0).fold(fn(q)=>q.vector,fn(e)=>r.zero());
    let blank=[0f64,0f64,0f64,0f64,5f64,6f64,7f64,8f64];
    let written=n.encode(image.descriptor,blank,0,read,47f64/255f64,"error");
    return read==r.point(-0.803921568627451f64,-0.2941176470588236f64,0.6627450980392158f64) &&
        written==Ok([25f64,165f64,212f64,47f64,5f64,6f64,7f64,8f64]) &&
        n.reader(image,2)==Err("Normal unassociation exceeds its numeric range") &&
        n.encode(image.descriptor,blank,1,r.point(1.1f64,0f64,1f64),0.5f64,"error")==Err("Normal component exceeds its signed unit range");
}
fn test_reader_transparent_fallback_preserves_existing_lanes()->Bool {
    let image=f.normals([0f64,0f64,0f64,0f64],4,g.Settings{..g.settings("normal"),alpha:Some("premultiplied")});
    let before=[5f64,6f64,7f64,8f64];
    let read=n.reader(image,0).fold(fn(v)=>v.vector,fn(e)=>r.zero());
    let after=n.encode(image.descriptor,before,0,r.point(0.5f64,0.2f64,0.1f64),0f64,"clamp");
    return read==r.point(0f64,0f64,1f64) && after==Ok([5f64,6f64,7f64,0f64]);
}
fn test_import_default_byte_precision_and_invalid_convention()->Bool {
    let raw=g.raster(1,1,3,[128f64,128f64,255f64]);
    let normal=f.value(n.runNormalDecode(raw,n.defaults()));
    let world=f.value(n.runNormalDecode(raw,n.Import{..n.defaults(),normalSpace:"world"}));
    let invalid=n.Import{..n.defaults(),normalSpace:"world",orientation:Some("directx")};
    return normal.descriptor.precision=="unorm8" && normal.descriptor.normalOrientation==Some("opengl") &&
        world.descriptor.normalOrientation==None && f.failed(n.normalDecode(raw,invalid)) &&
        f.failed(n.normalOrientation(world,"directx",None)) && f.failed(n.normalDecode(g.raster(1,1,1,[0f64]),n.defaults()));
}
fn test_original_normalize_invert_rotate_with_coverage()->Bool {
    let source=f.normals([0.3f64,0.4f64,0f64,0.35f64,0f64,0f64,0f64,0.6f64],4,g.settings("normal"));
    let unit=f.image(n.normalNormalize(source,r.point(1f64,0f64,0f64),None));
    let inverted=f.image(n.normalInvert(source,"x",None));
    let rotated=f.image(n.normalRotate(source,r.point(0f64,0f64,1f64),90f64,None));
    return f.near(unit.raster.data,[0.6f64,0.8f64,0f64,0.35f64,1f64,0f64,0f64,0.6f64],1e-8f64) &&
        inverted.raster.data==[-0.3f64,0.4f64,0f64,0.35f64,-0f64,0f64,0f64,0.6f64] &&
        f.near(rotated.raster.data,[-0.8f64,0.6f64,0f64,0.35f64,0f64,0f64,1f64,0.6f64],1e-8f64);
}
fn test_normal_node_defaults_and_signed_round_trip()->Bool {
    let image=f.normal([0f64,0f64,0f64,0.3f64,0.4f64,0f64]);
    let raised=f.value(n.runNormalNormalize(image,None,None));
    let inverted=f.value(n.runNormalInvert(raised,None,None));
    let spun=f.value(n.runNormalRotate(raised,None,450f64,None));
    return f.near(raised.raster.data,[0f64,0f64,1f64,0.6f64,0.8f64,0f64],1e-8f64) &&
        f.near(inverted.raster.data,[0f64,0f64,1f64,-0.6f64,-0.8f64,0f64],1e-8f64) &&
        f.near(spun.raster.data,[0f64,0f64,1f64,-0.8f64,0.6f64,0f64],1e-8f64);
}
fn test_normal_rejects_degenerate_axes_and_invalid_precision()->Bool {
    let image=f.normals([0.3f64,0.4f64,0f64,0.35f64,0f64,0f64,0f64,0.6f64],4,g.settings("normal"));
    return n.normalRotate(image,r.zero(),0f64,None)==Err("Normal rotation needs a nonzero XYZ axis and finite degrees") &&
        f.failed(n.normalNormalize(image,r.zero(),None)) &&
        f.failed(n.normalRotate(image,n.flat(),m.nan(),None)) && f.failed(n.normalInvert(image,"xx",None)) &&
        f.failed(n.normalInvert(image,"",None)) && f.failed(n.normalInvert(image,"w",None)) &&
        f.failed(n.normalOrientation(image,"invalid",None)) && f.failed(n.reencode(image,"bytes","clamp"));
}
fn test_associated_normal_zero_coverage_and_range_policy()->Bool {
    let s=g.Settings{..g.settings("normal"),alpha:Some("premultiplied")};
    let a=f.normals([0f64,0.3f64,0.4f64,0.5f64,0f64,0f64,0f64,0f64],4,s);
    let inverted=f.image(n.normalInvert(a,"y",None));
    let limited=f.normals([0.8f64,0f64,0f64,0.5f64],4,s);
    return inverted.raster.data==[0f64,-0.3f64,0.4f64,0.5f64,0f64,0f64,0f64,0f64] &&
        n.reencode(limited,"unorm8","error")==Err("Normal component exceeds its signed unit range") &&
        f.image(n.reencode(limited,"unorm8","clamp")).raster.data==[128f64,64f64,64f64,128f64];
}
fn test_original_normal_output_precision_and_tags()->Bool {
    let source=f.normal([0f64,0.6f64,0.8f64]);
    let dx=f.value(n.runNormalOrientation(source,Some("directx"),None));
    let gl16=f.image(n.reencode(source,"unorm16","clamp")).raster.data;
    let dx16=f.image(n.reencode(dx,"unorm16","clamp")).raster.data;
    return dx.descriptor.normalOrientation==Some("directx") &&
        gl16.at_or(1,0f64)+dx16.at_or(1,0f64)==65535f64 && gl16.at_or(2,0f64)==dx16.at_or(2,0f64);
}
