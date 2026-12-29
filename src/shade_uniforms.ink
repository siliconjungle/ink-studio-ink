module Studio.ShadeUniforms;

import "portcolor_pbr.ink" as packed;
import "shade_pbr.ink" as pbr;
import "shade_pbr_ramps.ink" as ramps;
import "shade_bands.ink" as bands;
import "render_effect_ramp.ink" as light;
import "render_stage_curves.ink" as curves;
import "render_color_stages.ink" as stages;

record RampTable {rows:List<f32>,indices:List<List<f64>>,bands:List<u32>,}
record Uniforms {
    u_pbrLights:u32,u_pbrProjections:u32,u_pbrBands:List<u32>,
    u_pbrMaterial:List<f32>,u_pbrLight:List<f32>,u_pbrProjection:List<f32>,
    u_pbrSky:List<f64>,u_pbrHorizon:List<f64>,u_pbrGround:List<f64>,
}
fn append(before:Buffer<f32>,values:List<f64>)->Buffer<f32> {
    var output:Buffer<f32>=before;
    for value in values {output=output.push(f32_from_f64(value));}
    return output;
}
record Path {rows:Buffer<f32>,index:f64,}
fn stops(path:curves.Path)->List<stages.Stop> {
    return [path.first].concat(path.segments.map(fn(segment)=>segment.b));
}
fn write(before:Buffer<f32>,m:pbr.Material,ramp:light.Ramp,pass:u32)->Path {
    // The prepared paths share abscissae and own their exact knots even
    // under step interpolation. Read these directly in a single pass.
    let points=stops(ramp.color);
    let weights=ramp.amount.fold(fn(path)=>stops(path).map(fn(stop)=>stop.value.r),fn(unit)=>[]);
    let header=packed.header(f64_from_u32(before.len()),f64_from_u32(length(points)),ramps.mode(ramp),m.rampStrength,m.wrap,pass);
    var rows:Buffer<f32>=append(before,header.drop(1));
    var i:u32=0;
    for point in points {
        let rgb=point.value;
        let amount=weights.at_or(i,-1f64);
        rows=append(rows,packed.stop([rgb.r,rgb.g,rgb.b],point.x,amount));
        i=i+1;
    }
    return Path{rows:rows,index:header.at_or(0,0f64)};
}
// Material, diffuse ramp, highlight ramp, then any painted paths. Offsets
// address four-component texels and start at one, reserving zero for absent.
pub fn rampTable(plan:pbr.Plan)->RampTable {
    var rows:Buffer<f32>=Buffer.empty();
    var indices:Buffer<List<f64>>=Buffer.empty();
    var starts:Buffer<u32>=Buffer.empty();
    for m in plan.materials {
        var pair:Buffer<f64>=Buffer.empty();
        for pass in packed.ramp_passes() {
            let path=if pass==0 {m.ramps.diffuse} else {m.ramps.highlight};
            let result=path.fold(fn(q)=>write(rows,m,q,pass),fn(unit)=>Path{rows:rows,index:0f64});
            rows=result.rows;
            pair=pair.push(result.index);
        }
        indices=indices.push(pair.freeze());
        starts=starts.push(if length(m.ramps.marks)>0 {quot_or(rows.len(),4,0)+1} else {0});
        rows=bands.pack(m.ramps.marks,rows);
    }
    return RampTable{rows:rows.freeze(),indices:indices.freeze(),bands:starts.freeze()};
}
fn padded(values:Buffer<f32>,size:u32)->List<f32> {
    let n=values.len();
    if n>=size {return values.freeze().take(size);}
    return values.freeze().concat(buffer_fill(size-n,0.0).freeze());
}
// Prepacked indices may refer to a larger shared atlas. Floating point
// environment colors stay at authoring precision, just like the CPU plan.
pub fn uniforms(plan:pbr.Plan,atlas:Option<RampTable>)->Uniforms {
    let table=atlas.fold(fn(t)=>t,fn(unit)=>rampTable(plan));
    var materials:Buffer<f32>=Buffer.empty();
    var lights:Buffer<f32>=Buffer.empty();
    var projections:Buffer<f32>=Buffer.empty();
    var i:u32=0;
    for m in plan.materials {
        let pair=table.indices.at_or(i,[0f64,0f64]);
        materials=append(materials,packed.material(m.values,pair));
        i=i+1;
    }
    for lamp in plan.lights {
        lights=append(lights,packed.light(pbr.components(lamp.direction),lamp.rampIntensity,pbr.components(lamp.color)));
    }
    for layer in plan.projections {projections=append(projections,packed.projection(layer));}
    let env=plan.environment;
    let zeros:Buffer<u32>=buffer_fill(16,0);
    return Uniforms{u_pbrLights:length(plan.lights),u_pbrProjections:length(plan.projections),
        u_pbrBands:table.bands.concat(zeros.freeze()).take(16),
        u_pbrMaterial:padded(materials,320),u_pbrLight:padded(lights,32),u_pbrProjection:padded(projections,224),
        u_pbrSky:packed.sky(pbr.components(env.sky),env.intensity),u_pbrHorizon:packed.sky(pbr.components(env.horizon),plan.exposure),
        u_pbrGround:pbr.components(env.ground)};
}
