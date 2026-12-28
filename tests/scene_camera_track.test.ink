module Studio.SceneCameraTrackTests;
import "../src/portlens_core.ink" as lens;
import "../src/scene_camera_track.ink" as c;
import "../src/animation_timing.ink" as anim;
import "../src/portlens_frames.ink" as frames;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// P.sceneGraph.operations['scene.cameraTrack'] from ee23e527.
fn program()->Result<c.Definition,String> {
    let path=c.rail([r.point(0f64,1f64,5f64),r.point(2f64,3f64,6f64),r.point(4f64,2f64,1f64)],false,1f64)?;
    let base=c.shot("a");
    let left=frames.View{..base.pose,target:r.point(1f64,0f64,0f64),fov:0.7f64,cx:0.35f64,cy:0.6f64};
    let right=frames.View{..base.pose,target:r.point(2f64,1f64,2f64),dist:9f64,yaw: -2.85f64,pitch: -0.3f64,fov:1.2f64,incoming:true};
    let a=c.Shot{..base,pose:left,rail:Some(path),progress:[anim.key(0f64,[0f64]),anim.key(3f64,[1f64])]};
    let b=c.Shot{..c.shot("b"),pose:right};
    let zoom=c.Shot{..c.shot("c"),pose:frames.View{..base.pose,fov:0.8f64},dolly:true,distance:[anim.key(1f64,[9f64]),anim.key(0f64,[3f64])]};
    let seq=[c.cut(0f64,"a"),c.Cut{..c.cut(2f64,"b"),blend:1f64,projectionAt:0.2f64},c.cut(4f64,"c")];
    return c.compile(c.Definition{shots:[a,b,zoom],sequence:seq});
}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-12f64;}
fn test_rail()->Bool {
    return program().fold(fn(d)=>c.sample(d,1f64,"").fold(fn(s)=>close(s.camera.dist,6.584098103122831f64)&&
        close(s.camera.yaw,0.046104481494788956f64)&&close(s.camera.pitch,0.3898531762196854f64),fn(e)=>false),fn(e)=>false);
}
fn test_transition()->Bool {
    return program().fold(fn(d)=>c.sample(d,2.25f64,"").fold(fn(s)=>s.shot=="b"&&s.camera.incoming&&
        s.camera.target==r.point(1.15625f64,0.15625f64,0.3125f64)&&close(s.camera.yaw,1.2541858068388816f64)&&
        close(s.camera.dist,4.656949299575047f64)&&close(s.camera.fov,0.7656199741924286f64)&&
        s.blend.map(fn(v)=>v.weight)==Some(0.15625f64),fn(e)=>false),fn(e)=>false);
}
fn test_zoom()->Bool {
    return program().fold(fn(d)=>c.sample(d,4.5f64,"").fold(fn(s)=>s.camera.dist==6f64&&s.technique=="dollyZoom"&&
        close(s.camera.fov,0.41665887620720815f64),fn(e)=>false)&&c.sample(d,4.5f64,"unknown")==Err("Unknown camera shot"),fn(e)=>false);
}
fn test_invalid_transition()->Bool {
    let seq=[c.cut(0f64,"a"),c.Cut{..c.cut(1f64,"a"),blend:1f64},c.cut(1.5f64,"a")];
    return c.compile(c.Definition{shots:[c.shot("a")],sequence:seq})==Err("Overlapping shot transition");
}

fn test_channels_before_blend_and_constraints_after()->Bool {
    let overrides=c.Channels{..c.channels(),target:Some(r.zero()),focal:Some(36f64),sensor:Some(30f64),focus:Some(3f64),
        composition:Some(r.point(0.1f64,0.7f64,0f64)),progress:Some(0.5f64),dist:Some(10f64),distanceRange:Some(lens.Pair{x:3f64,y:8f64}),
        pitchRange:Some(lens.Pair{x: -0.7f64,y:0.7f64}),yawRange:Some(lens.Pair{x: -1f64,y:1f64})};
    return program().fold(fn(d)=>c.sampleWith(d,2.25f64,"",overrides).fold(fn(s)=>s.camera.dist==8f64&&
        close(s.camera.focusDistance,3f64)&&close(s.camera.yaw,0.9366455957147104f64)&&close(s.camera.pitch,0.35815851594325115f64)&&
        close(s.camera.fov,0.789582239399523f64),fn(e)=>false),fn(e)=>false);
}
