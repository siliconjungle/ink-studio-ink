module Studio.ShadeFrames;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_number.ink" as numbers;
import "geometry_profile.ink" as ranges;
import "splats_frames.ink" as frames;
import "splats_curve.ink" as tags;
import "splats_strands.ink" as strands;
import "portcolor_rest.ink" as rest;
import "lighting_materials.ink" as materials;
import "lighting_targets.ink" as labels;
import "render_stage_select.ink" as selectors;
import "render_shadow_art.ink" as art;
import "shade_pbr.ink" as pbr;

// Splat frames supply the evaluated pose. Captured harmonic normals are
// deliberately separate from the artist normals already resolved there.
record World {
    count:u32,splats:frames.World,harmonics:List<f32>,curveRest:List<f32>,curveStations:List<f64>,
    targets:selectors.Selection,
}
pub fn world(splats:frames.World)->World {
    return World{count:quot_or(length(splats.data),16,0),splats:splats,harmonics:[],curveRest:[],curveStations:[],
        targets:selectors.selection(art.unnamed())};
}
fn flatten(a:r.Matrix)->List<f64> {
    return [a.x.x,a.x.y,a.x.z,a.y.x,a.y.y,a.y.z,a.z.x,a.z.y,a.z.z];
}
fn matrix(a:List<f64>)->r.Matrix {
    return r.axes(pbr.point(a),pbr.point(a.drop(3)),pbr.point(a.drop(6)));
}
fn covariance(data:List<f32>,q:u32)->r.Matrix {
    return frames.symmetric(frames.triple(data,q+4),frames.triple(data,q+8));
}
fn principal(data:List<f32>,i:u32,basis:Option<r.Matrix>)->r.Point {
    let a=basis.fold(fn(b)=>frames.covariance(data,i*16,b),fn(e)=>covariance(data,i*16));
    let regular=rest.regularize(flatten(a));
    if length(regular)==0 {return r.zero();}
    let shape=matrix(regular);
    if !rest.invertible(g.det(shape)) {return r.zero();}
    let inverse=g.inv(shape);
    var axis:r.Point=pbr.point(rest.longest(flatten(inverse)));
    for iteration in rest.iterations() {axis=pbr.unit(r.apply(inverse,axis),r.zero());}
    return axis;
}
pub fn splatNormal(w:World,i:u32,frame:frames.Frame)->r.Point {
    if frame.normal!=None {return frame.normal.fold(fn(n)=>n,fn(unit)=>r.zero());}
    let captured=frames.triple(w.harmonics,i*3);
    if numbers.truthy(captured.x) || numbers.truthy(captured.y) || numbers.truthy(captured.z) {
        return pbr.unit(r.apply(frame.worldNormal,captured),r.zero());
    }
    return principal(w.splats.data,i,frame.basis.covariance);
}
fn key(w:World,i:u32)->selectors.Key {
    let group=art.group(w.targets.meta,w.splats.surfaceData,i);
    return selectors.Key{index:group,glass:labels.glass(frames.value(w.splats.data,16*i+11))};
}
// Materialize the resolver for the current live metadata. Repeating
// object/material/target/surface keys pay for one selector walk.
pub fn splatBindings(w:World,plan:pbr.Plan)->List<u32> {
    var cache:Map<u64,List<selectors.Entry>>=Map.empty();
    var ids:Buffer<u32>=Buffer.empty();
    for i in ranges.indices(w.count) {
        let k=key(w,i);
        let hash=selectors.fingerprint(k);
        let bucket=cache.get_or(hash,[]);
        let slot=selectors.find(bucket,k);
        if slot==4294967295 {
            let id=pbr.resolve(plan,selectors.identify(w.targets,k));
            cache=cache.set(hash,bucket.concat([selectors.Entry{key:k,slot:id}]));
            ids=ids.push(id);
        } else {ids=ids.push(slot);}
    }
    return ids.freeze();
}

record Span {shape:strands.Shape,section:f64,group:f64,support:f64,}
fn span(data:List<f32>,q:u32,scale:f64)->Option<Span> {
    let marker=frames.value(data,q+15);
    let group=tags.curveGroup(marker);
    let section=strands.section(marker,group);
    let radius=frames.value(data,q+12);
    let half=frames.value(data,q+13);
    if !strands.isRow(section,frames.value(data,q+11),radius,half) {return None;}
    let c=covariance(data,q);
    let shape=if section==0f64 {strands.dimensions(c,radius,half,scale)} else {
        strands.profile(c,radius,half,frames.value(data,q+14),scale,tags.curveUnits(radius,half))
    };
    if !(shape.radius>0f64) {return None;}
    let support=tags.curveSupport(section,group,group==0f64 && -161291.375f64-marker>=3f64);
    return Some(Span{shape:shape,section:section,group:group,support:support});
}
fn regular(frame:frames.Frame)->List<List<f64>> {
    let columns=r.transpose(frame.localOffset);
    let moved=r.apply(frame.localOffset,frame.position);
    return rest.affine(pbr.components(frame.rest),[pbr.components(columns.x),pbr.components(columns.y),
        pbr.components(columns.z),pbr.components(moved)]);
}
fn slice(data:List<f32>,start:u32,n:u32)->List<f64> {
    return data.drop(start).take(n).map(fn(v)=>f64_from_f32(v));
}
fn curved(w:World,i:u32,frame:frames.Frame,s:Span)->List<List<f64>> {
    let stored=slice(w.curveRest,i*16,16);
    let authored=w.curveStations.drop(i*7+4).take(3);
    let shape=s.shape;
    let columns=rest.curve_offsets(stored,pbr.components(shape.axis),authored,shape.half,shape.radius,pbr.components(frame.position));
    // curveRest is a Float32Array. Its subarray.map rounds each column,
    // including the mapped center, before subtracting it from the origin.
    let rounded=columns.map(fn(column)=>column.map(fn(v)=>f64_from_f32(f32_from_f64(v))));
    return rest.affine(stored.take(3),rounded);
}
pub fn restTransform(w:World,i:u32,frame:frames.Frame)->Option<List<List<f64>>> {
    let recorded=frames.value(w.curveRest,i*16+3)!=0f64;
    let shape:Option<Span>=if recorded {span(w.splats.data,i*16,1f64)} else {None};
    let rows=shape.fold(fn(s)=>curved(w,i,frame,s),fn(e)=>regular(frame));
    if length(rows)==0 {return None;}
    return Some(rows);
}
pub fn restPoint(affine:Option<List<List<f64>>>,point:r.Point)->r.Point {
    return affine.fold(fn(rows)=>pbr.point(rows.map(fn(row)=>materials.affine(row,point.x,point.y,point.z))),fn(e)=>point);
}
record RestTable {offsets:Option<List<f32>>,transforms:List<f64>,}
record Writer {offsets:Buffer<f32>,transforms:Buffer<f64>,}
fn insert(state:Writer,count:u32,i:u32,rows:List<List<f64>>)->Writer {
    let slots=rest.slot(f64_from_u32(count),f64_from_u32(i),f64_from_u32(state.transforms.len()));
    let offset=f32_from_f64(slots.at_or(1,0f64));
    let offsets=if state.offsets.len()==0 {buffer_fill(count*4,0.0)} else {state.offsets};
    var values:Buffer<f64>=state.transforms;
    for row in rows {for value in row {values=values.push(value);}}
    return Writer{offsets:offsets.set(i*4,offset),transforms:values};
}
fn recorded(plan:pbr.Plan,id:u32)->Bool {
    return pbr.materialAt(plan,id).fold(fn(m)=>length(m.ramps.marks)>0,fn(e)=>false);
}
fn store(state:Writer,w:World,i:u32,frame:frames.Frame)->Writer {
    let transform=restTransform(w,i,frame);
    return transform.fold(fn(rows)=>insert(state,w.count,i,rows),fn(e)=>state);
}
// Leave offsets absent when there are no non-identity transforms on
// painted receivers. Nonzero offsets address the shared texel stream.
pub fn restTable(w:World,plan:pbr.Plan,frameAt:fn(u32)->frames.Frame,materialAt:fn(u32)->u32)->RestTable {
    var state:Writer=Writer{offsets:Buffer.empty(),transforms:Buffer.empty()};
    if plan.hasBands {
        for i in ranges.indices(w.count) {
            if recorded(plan,materialAt(i)) {state=store(state,w,i,frameAt(i));}
        }
    }
    let offsets:Option<List<f32>>=if state.offsets.len()==0 {None} else {Some(state.offsets.freeze())};
    return RestTable{offsets:offsets,transforms:state.transforms.freeze()};
}
