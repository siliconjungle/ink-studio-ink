module Studio.ShadeShadowScene;

import "rig.ink" as r;
import "splats_frames.ink" as frames;
import "render_shadow_art.ink" as art;
import "shade_depth.ink" as depth;
import "shade_shadow_map.ink" as projection;
import "shade_shadow_mesh.ink" as mesh;
import "shade_shadow_shell.ink" as shell;
import "shade_cutouts.ink" as cutouts;

record Scene {triangles:List<mesh.Triangle>,shells:List<shell.Caster>,}
record Projected {
    bounds:projection.Bounds,disks:List<projection.Caster>,triangles:List<mesh.Triangle>,shells:List<shell.Projected>,
}
fn compile(cutout:cutouts.Source,layers:List<mesh.Layer>,cast:Option<art.Mask>)->Result<Scene,String> {
    let planes=cutouts.prepare(cutout,cast)?;
    let geo=cutouts.geometry(planes);
    let triangles=geo.triangles.concat(mesh.triangles(layers,cast));
    return Ok(Scene{triangles:triangles,shells:geo.shells});
}
fn project(scene:Scene,splats:List<frames.Frame>,axes:r.Matrix)->Projected {
    var bounds:projection.Bounds=projection.none();
    var disks:Buffer<projection.Caster>=Buffer.empty();
    for frame in splats {
        let disk=projection.project(frame,axes);
        bounds=disk.fold(fn(c)=>projection.union(bounds,projection.ellipse(c,0f64)),fn(e)=>bounds);
        disks=disk.fold(fn(c)=>disks.push(c),fn(e)=>disks);
    }
    let triangles=scene.triangles.map(fn(t)=>mesh.project(t,axes));
    let shells=scene.shells.map(fn(s)=>shell.projectShell(s,axes));
    for triangle in triangles {bounds=projection.union(bounds,mesh.box(triangle));}
    for item in shells {bounds=projection.union(bounds,item.box);}
    return Projected{bounds:bounds,disks:disks.freeze(),triangles:triangles,shells:shells};
}
fn raster(scene:Projected,grid:depth.Grid)->Buffer<f32> {
    var map:Buffer<f32>=projection.raster(grid,scene.disks);
    for t in scene.triangles {map=mesh.raster(map,grid,t);}
    for item in scene.shells {map=shell.raster(map,grid,item);}
    return map;
}
