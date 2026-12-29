module Studio.ShadeShadowFixture;

import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as frames;
import "../src/shade_pbr.ink" as pbr;
import "../src/shade_frames.ink" as carriers;
import "../src/shade_shadow_mesh.ink" as mesh;
import "../src/shade_shadow_shell.ink" as shell;
import "../src/shade_cutouts.ink" as cutouts;
import "shade_pbr_fixture.ink" as f;

// Project the plate center in tests/pbr-materials.test.js at ee23e527.
// The two receiver rows and three alternative blockers are native f32
// splat data from the headless fixture. They share one directional light.
fn recipe()->pbr.Plan {
    return f.load("{\"materials\":{\"alloy\":{\"roughness\":0.56,\"metalness\":1,\"lightingRamp\":{\"stops\":[[0,\"#264065\"],[0.2,\"#579884\"],[0.68,\"#c59456\"]],\"interpolation\":\"step\"},\"highlight\":{\"color\":\"#fff3ce\",\"threshold\":0.01}}},\"bindings\":[{\"select\":{\"material\":\"alloy\"},\"material\":\"alloy\"}],\"environment\":{\"intensity\":0},\"lights\":[{\"direction\":[0,0.7,1],\"intensity\":2.3,\"shadows\":true,\"mapSize\":128,\"filter\":0}]}");
}
fn sun()->pbr.Light {
    return pbr.Light{direction:pbr.unit(r.point(0f64,0.7f64,1f64),r.zero()),
        color:r.point(2.3f64,2.3f64,2.3f64),rampIntensity:1f64,shadows:true,mapSize:128,bias:0.02f64,filter:0};
}
fn center()->r.Point {return r.point(-2.15f64,0f64,0f64);}
fn receivers()->List<f32> {
    return [1.05,0.0,0.0,1.0,0.1521,0.0,0.0,10196100.0,0.1521,0.0,0.0004,0.0,0.0,0.0,0.0,0.0,
        2.19,0.0,0.0,1.0,0.1636,0.0,0.0,4489417.0,0.0961,0.0,0.0961,16.0,0.31,0.45,0.0,-1048580.0];
}
fn strand()->List<f32> {
    return [0.0,0.63,0.9,1.0,3.16,0.0,0.0,3154966.0,0.16,0.0,0.16,16.0,0.4,3.0,0.0,-1048584.0];
}
fn disk()->List<f32> {
    return [0.0,0.63,0.9,1.0,11.56,0.0,0.0,2300177.0,11.56,0.0,0.000324,0.0,0.0,0.0,0.0,0.0];
}
fn world(add:List<f32>)->carriers.World {
    let rows=frames.world(receivers().concat(add));
    return carriers.world(frames.World{..rows,normals:[0.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,1.0]});
}
fn alpha(values:List<u32>)->List<u32> {
    var pixels:Buffer<u32>=Buffer.empty();
    for a in values {pixels=pixels.push(0).push(0).push(0).push(a);}
    return pixels.freeze();
}
fn region()->mesh.Region {return mesh.Region{x:0,y:0,width:8,height:2};}
fn layer()->mesh.Layer {
    // The first six non-shadowing sign vertices and four sign texel rows
    // are omitted. Rebase the shadow face and its V coordinates together.
    let vertices=[-3.0,1.07,0.9,0.5,0.5,3.0,1.07,0.9,7.5,0.5,-3.0,0.27,0.9,0.5,1.5,
        -3.0,0.27,0.9,0.5,1.5,3.0,1.07,0.9,7.5,0.5,3.0,0.27,0.9,7.5,1.5];
    let pixels=alpha([0,255,255,255,255,255,255,255,0,255,255,255,255,255,255,255]);
    return mesh.layer(vertices,pixels,8,2);
}
fn thickness()->Option<shell.Shell> {
    return shell.shell(8,2,[0f64],[-0.19f64]).fold(fn(s)=>s,fn(e)=>None);
}
fn face(thick:Bool)->cutouts.Face {
    return cutouts.Face{first:0,region:region(),subdivisions:1,shell:if thick {thickness()} else {None}};
}
fn source(atlas:mesh.Layer,faces:List<cutouts.Face>)->cutouts.Source {
    let surface=cutouts.Surface{atlas:atlas,faces:faces};
    return cutouts.Source{..cutouts.empty(),surfaces:[surface]};
}
fn cutout(thick:Bool)->cutouts.Source {return source(layer(),[face(thick)]);}
