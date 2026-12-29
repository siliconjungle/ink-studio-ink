module Studio.ShadeLighting;

import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as numbers;
import "geometry_math.ink" as geom;
import "portcolor_core.ink" as channels;
import "portcolor_pbr.ink" as packed;
import "portmesh_model.ink" as paint;
import "lighting_materials.ink" as materials;
import "render_effect_ramp.ink" as ramps;
import "shade_pbr.ink" as pbr;
import "shade_bands.ink" as bands;
import "shade_brdf.ink" as brdf;

record Tap {
    position:r.Point,view:r.Point,normal:r.Point,shadowNormal:r.Point,coverage:f64,
}
record Sample {
    color:r.Point,position:r.Point,normal:r.Point,view:r.Point,tangent:Option<r.Point>,
    shadowNormal:r.Point,restPosition:Option<r.Point>,receiveShadow:Bool,highlightSamples:Option<List<Option<Tap>>>,
    roughness:Option<f64>,metalness:Option<f64>,coating:Option<f64>,emission:r.Point,
    paintedFinish:List<f64>,finishEmission:r.Point,directSpecular:r.Point,
}
record Output {color:r.Point,directSpecular:r.Point,}
pub fn sample(color:r.Point,position:r.Point,normal:r.Point,view:r.Point)->Sample {
    return Sample{color:color,position:position,normal:normal,view:view,tangent:None,shadowNormal:r.zero(),
        restPosition:None,receiveShadow:true,highlightSamples:None,roughness:None,metalness:None,coating:None,
        emission:r.zero(),paintedFinish:[],finishEmission:r.zero(),directSpecular:r.zero()};
}
pub fn footprint<T>(x:f64,y:f64,scale:f64,read:fn(f64,f64)->T)->List<T> {
    let taps=materials.taps(x,y,scale);
    let left=taps.at_or(0,0f64);
    let right=taps.at_or(1,0f64);
    let top=taps.at_or(2,0f64);
    let bottom=taps.at_or(3,0f64);
    return [read(left,top),read(right,top),read(left,bottom),read(right,bottom)];
}
fn linear(rgb:r.Point)->r.Point {
    return r.point(channels.linear(rgb.x),channels.linear(rgb.y),channels.linear(rgb.z));
}
fn encoded(rgb:r.Point)->r.Point {
    return r.point(channels.encoded(rgb.x),channels.encoded(rgb.y),channels.encoded(rgb.z));
}
fn has(row:List<f64>,flag:u32)->Bool {return (numbers.uint32(row.at_or(0,0f64)) & flag)!=0;}
fn grade(row:List<f64>,rgb:r.Point)->r.Point {
    if !has(row,1) {return rgb;}
    let tint=r.point(row.at_or(1,1f64),row.at_or(2,1f64),row.at_or(3,1f64));
    return paint.grade(rgb,tint,row.at_or(4,0f64));
}
// Material, projected channels and painted finish are applied in that order.
fn finish(surface:brdf.Surface,row:List<f64>,glow:r.Point)->brdf.Surface {
    if length(row)==0 {return surface;}
    let rough=if has(row,2) {surface.rough*(1f64-row.at_or(5,0f64))+row.at_or(6,0f64)} else {surface.rough};
    let coat=if has(row,4) {surface.coat*(1f64-row.at_or(7,0f64))+row.at_or(8,0f64)} else {surface.coat};
    let width=if has(row,4) {surface.coatRough*(1f64-row.at_or(7,0f64))+row.at_or(9,0f64)} else {surface.coatRough};
    return brdf.Surface{..surface,base:grade(row,surface.base),rough:rough,coat:coat,coatRough:width,
        emission:r.add(surface.emission,glow)};
}
fn blend(before:r.Point,layer:List<f64>,amount:f64)->r.Point {
    return if length(layer)==0 {before} else {geom.lerp(before,pbr.point(layer),amount)};
}
fn apply(s:brdf.Surface,layer:packed.Projection,k:f64)->brdf.Surface {
    return brdf.Surface{..s,base:blend(s.base,layer.base,k),emission:blend(s.emission,layer.emission,k),
        rough:pbr.override(s.rough,layer.roughness,k),metal:pbr.override(s.metal,layer.metalness,k),coat:pbr.override(s.coat,layer.coat,k)};
}
fn surface(values:packed.Material,layers:List<packed.Projection>,id:u32,q:Sample)->brdf.Surface {
    let base=if length(values.base)>0 {pbr.point(values.base)} else {linear(brdf.clamp(q.color))};
    let rough=pbr.inherit(values.roughness,q.roughness,0.45f64);
    let metal=pbr.inherit(values.metalness,q.metalness,0f64);
    let coat=pbr.inherit(values.coat,q.coating,0f64);
    var s:brdf.Surface=brdf.Surface{base:base,rough:rough,metal:metal,coat:coat,coatRough:values.coatRoughness,
        emission:r.add(pbr.point(values.emission),q.emission)};
    for layer in layers {
        let amount=pbr.weight(layer,id,q.position);
        if amount>0f64 {s=apply(s,layer,amount);}
    }
    return finish(s,q.paintedFinish,q.finishEmission);
}
record Accent {cover:f64,color:r.Point,}
fn tint(ramp:ramps.Ramp,level:f64,strength:f64)->Accent {
    let result=ramps.shine(ramp,r.sat(level));
    let rgb=linear(result.rgb);
    return Accent{cover:strength*result.amount,color:rgb};
}
fn highlight(m:pbr.Material,level:f64)->Accent {
    let strength=m.values.highlightWeight;
    let weight=if level>m.values.threshold {strength} else {0f64};
    return m.ramps.highlight.fold(fn(path)=>tint(path,level,strength),fn(e)=>Accent{cover:weight,color:pbr.point(m.values.highlight)});
}
record LightPass {
    rgb:r.Point,direct:r.Point,peak:f64,incidence:f64,cover:f64,accent:r.Point,
}
record Context {
    basis:brdf.Basis,lobe:brdf.Lobe,surface:brdf.Surface,material:pbr.Material,band:f64,sampled:Bool,
}
fn incidence(c:Context,nl:f64,light:pbr.Light)->f64 {
    if c.material.ramps.diffuse==None {return 0f64;}
    let wrap=c.material.wrap;
    return r.sat((nl+wrap)/(1f64+wrap)-c.band)*light.rampIntensity;
}
fn illuminate(before:LightPass,c:Context,light:pbr.Light,nl:f64,visibility:f64,response:f64)->LightPass {
    let lit=LightPass{..before,incidence:r.max(before.incidence,response*visibility)};
    if nl<=0f64 || visibility==0f64 {return lit;}
    let angles=brdf.half(c.basis,light.direction,c.lobe);
    let specular=if c.sampled {r.zero()} else {brdf.shine(light.direction,c.basis,nl,angles,c.lobe.axes)};
    let irradiance=r.scale(r.scale(light.color,nl),visibility);
    let diffuse=brdf.lambert(c.surface,angles);
    let combined=brdf.product(irradiance,r.add(diffuse,specular));
    let direct=brdf.product(irradiance,specular);
    return LightPass{..lit,rgb:r.add(lit.rgb,combined),direct:r.add(lit.direct,direct),peak:r.max(lit.peak,brdf.peak(direct))};
}
record Receiver {basis:brdf.Basis,position:r.Point,shadow:r.Point,area:f64,}
record Ray {light:pbr.Light,nl:f64,visible:f64,response:f64,}
record Exposure {receiver:Receiver,rays:List<Ray>,}
fn receiver(basis:brdf.Basis,position:r.Point,normal:r.Point,area:f64)->Receiver {
    return Receiver{basis:basis,position:position,shadow:pbr.unit(normal,basis.n),area:area};
}
fn center(plan:pbr.Plan,c:Context,rays:List<Ray>)->LightPass {
    let env=brdf.indirect(plan.environment,c.surface,c.basis,c.lobe);
    var lit:LightPass=LightPass{rgb:env,direct:r.zero(),peak:0f64,incidence:0f64,cover:0f64,accent:r.zero()};
    for ray in rays {lit=illuminate(lit,c,ray.light,ray.nl,ray.visible,ray.response);}
    if c.sampled {return lit;}
    let accent=highlight(c.material,lit.peak);
    return LightPass{..lit,cover:accent.cover,accent:r.scale(accent.color,accent.cover)};
}

// Each tap occupies a quarter of the original footprint. Holes have zero
// weight and do not cause the remaining taps to be renormalized.
fn missing()->Tap {return Tap{position:r.zero(),view:r.zero(),normal:r.zero(),shadowNormal:r.zero(),coverage:0f64};}
fn spread(taps:List<Tap>,normal:r.Point)->f64 {
    var result:f64=0f64;
    for tap in taps {
        if tap.coverage>0f64 {
            let n=pbr.unit(tap.normal,normal);
            result=r.max(result,1f64-math.abs(r.dot(normal,n)));
        }
    }
    return result;
}
record Specular {color:r.Point,peak:f64,}
fn reflected(basis:brdf.Basis,lobe:brdf.Lobe,light:pbr.Light,nl:f64,visibility:f64)->r.Point {
    let angles=brdf.half(basis,light.direction,lobe);
    let value=brdf.shine(light.direction,basis,nl,angles,lobe.axes);
    return r.scale(r.scale(brdf.product(value,light.color),nl),visibility);
}
fn trace(exposure:Exposure,lobe:brdf.Lobe)->Specular {
    var sum:r.Point=r.zero();
    var peak:f64=0f64;
    for ray in exposure.rays {
        if ray.visible!=0f64 {
            let value=reflected(exposure.receiver.basis,lobe,ray.light,ray.nl,ray.visible);
            sum=r.add(sum,value);
            peak=r.max(peak,brdf.peak(value));
        }
    }
    return Specular{color:sum,peak:peak};
}
fn accumulate(lit:LightPass,swatch:Accent,limited:r.Point,area:f64)->LightPass {
    let contribution=r.scale(limited,area);
    let accent=r.scale(r.scale(swatch.color,swatch.cover),area);
    return LightPass{..lit,rgb:r.add(lit.rgb,contribution),direct:r.add(lit.direct,contribution),
        cover:lit.cover+swatch.cover*area,accent:r.add(lit.accent,accent)};
}
fn integrate(plan:pbr.Plan,c:Context,sites:List<Exposure>,taps:List<Tap>)->LightPass {
    var centerRays:List<Ray>=[];
    for site in sites.take(1) {centerRays=site.rays;}
    let before=center(plan,c,centerRays);
    if !c.sampled {return before;}
    let lobe=brdf.widen(c.lobe,spread(taps,c.basis.n));
    let cap=1f64/r.max(1e-4f64,plan.exposure);
    var lit:LightPass=before;
    for site in sites.drop(1) {
        let result=trace(site,lobe);
        let swatch=highlight(c.material,result.peak);
        lit=accumulate(lit,swatch,brdf.cap(result.color,cap),site.receiver.area);
    }
    return lit;
}
fn rampColor(lit:LightPass,c:Context,path:ramps.Ramp,exposure:f64,painted:List<f64>)->r.Point {
    let ramp=ramps.response(path,lit.incidence);
    let tintColor=linear(ramp.rgb);
    let swatch=grade(painted,tintColor);
    let reflectedLight=brdf.clamp(r.scale(r.sub(lit.rgb,c.surface.emission),exposure));
    let result=geom.lerp(reflectedLight,swatch,c.material.rampStrength*ramp.amount);
    return brdf.clamp(r.add(result,r.scale(c.surface.emission,exposure)));
}
fn display(lit:LightPass,c:Context,exposure:f64,painted:List<f64>)->Output {
    let rgb=c.material.ramps.diffuse.fold(fn(path)=>rampColor(lit,c,path,exposure,painted),
        fn(e)=>brdf.clamp(r.scale(lit.rgb,exposure)));
    let combined=r.add(r.scale(rgb,1f64-lit.cover),lit.accent);
    return Output{color:encoded(combined),directSpecular:lit.direct};
}
fn context(plan:pbr.Plan,id:u32,m:pbr.Material,q:Sample)->Context {
    let s=surface(m.values,plan.projections,id,q);
    let basis=brdf.frame(q.normal,q.tangent,q.view);
    let lobe=brdf.profile(s,m.values.f0,m.values.anisotropy);
    let rest=q.restPosition.fold(fn(point)=>point,fn(e)=>q.position);
    let band=bands.read(m.ramps.marks,rest);
    return Context{basis:basis,lobe:lobe,surface:s,material:m,band:band,
        sampled:plan.specularSampling && q.highlightSamples!=None};
}
fn covered(c:Context,q:Sample)->List<Tap> {
    if !c.sampled {return [];}
    let items=q.highlightSamples.fold(fn(rows)=>rows,fn(e)=>[]);
    return items.map(fn(item)=>item.fold(fn(t)=>t,fn(e)=>missing())).filter(fn(t)=>t.coverage>0f64);
}
fn receivers(c:Context,q:Sample,taps:List<Tap>)->List<Receiver> {
    let first=receiver(c.basis,q.position,q.shadowNormal,1f64);
    let rest=taps.map(fn(t)=>receiver(brdf.frame(t.normal,q.tangent,t.view),t.position,t.shadowNormal,t.coverage/4f64));
    return [first].concat(rest);
}
record Probe {index:u32,position:r.Point,normal:r.Point,}
record Batch {context:Context,taps:List<Tap>,sites:List<Exposure>,probes:List<Probe>,}
fn batch(plan:pbr.Plan,id:u32,q:Sample,m:pbr.Material)->Batch {
    let c=context(plan,id,m,q);
    let taps=covered(c,q);
    var sites:Buffer<Exposure>=Buffer.empty();
    var probes:Buffer<Probe>=Buffer.empty();
    for site in receivers(c,q,taps) {
        var rays:Buffer<Ray>=Buffer.empty();
        var index:u32=0;
        for light in plan.lights {
            let nl=r.dot(site.basis.n,light.direction);
            let response=if sites.len()==0 {incidence(c,nl,light)} else {0f64};
            if nl>0f64 || response>0f64 {
                if q.receiveShadow {probes=probes.push(Probe{index:index,position:site.position,normal:site.shadow});}
                rays=rays.push(Ray{light:light,nl:nl,visible:1f64,response:response});
            }
            index=index+1;
        }
        sites=sites.push(Exposure{receiver:site,rays:rays.freeze()});
    }
    return Batch{context:c,taps:taps,sites:sites.freeze(),probes:probes.freeze()};
}
fn evaluate(plan:pbr.Plan,q:Sample,work:Batch,visibility:List<f64>)->Output {
    var sites:Buffer<Exposure>=Buffer.empty();
    var i:u32=0;
    for site in work.sites {
        var rays:Buffer<Ray>=Buffer.empty();
        for ray in site.rays {
            rays=rays.push(Ray{..ray,visible:visibility.at_or(i,1f64)});
            i=i+1;
        }
        sites=sites.push(Exposure{..site,rays:rays.freeze()});
    }
    let lit=integrate(plan,work.context,sites.freeze(),work.taps);
    return display(lit,work.context,plan.exposure,q.paintedFinish);
}
// A visibility callback is the plan's per-light shadow sampler. Pass
// fn(i,p,n)=>1f64 when there is no shadow map. The returned linear
// directSpecular replaces the caller's optional mutable scratch vector.
pub fn shade(plan:pbr.Plan,id:u32,q:Sample,visibility:fn(u32,r.Point,r.Point)->f64)->Output {
    let material=pbr.materialAt(plan,id);
    var output:Output=Output{color:q.color,directSpecular:q.directSpecular};
    let work=material.fold(fn(m)=>[batch(plan,id,q,m)],fn(e)=>[]);
    for item in work {
        let replies=item.probes.map(fn(probe)=>visibility(probe.index,probe.position,probe.normal));
        output=evaluate(plan,q,item,replies);
    }
    return output;
}
