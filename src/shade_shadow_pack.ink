module Studio.ShadeShadowPack;

import "geometry_math.ink" as geom;
import "portcolor_pbr.ink" as packed;
import "shade_pbr.ink" as pbr;
import "shade_depth.ink" as depth;

record Uniforms {
    u_pbrShadow:List<f32>,u_pbrShadowRamp:Option<List<f32>>,
    u_pbrShadowRampCount:Option<u32>,u_pbrShadowStrength:Option<f64>,
}
record Packed {rows:List<f32>,uniforms:Uniforms,}
fn write(before:Buffer<f32>,start:u32,source:List<f32>)->Buffer<f32> {
    var at:u32=start;
    var output:Buffer<f32>=before;
    for value in source {
        output=output.set(at,value);
        at=at+1;
    }
    return output;
}
fn floats(values:List<f64>)->List<f32> {return values.map(fn(v)=>f32_from_f64(v));}
fn header(grid:depth.Grid,offset:f64,block:packed.Block)->List<f32> {
    let basis=packed.Shadow{right:pbr.components(grid.axes.x),up:pbr.components(grid.axes.y),minU:grid.minU,minV:grid.minV,
        width:f64_from_u32(grid.width),height:f64_from_u32(grid.height),texel:grid.texel,bias:grid.bias,filter:f64_from_u32(grid.filter)};
    return floats(packed.shadow(basis,offset,block.start,block.table));
}
// Pointers are measured in texels relative to the external atlas. A
// translucent pixel reserves exactly four depth/opacity pairs, including
// any unused zero slots. Preserve first-encounter order in this stream.
fn layers(before:Buffer<f32>,block:packed.Block,offset:f64,stacks:List<depth.Stack>)->Buffer<f32> {
    var rows:Buffer<f32>=before;
    var index:u32=0;
    for stack in stacks {
        let location=packed.layer(block.data,f64_from_u32(index),offset);
        var at:u32=geom.unsigned(location.at_or(0,0f64));
        let pointer=geom.unsigned(block.pointer)+stack.index;
        rows=rows.set(pointer,f32_from_f64(location.at_or(1,0f64)));
        for layer in stack.layers {
            rows=rows.set(at,f32_from_f64(layer.high)).set(at+1,f32_from_f64(layer.opacity));
            at=at+2;
        }
        index=index+1;
    }
    return rows;
}
fn layout(depths:List<Option<depth.Depth>>,offset:f64)->packed.Layout {
    let sizes=depths.map(fn(d)=>d.fold(fn(value)=>f64_from_u32(length(value.map)),fn(e)=>0f64));
    let counts=depths.map(fn(d)=>d.fold(fn(value)=>f64_from_u32(length(value.stacks)),fn(e)=>0f64));
    return packed.layout(sizes,counts,offset);
}
record Writer {rows:Buffer<f32>,uniforms:Buffer<f32>,}
fn add(w:Writer,d:depth.Depth,block:packed.Block,offset:f64,index:u32)->Writer {
    let start=geom.unsigned(block.start);
    let values=write(w.rows,start,d.map);
    let rows=if block.table!=0f64 {layers(values,block,offset,d.stacks)} else {values};
    return Writer{rows:rows,uniforms:write(w.uniforms,index*16,header(d.grid,offset,block))};
}
fn encode(plan:depth.Shadows,offset:f64)->Packed {
    let table=layout(plan.depths,offset);
    let empty=packed.block(0f64,0f64,0f64,offset);
    var w:Writer=Writer{rows:buffer_fill(geom.unsigned(table.size),0.0),uniforms:buffer_fill(64,0.0)};
    var index:u32=0;
    for d in plan.depths {
        let block=table.blocks.at_or(index,empty);
        w=d.fold(fn(grid)=>add(w,grid,block,offset,index),fn(unit)=>w);
        index=index+1;
    }
    let ramp=write(buffer_fill(16,0.0),0,floats(plan.ramp)).freeze();
    let uniforms=Uniforms{u_pbrShadow:w.uniforms.freeze(),u_pbrShadowRamp:Some(ramp),
        u_pbrShadowRampCount:Some(length(plan.ramp)),u_pbrShadowStrength:Some(plan.strength)};
    return Packed{rows:w.rows.freeze(),uniforms:uniforms};
}
pub fn pack(shadows:Option<depth.Shadows>,offset:f64)->Packed {
    let empty=Uniforms{u_pbrShadow:buffer_fill(64,0.0).freeze(),u_pbrShadowRamp:None,
        u_pbrShadowRampCount:None,u_pbrShadowStrength:None};
    return shadows.fold(fn(plan)=>encode(plan,offset),fn(e)=>Packed{rows:[],uniforms:empty});
}
