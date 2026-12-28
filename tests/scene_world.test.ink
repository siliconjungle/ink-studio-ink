module Studio.SceneWorldTests;
import "../src/scene_camera_track.ink" as c;
import "../src/animation_timing.ink" as anim;
import "../src/portlens_frames.ink" as frames;
import "../src/scene_graph.ink" as g;
import "../src/scene_world.ink" as w;
import "../src/scene_layers.ink" as layers;
import "../src/scene_mesh.ink" as m;
import "../src/sprite_surface.ink" as sprite;
import "../src/rig.ink" as r;

fn check(v:w.World)->Bool {
    let seed:u32=2166136261;
    let hash=foldl(v.data.data,seed,fn(x)=>fn(h)=>(h^f32_bits(x))*16777619);
    return v.data.palette==[1514800,2037788,3286561,4929576,6770228,9137480]&&v.data.count==12&&hash==969008472&&v.cost.cells==3375f64&&length(v.patches)==0&&
        v.marks.map(fn(x)=>x.slot)==[3,3,4,4,2,2,3,3,5,5,4,4];
}
// ee23e527 makeBuilder(renderMetadata:false) and makeSculpt, seed 0, 192 float words.
fn test_baked_scene_world()->Bool {
    let settings=g.Params{vectors:[g.vec("color",r.point(0.4f64,0.3f64,0.2f64))],
        numbers:[g.num("resolution",0.8f64),g.num("cells",8f64)],strings:[g.text("id","crate"),g.text("material","linen")]};
    let obj=g.Node{..g.node("scene.object",[0]),options:settings};
    let state=g.run([g.node("geo.box",[]),obj,g.node("scene.world",[1])]);
    return state.error==""&&g.output(state,2).world.fold(fn(v)=>check(v),fn(u)=>false);
}
fn plane()->layers.Mesh {
    let raw=m.source([0f64,0f64,2f64,4f64,0f64,2f64,0f64,3f64,2f64],[0,1,2]);
    let q=m.Mesh{..raw,uvs:[0f64,0f64,1f64,0f64,0f64,1f64]};
    let image=sprite.Raster{width:5,height:1,pixels:[4278190335,4294901760,4278190335,16777215,4278255360]};
    return layers.Mesh{id:"flag",geometry:q,atlas:sprite.Atlas{image:image,history:sprite.fresh()}};
}
fn stage(rows:List<layers.Mesh>)->g.Results {
    let node=g.Node{..g.node("scene.world",[]),attachments:layers.Layers{meshes:rows,surfaces:[]}};
    return g.run([node]);
}
fn test_scene_world_mesh_only()->Bool {
    let state=stage([plane()]);
    return state.error==""&&g.output(state,0).world.fold(fn(v)=>v.data.count==0&&v.data.palette==[1514800,16711680,255,65280]&&
        v.camera.target==Some(r.point(2f64,1.5f64,2f64))&&v.radius==2.5f64&&length(v.layers.meshes)==1,fn(u)=>false);
}
fn test_scene_world_duplicate_layers()->Bool {return stage([plane(),plane()]).error!="";}

fn test_scene_camera_track_to_world()->Bool {
    let base=c.shot("c");
    let zoom=c.Shot{..base,pose:frames.View{..base.pose,fov:0.8f64},dolly:true,distance:[anim.key(0f64,[3f64]),anim.key(1f64,[9f64])]};
    let timing=g.Params{..g.params(),numbers:[g.num("time",0.5f64)]};
    let node=g.Node{..g.node("scene.cameraTrack",[]),options:timing,track:Some(c.Definition{shots:[zoom],sequence:[]})};
    let target=g.Node{..g.node("scene.world",[0]),attachments:layers.Layers{meshes:[plane()],surfaces:[]}};
    let state=g.run([node,target]);
    return state.error==""&&g.output(state,0).track.map(fn(s)=>s.technique)==Some("dollyZoom")&&
        g.output(state,1).world.fold(fn(v)=>v.camera.dist==Some(6f64)&&v.camera.fov==0.41665887620720815f64,fn(u)=>false);
}

fn test_scene_world_budget_precedes_bake()->Bool {
    let settings=g.Params{..g.params(),numbers:[g.num("resolution",0.0001f64)]};
    let obj=g.Node{..g.node("scene.object",[0]),options:settings};
    let state=g.run([g.node("geo.box",[]),obj,g.node("scene.world",[1])]);
    return state.error=="Scene mesh bake exceeds its surface or field budget";
}
