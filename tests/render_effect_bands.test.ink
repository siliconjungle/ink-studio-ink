module Studio.RenderEffectBandTests;

import "std:json" as j;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_projection.ink" as layer;
import "../src/rig.ink" as r;
import "render_projection_fixture.ink" as art;

fn input(u:f64,t:f64)->layer.Sample {
    return layer.Sample{incident:art.incident(u,t),footprint:0f64,base:r.zero()};
}
fn read(u:f64,time:f64)->Result<layer.Pixel,String> {
    let c=art.supplied()?;
    let p=layer.prepare(art.stepped(),art.palette(),c)?;
    let f=reg.capture(c,["ink"],time)?;
    let s=input(u,time);
    let q=layer.request(p,s,f)?;
    let i=layer.event(p,s,q,q.field.requests.map(fn(q)=>art.read(q)))?;
    return layer.resolve(p,i,layer.unbound(i));
}
fn color(u:f64)->r.Point {
    return read(u,0f64).fold(fn(q)=>q.rgb,fn(e)=>r.zero());
}
fn test_hard_field_inside_edge_and_adjacent_thresholds_are_half_open()->Bool {
    return read(0.099f64,0f64).fold(fn(q)=>q.amount==0f64,fn(e)=>false) &&
        color(0.1f64)==r.point(1f64,1f64,1f64) && color(0.14f64)==r.point(1f64,0f64,0f64) &&
        color(0.3f64)==r.point(0f64,1f64,0f64) && color(0.6f64)==r.point(0f64,0f64,1f64);
}
fn test_supplied_field_time_drives_a_reproducible_seek()->Bool {
    let later=read(0.5f64,0.19f64);
    return later==read(0.69f64,0f64) && later.fold(fn(q)=>q.amount==1f64,fn(e)=>false);
}
