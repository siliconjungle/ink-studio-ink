module Studio.RenderFieldFixture;

import "../src/render_effect_context.ink" as ctx;
import "../src/render_effect_field.ink" as field;
import "../src/render_stage_material.ink" as mat;
import "../src/splats_deposition.ink" as dep;
import "../src/rig.ink" as r;

// Shared reference chart, volume and the seven authored sample positions.
fn points()->List<r.Point> {
    return [r.point(-0.75f64,-0.5f64,-1f64),r.point(-0.75f64,0.5f64,-1f64),
        r.point(-0.25f64,0f64,0f64),r.point(0.25f64,0.5f64,1f64),
        r.point(-0.5f64,-0.5f64,-0.5f64),r.zero(),r.point(1.5f64,0f64,0f64)];
}
fn bank(depth:Bool,budget:u32)->Result<ctx.Entry,String> {
    let a=dep.grid(r.point(-1f64,-1f64,-1f64),r.point(1f64,1f64,1f64),r.point(2f64,2f64,if depth {2f64} else {1f64}),depth);
    let mist=dep.Channel{index:0,amount:0.8f64,decay:0f64,diffusion:if depth {0.125f64} else {0f64}};
    let fire=dep.Channel{index:1,amount:0.6f64,decay:0f64,diffusion:0f64};
    let e=dep.Event{at:r.point(-0.5f64,-0.5f64,-0.5f64),time:0f64,duration:1f64,
        lifetime:f64_from_bits(9218868437227405312),sigma:0.5f64,writes:if depth {[mist,fire]} else {[mist]}};
    if depth {return ctx.deposits("cloud",a,["mist","fire"],[e],1,budget);}
    return ctx.deposits("film",a,["ink"],[e],1,budget);
}
fn context(f:field.Field)->Result<ctx.Context,String> {
    let a=bank(true,32000000)?;
    let b=bank(false,32000000)?;
    return ctx.context([ctx.paint("ash",f),a,b],None);
}
fn world()->mat.World {
    var data:Buffer<f32>=buffer_fill(112,0.0);
    var i:u32=0;
    for p in points() {
        data=data.set(i,f32_from_f64(p.x)).set(i+1,f32_from_f64(p.y)).set(i+2,f32_from_f64(p.z)).set(i+7,7360560.0);
        i=i+16;
    }
    return mat.world(7,data.freeze());
}
