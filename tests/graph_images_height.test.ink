module Studio.GraphImageHeightTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_normals.ink" as n;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn ramp()->g.Image {
    let raw=g.raster(3,3,1,[0f64,1f64,2f64,2f64,3f64,4f64,4f64,5f64,6f64]);
    let s=g.Settings{..g.settings("height"),units:Some("mm"),pixelPitchMm:Some(g.pair(0.5f64,2f64))};
    return f.image(g.declare(raw,s));
}
fn test_original_height_derivatives_share_physical_pitch()->Bool {
    let source=ramp();
    var valid:Bool=true;
    for method in ["central","sobel","scharr"] {
        let o=n.Derivative{..n.derivative(),method:method,precision:"float64"};
        let image=f.image(n.heightToNormal(source,o));
        let center=image.raster.data.drop(12).take(3);
        let expected=[-0.8164965809277261f64,0.4082482904638631f64,0.4082482904638631f64];
        if !f.near(center,expected,1e-12f64) || image.descriptor.normalSpace!=Some("tangent") ||
            image.descriptor.normalOrientation!=Some("opengl") || image.descriptor.pixelPitchMm!=source.descriptor.pixelPitchMm {
            valid=false;
        }
    }
    let options=n.Derivative{..n.derivative(),strength:0f64,precision:"unorm8"};
    let flat=f.image(n.heightToNormal(f.height([9f64],"art-px"),options));
    return flat.raster.data==[128f64,128f64,255f64] && valid;
}
fn test_original_wrap_scharr_and_negative_strength()->Bool {
    let source=ramp();
    let o=n.Derivative{..n.derivative(),method:"scharr",precision:"float64",border:g.Border{u:Some("wrap"),v:None}};
    let wrapped=f.value(n.runHeightToNormal(source,o));
    let flip=n.Derivative{..n.derivative(),strength:-2f64,spacing:Some(g.pair(1f64,2f64)),orientation:"directx",precision:"float64"};
    let inverted=f.image(n.heightToNormal(source,flip));
    let a=0.5773502691896258f64;
    return wrapped.descriptor.tiling==g.edges("wrap","clamp") &&
        f.near(wrapped.raster.data.drop(9).take(3),[a,a,a],1e-12f64) &&
        f.near(inverted.raster.data.drop(12).take(3),[2f64/3f64,2f64/3f64,1f64/3f64],1e-12f64);
}
fn test_height_derivative_rejects_invalid_controls_and_infinite_slope()->Bool {
    let a=ramp();
    let bad=n.Derivative{..n.derivative(),spacing:Some(g.pair(1f64,0f64))};
    let huge=f.height([-1e308f64,1e308f64],"px");
    let overflow=n.Derivative{..n.derivative(),method:"central",strength:10f64};
    return f.failed(n.heightToNormal(a,bad)) && f.failed(n.heightToNormal(a,n.Derivative{..n.derivative(),method:"box"})) &&
        f.failed(n.heightToNormal(a,n.Derivative{..n.derivative(),border:g.border("repeat")})) &&
        n.heightToNormal(huge,overflow)==Err("Height slope exceeds its normal range") &&
        n.runHeightToNormal(f.gray([0f64]),bad)==Err("Expected a valid typed height image");
}
fn test_original_rnm_whiteout_and_opposite_pole()->Bool {
    let a=f.normal([0.6f64,0f64,0.8f64]);
    let b=f.normal([0f64,0.6f64,0.8f64]);
    let rnm=f.image(n.normalCombine(a,b,n.combine(),None));
    let whiteout=f.value(n.runNormalCombine(a,b,None,n.Combine{..n.combine(),method:"whiteout"}));
    let pole=n.mixVectors(r.point(0f64,0f64,-1f64),r.point(0f64,0.6f64,0.8f64),"rnm",1f64);
    let masked=f.image(n.normalCombine(a,b,n.combine(),Some(f.mask([0f64]))));
    return f.near(rnm.raster.data,[0.48f64,0.6f64,0.64f64],1e-12f64) &&
        f.near(whiteout.raster.data,[0.5645324471212361f64,0.5645324471212361f64,0.6021679435959852f64],1e-12f64) &&
        f.close(pole.y,-0.6f64,1e-12f64) && f.close(pole.z,-0.8f64,1e-12f64) &&
        f.near(masked.raster.data,a.raster.data,1e-12f64);
}
fn test_normal_combine_detail_coverage_and_world_constraints()->Bool {
    let a=f.normals([0.6f64,0f64,0.8f64,0.72f64],4,g.settings("normal"));
    let b=f.normals([0f64,0.6f64,0.8f64,0.5f64],4,g.settings("normal"));
    let combined=f.value(n.runNormalCombine(a,b,None,n.combine()));
    let world=f.normals([0.6f64,0f64,0.8f64],3,g.Settings{..g.settings("normal"),normalSpace:Some("world")});
    let lerp=f.image(n.normalCombine(world,world,n.Combine{..n.combine(),method:"lerp"},None));
    return f.near(combined.raster.data,[0.5692099788303082f64,0.3162277660168379f64,0.7589466384404111f64,0.72f64],1e-12f64) &&
        n.normalCombine(world,world,n.combine(),None)==Err("Normal combine needs aligned maps in the same space, a valid method and amount in [0, 1]") &&
        f.near(lerp.raster.data,world.raster.data,1e-12f64) &&
        f.failed(n.normalCombine(a,b,n.combine(),Some(f.gray([1.1f64])))) &&
        f.failed(n.normalCombine(a,b,n.combine(),Some(f.gray([0f64,1f64]))));
}
fn test_original_uniform_frame_orthogonal_round_trip()->Bool {
    let authored=f.normal([0f64,0.6f64,0.8f64]);
    let frame=n.Frame{..n.frame(),normal:Some(r.point(0f64,2f64,0f64)),tangent:Some(r.point(2f64,0.2f64,0f64)),handedness:-1f64};
    let local=f.image(n.normalOrientation(authored,"directx",None));
    let world=f.image(n.normalSpace(local,frame,n.maps()));
    let unpacked=f.value(n.runNormalSpace(world,n.maps(),n.Frame{..frame,orientation:Some("directx")}));
    return world.descriptor.normalSpace==Some("world") && world.descriptor.normalOrientation==None &&
        f.near(world.raster.data,[0f64,0.8f64,0.6f64],1e-12f64) && unpacked.descriptor.normalOrientation==Some("directx") &&
        f.near(unpacked.raster.data,local.raster.data,1e-12f64);
}
fn frames()->n.Maps {
    let normals=f.normals([0f64,0f64,1f64,0f64,1f64,0f64],3,g.Settings{..g.settings("normal"),normalSpace:Some("world")});
    let tangents=f.normals([1f64,0f64,0f64,1f64,0.25f64,0f64],3,g.settings("data"));
    return n.Maps{surface:Some(normals),tangent:Some(tangents),handedness:Some(f.gray([1f64,-1f64]))};
}
fn test_original_per_texel_handedness_and_missing_maps()->Bool {
    let local=f.normal([0f64,0.6f64,0.8f64,0f64,0.6f64,0.8f64]);
    let maps=frames();
    let world=f.image(n.normalSpace(local,n.frame(),maps));
    let back=f.value(n.runNormalSpace(world,maps,n.frame()));
    let absent=n.Maps{..maps,tangent:None};
    let wrong=n.Maps{..maps,handedness:Some(f.mask([0f64]))};
    return n.normalSpace(local,n.frame(),wrong)==Err("Handedness needs an aligned scalar sign image") &&
        f.near(world.raster.data,[0f64,0.6f64,0.8f64,0f64,0.8f64,0.6f64],1e-12f64) &&
        f.near(back.raster.data,local.raster.data,1e-12f64) &&
        n.normalSpace(local,n.frame(),absent)==Err("Normal conversion needs tangent or world space and a uniform frame or paired frame maps");
}
fn test_frame_degeneracy_coverage_and_sign_checks()->Bool {
    let image=f.normal([0f64,0f64,1f64]);
    let bad=n.Frame{..n.frame(),normal:Some(r.point(1f64,0f64,0f64))};
    let hidden=f.normals([0f64,0f64,1f64,0f64],4,g.Settings{..g.settings("normal"),normalSpace:Some("world")});
    let t=f.normals([1f64,0f64,0f64],3,g.settings("data"));
    let unlit=n.Maps{surface:Some(hidden),tangent:Some(t),handedness:None};
    let unsigned=n.Maps{..n.maps(),handedness:Some(f.gray([0f64]))};
    return n.normalSpace(image,bad,n.maps())==Err("Tangent frame needs a nonzero normal and an independent tangent") &&
        n.normalSpace(image,n.frame(),unlit)==Err("Surface normal needs coverage at every visible sample") &&
        n.normalSpace(image,n.frame(),unsigned)==Err("Handedness data samples must be signed -1 or +1") &&
        f.failed(n.normalSpace(image,n.Frame{..n.frame(),handedness:0f64},n.maps()));
}
fn base()->g.Image {return f.height([2f64,2f64,2f64,2f64,2f64],"art-px");}
fn layer()->g.Image {return f.height([0f64,1f64,2f64,3f64,4f64],"art-px");}
fn blend(result:Result<n.Blended,String>)->n.Blended {
    return result.fold(fn(b)=>b,fn(e)=>n.Blended{value:f.empty(),weight:f.empty()});
}
fn test_original_height_blend_emits_matching_mask()->Bool {
    let mixed=blend(n.heightBlend(base(),layer(),n.Transition{..n.transition(),softness:2f64},None));
    let gate=f.mask([1f64,1f64,0f64,0.5f64,1f64]);
    let options=n.Transition{..n.transition(),offset:1f64,bias:-1f64,opacity:0.5f64};
    let masked=blend(n.runHeightBlend(base(),layer(),Some(gate),options));
    let linear=blend(n.runHeightBlend(base(),layer(),None,n.Transition{..n.transition(),mode:"mix",opacity:0.5f64}));
    return mixed.weight.descriptor.intent=="mask" && mixed.value.descriptor.units=="art-px" &&
        mixed.weight.raster.data==[0f64,0.15625f64,0.5f64,0.84375f64,1f64] &&
        mixed.value.raster.data==[2f64,1.84375f64,2f64,2.84375f64,4f64] &&
        masked.value.raster.data==[2f64,2f64,2f64,2.5f64,3.5f64] && linear.value.raster.data==[1f64,1.5f64,2f64,2.5f64,3f64];
}
fn test_height_blend_rejects_mismatch_and_overflow()->Bool {
    let a=f.height([1e308f64],"mm");
    let b=f.height([1e308f64],"art-px");
    let bad=n.Transition{..n.transition(),offset:1e308f64};
    return n.heightBlend(a,b,n.transition(),None)==Err("Height blend needs aligned heights with matching units and valid transition controls") &&
        n.heightBlend(a,a,bad,None)==Err("Height layer offset exceeds its numeric range") &&
        n.runHeightBlend(a,a,Some(f.gray([-1f64])),n.transition())==Err("Height and normal mask samples must be in [0, 1]") &&
        n.heightBlend(a,a,n.Transition{..n.transition(),precision:Some("float32")},None)==Err("Image sample exceeds float32 range");
}
