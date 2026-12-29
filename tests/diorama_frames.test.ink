module Studio.DioramaFramesTest;
import "../src/diorama_frames.ink" as f;
import "../src/portauthor_data_text.ink" as data;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "std:json" as j;

fn read(s:String)->j.Json {return data.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn near(a:r.Point,b:r.Point)->Bool {return g.dist(a,b)<1e-12f64;}
fn same(m:r.Matrix,n:r.Matrix)->Bool {return near(m.x,n.x) && near(m.y,n.y) && near(m.z,n.z);}
fn fallback()->f.Frame {return f.affine(r.identity(),1f64,r.zero());}
fn pose(s:String)->f.Frame {return f.authored(Some(read(s)),None).fold(fn(v)=>v,fn(e)=>fallback());}
fn parse(s:String)->Result<Option<f.Transform>,String> {return f.solidTransform(Some(read(s)));}
fn test_solid_transform_distinguishes_missing_from_null_and_unknown_fields()->Bool {
    let bad="A solid transform supports translation, rotation, scale and pivot";
    return f.solidTransform(None)==Ok(None) && f.solidTransform(Some(j.null()))==Err(bad) &&
        parse("{}")==Ok(Some(f.identity())) && parse("[]")==Err(bad) && parse("{\"position\":[0,0,0]}")==Err(bad);
}
fn test_solid_transform_inclusive_scale_and_finite_triples()->Bool {
    let error="A transform needs finite XYZ vectors and uniform scale from 0.02 to 20";
    let minimum=f.solidTransform(Some(read("{\"scale\":0.02}")));
    let maximum=f.solidTransform(Some(read("{\"scale\":20,\"pivot\":[2,3,4]}")));
    return minimum==Ok(Some(f.Transform{..f.identity(),scale:0.02f64})) &&
        maximum==Ok(Some(f.Transform{..f.identity(),scale:20f64,pivot:Some(r.point(2f64,3f64,4f64))})) &&
        parse("{\"scale\":0.01999}")==Err(error) && parse("{\"scale\":20.01}")==Err(error) &&
        parse("{\"pivot\":null}")==Err(error) && parse("{\"rotation\":[0,1]}")==Err(error) &&
        parse("{\"translation\":[0,\"1\",2]}")==Err(error) && parse("{\"rotation\":[0,1,2,3]}")==Err(error);
}
fn test_affine_scales_mesh_points_and_leaves_direction_unscaled()->Bool {
    let b=r.axes(r.point(1f64,0.5f64,0f64),r.point(0f64,-1f64,0f64),r.identity().z);
    let a=f.affine(b,2f64,r.point(2f64,3f64,4f64));
    let q=r.point(1f64,2f64,3f64);
    return f.direction(a,q)==r.point(2f64,-2f64,3f64) && f.point(a,q)==r.point(6f64,-1f64,10f64) &&
        r.place(a.mesh,q)==f.point(a,q) && a.mesh.axes.x==r.point(2f64,1f64,0f64);
}
fn test_authored_uses_fallback_center_unless_pivot_was_supplied()->Bool {
    let at=r.point(2f64,1f64,3f64);
    let a=f.authored(Some(read("{\"translation\":[1,2,3],\"scale\":2}")),Some(at));
    let b=f.authored(Some(read("{\"translation\":[1,2,3],\"scale\":2,\"pivot\":[0,0,0]}")),Some(at));
    return a.fold(fn(v)=>f.point(v,at)==r.point(3f64,3f64,6f64),fn(e)=>false) &&
        b.fold(fn(v)=>f.point(v,at)==r.point(5f64,4f64,9f64),fn(e)=>false) && f.authored(None,None)==Ok(fallback());
}
// tests/prefab-stamp.test.js. The original grid plan supplies this rotation.
fn test_stamp_turns_local_axes_into_grid_axes()->Bool {
    let raw=read("{\"translation\":[4.125,-4,3],\"rotation\":[1.5707963267948966,0,1.5707963267948966],\"scale\":1,\"pivot\":[0,0,0]}");
    let frame=f.authored(Some(raw),None).fold(fn(v)=>v,fn(e)=>fallback());
    let axes=r.identity();
    return near(f.direction(frame,axes.x),axes.y) && near(f.direction(frame,axes.y),axes.z) &&
        near(f.direction(frame,axes.z),axes.x) && f.point(frame,r.zero())==r.point(4.125f64,-4f64,3f64);
}
fn sign()->f.Frame {
    return pose("{\"translation\":[0.52,1.03,0.31],\"rotation\":[0.15,-0.08,0.09],\"scale\":0.69,\"pivot\":[0.16,0.11,0]}");
}
// The live graph in tests/prefab-reparent.test.js calculates its badge
// frame from three separate nodes, each with its own transform.
fn test_composed_west_sign_badge_matches_the_live_scene_graph()->Bool {
    let west=pose("{\"translation\":[-1.28,0,0],\"rotation\":[0.15,-0.1,0.02],\"scale\":0.9}");
    let badge=pose("{\"translation\":[0.86,0.2,0.12],\"scale\":0.32}");
    let combined=f.compose(f.compose(west,sign()),badge).mesh;
    let live=r.point(-0.24446200668603824f64,1.1693853611098073f64,0.010464459293454756f64);
    let axes=r.axes(r.point(0.18796286098690174f64,-0.028561132704019554f64,0.05782614450473126f64),
        r.point(0.018507281331804338f64,0.1945646277070963f64,0.03594057015274593f64),
        r.point(-0.06178253658861961f64,-0.028609539385708243f64,0.18669239628012033f64));
    return near(combined.offset,live) && same(combined.axes,axes);
}
fn test_reflection_in_a_plane_and_inverse_of_a_scaled_rotation()->Bool {
    let source=r.point(0.8f64,-1f64,0.4f64);
    let mirrored=f.reflection(r.point(1f64,2f64,3f64),r.identity().y);
    let forward=f.compose(mirrored,sign());
    let back=f.inverse(forward);
    return f.point(mirrored,source)==r.point(0.8f64,5f64,0.4f64) &&
        near(f.point(sign(),source),r.point(1.2326877161852448f64,0.4412593422620903f64,0.5631544026911868f64)) &&
        near(f.point(back,f.point(forward,source)),source) && same(f.compose(back,forward).basis,r.identity());
}
fn test_transform_removes_pivot_and_handles_gimbal_lock()->Bool {
    let a=f.transform(sign());
    let b=f.transform(pose("{\"rotation\":[0.4,1.5707963267948966,0.23]}"));
    return near(a.translation,r.point(0.5790479054475266f64,1.0547580991114256f64,0.33216896340316576f64)) &&
        near(a.rotation,r.point(0.15f64,-0.08f64,0.09f64)) && a.scale==0.69f64 && a.pivot==Some(r.zero()) &&
        near(b.rotation,r.point(0.17f64,1.5707963267948966f64,0f64)) && b.rotation.z==0f64;
}
fn test_rest_applies_anisotropic_carrier_after_solid_pose()->Bool {
    let solid=read("{\"at\":[0.1,-0.4,0.7],\"transform\":{\"translation\":[1,0,-1],\"rotation\":[0.5,0.45,-0.3],\"scale\":0.4},\"restAffine\":{\"position\":[-2,1,4],\"rotation\":[0.2,1,0.5,2],\"scale\":[1,2,-3]}}");
    let out=f.rest(solid).fold(fn(v)=>v,fn(e)=>fallback().mesh);
    return near(out.offset,r.point(-0.28049301535856763f64,1.2845252723509244f64,4.020249995929966f64)) &&
        near(out.axes.x,r.point(0.7720977020089114f64,-0.3238571445102095f64,-0.5565523496893041f64)) &&
        near(out.axes.z,r.point(0.12002470427975503f64,-0.059969716554942515f64,-0.8178534883239994f64));
}
fn test_rest_rejects_singular_ambiguous_and_overflowing_carriers()->Bool {
    let a=f.rest(read("{\"restAffine\":{\"matrix\":[1,0,0,0,1,0,0,0,0]}}"));
    let b=f.rest(read("{\"restAffine\":{\"matrix\":[1,0,0,0,1,0,0,0,1],\"scale\":2}}"));
    let c=f.rest(read("{\"restAffine\":{\"position\":[100000000,0,0]},\"transform\":{\"translation\":[1,0,0]}}"));
    return a==Err("Scene hierarchy: transform is singular or ill-conditioned") &&
        b==Err("Scene hierarchy: matrix replaces rotation and scale") && c==Err("Scene hierarchy: invalid position");
}
