module Studio.RenderEmitterFixture;
import "../src/splats_frames.ink" as world;

// KIT.splatEffects.surfaceSource and KIT.grow.dice(13) at
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. A spinning red sample, an
// invisible candidate, two visible faces and a final unbound splat.
pub fn geometry()->world.World {
    let w=world.world([
        1.0,0.0,0.0,3.0,0.0,0.0,0.0,255.0,0.0,0.0,0.0,5.0,0.0,0.5,0.0,0.0,
        0.0,1.0,2.0,0.0,0.0,0.0,0.0,16777215.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,
        1.0,1.0,2.0,1.0,0.0,0.0,0.0,4482696.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,
        -0.2,0.2,-0.5,1.0,0.0,0.0,0.0,16755285.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,
        0.0,0.0,0.0,1.0,0.0,0.0,0.0,16777215.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0
    ]);
    return world.World{..w,surfaceData:[
        1.0,1.0,0.0,0.0,0.5,0.0,0.0,0.0, 1.0,0.0,0.0,1.0,1.0,0.0,0.0,0.0,
        2.0,0.0,0.0,-1.0,1.0,0.0,0.0,0.0, 1.0,0.0,1.0,0.0,0.8,0.0,0.0,0.0,
        0.0,0.0,1.0,0.0,1.0,0.0,0.0,0.0
    ]};
}
