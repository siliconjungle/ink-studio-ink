module Studio.ShadeDepth;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_math.ink" as math;
import "render_shadow_art.ink" as art;
import "portlens_quality.ink" as quality;
import "shade_pbr.ink" as pbr;

// Rows of axes are the map's right, up and light vectors. Depth increases
// toward the light. Opaque texels use -Infinity for unoccupied space.
record Grid {axes:r.Matrix,minU:f64,minV:f64,width:u32,height:u32,texel:f64,bias:f64,filter:u32,}
record Layer {low:f64,high:f64,opacity:f64,group:f64,}
record Stack {index:u32,layers:List<Layer>,}
record Depth {grid:Grid,map:List<f32>,stacks:List<Stack>,lookup:List<u32>,}
record Shadows {
    depths:List<Option<Depth>>,ramp:List<f64>,strength:f64,coarse:Bool,
    receives:Option<List<Bool>>,receive:Option<art.Mask>,
}
fn empty()->f32 {return f32_from_bits(0xff800000);}
fn depth(grid:Grid,map:List<f32>,stacks:List<Stack>)->Depth {
    var lookup:Buffer<u32>=buffer_fill(if length(stacks)>0 {length(map)} else {0},0);
    var i:u32=1;
    for s in stacks {lookup=lookup.set(s.index,i);i=i+1;}
    return Depth{grid:grid,map:map,stacks:stacks,lookup:lookup.freeze()};
}
fn settings(depths:List<Option<Depth>>,controls:Option<art.Settings>,footprint:f64,receives:Option<List<Bool>>)->Shadows {
    let s=controls.fold(fn(item)=>item,fn(e)=>art.defaults());
    let coarse=art.small(controls,footprint);
    let details=s.small.fold(fn(item)=>item,fn(e)=>art.detail(1f64));
    let ramp=if coarse && details.ramp!=None {details.ramp} else {s.ramp};
    return Shadows{depths:depths,ramp:ramp.fold(fn(items)=>items,fn(e)=>[]),strength:if coarse {details.strength} else {1f64},
        coarse:coarse,receives:receives,receive:s.receive};
}
pub fn receivesSurface(plan:Shadows,chart:Option<pbr.Chart>)->Bool {
    return art.allows(plan.receive,pbr.subject(chart));
}
pub fn receives(plan:Shadows,index:u32)->Bool {
    return plan.receives.fold(fn(items)=>items.at_or(index,false),fn(e)=>true);
}
fn through(d:Depth,i:u32,cutoff:f64)->f64 {
    if f64_from_f32(d.map.at_or(i,empty()))>cutoff {return 0f64;}
    let slot=d.lookup.at_or(i,0);
    if slot==0 {return 1f64;}
    let stack=d.stacks.at_or(slot-1,Stack{index:i,layers:[]});
    var total:f64=1f64;
    for layer in stack.layers {
        if layer.high>cutoff {total=total*(1f64-layer.opacity);}
    }
    return total;
}
record Query {u:f64,v:f64,z:f64,du:f64,dv:f64,}
fn pixel(d:Depth,q:Query,x:f64,y:f64)->f64 {
    let grid=d.grid;
    if x<0f64 || x>=f64_from_u32(grid.width) || y<0f64 || y>=f64_from_u32(grid.height) {return 1f64;}
    let i=geom.unsigned(y)*grid.width+geom.unsigned(x);
    let expected=q.z+(x+0.5f64-q.u)*q.du+(y+0.5f64-q.v)*q.dv;
    return through(d,i,expected+grid.bias);
}
fn filter(d:Depth,q:Query)->f64 {
    let radius=f64_from_u32(d.grid.filter);
    let left=floor(q.u)-radius;
    let top=floor(q.v)-radius;
    let size=2*d.grid.filter+1;
    var clear:f64=0f64;
    var y:u32=0;
    while y<size limit 5 {
        var x:u32=0;
        while x<size limit 5 {
            clear=clear+pixel(d,q,left+f64_from_u32(x),top+f64_from_u32(y));
            x=x+1;
        }
        y=y+1;
    }
    return clear/f64_from_u32(size*size);
}
fn visibilityAt(plan:Shadows,d:Depth,position:r.Point,normal:r.Point)->f64 {
    let grid=d.grid;
    let uv=r.apply(grid.axes,position);
    let facing=r.dot(normal,grid.axes.z);
    let toward=if facing<0f64 {r.scale(normal,-1f64)} else {normal};
    let denominator=r.max(0.1f64,math.abs(facing));
    let q=Query{u:(uv.x-grid.minU)/grid.texel,v:(uv.y-grid.minV)/grid.texel,z:uv.z,
        du:-r.dot(toward,grid.axes.x)*grid.texel/denominator,dv:-r.dot(toward,grid.axes.y)*grid.texel/denominator};
    let visibility=filter(d,q);
    return quality.transfer(plan.ramp,visibility,plan.coarse,plan.strength);
}
pub fn visibility(plan:Shadows,index:u32,position:r.Point,normal:r.Point)->f64 {
    let d=plan.depths.at_or(index,None);
    return d.fold(fn(v)=>visibilityAt(plan,v,position,normal),fn(e)=>1f64);
}
