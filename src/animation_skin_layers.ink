module Studio.AnimationSkinLayers;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_correctives.ink" as c;
import "animation_skin_pose.ink" as live;
import "animation_spine_pose.ink" as packed;
import "animation_skeleton.ink" as sk;
import "deform_splats.ink" as d;

// KIT.poseCorrectives. The live rig stays on the unexpanded palette for
// the next pose, mesh and curve drivers. frame produces the drawing copy.
record Driver {part:u32,radius:f64,at:r.Matrix,}
record Rest {id:u32,p:r.Point,tag:r.Point,}
record Row {rest:Rest,delta:r.Point,gradient:r.Matrix,}
record Layer {id:String,joints:List<Driver>,rows:List<Row>,}
record TargetRow {rest:Rest,first:u32,second:u32,edits:List<c.Edit>,}
record Editor {layers:List<Layer>,targets:List<TargetRow>,base:u32,count:u32,}
record Frame {display:live.Live,weights:List<f64>,}
pub fn empty(n:u32)->Editor {return Editor{layers:[],targets:[],base:n,count:n};}
pub fn driver(part:u32,radius:f64,rotations:List<r.Matrix>)->Driver {
    return Driver{part:part,radius:radius,at:c.driver(rotations.at_or(part,r.identity()))};
}
fn validDrivers(joints:List<Driver>,n:u32)->Bool {
    var seen:Map<u32,Bool>=Map.empty();
    var ok:Bool=length(joints)>0 && length(joints)<=8;
    for j in joints {
        ok=ok && j.part<n && !seen.get_or(j.part,false) && j.radius>0f64 && j.radius<=180f64 && c.rotation(j.at);
        seen=seen.set(j.part,true);
    }
    return ok;
}
fn rest(data:List<f32>,id:u32)->Rest {return Rest{id:id,p:d.read(data,id*16),tag:d.read(data,id*16+12)};}
fn skin(a:Rest,rig:packed.Rig)->c.Skin {
    let first=sk.transform(rig,m.unsigned(a.tag.x));
    let second=if a.tag.z>0f64 {sk.transform(rig,m.unsigned(a.tag.y))} else {first};
    return c.Skin{p:a.p,primary:first,secondary:second,blend:a.tag.z};
}
fn editable(s:live.Live,id:u32,owned:List<Bool>)->Bool {
    return !owned.at_or(id,false) && c.skinned(f64_from_f32(s.world.data.at_or(id*16+11,0.0)));
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn brush(strokes:List<c.Stroke>)->Bool {
    return length(strokes)>0 && length(strokes)<=64 &&
        foldl(strokes,true,fn(v)=>fn(ok)=>ok && finite(v.at) && finite(v.move) && c.stroke(v.move,v.radius));
}
// An empty selection mask means all carried splats. The ownership mask
// is absolute, as in KIT.bones.bind.
pub fn capture(s:live.Live,id:String,joints:List<Driver>,strokes:List<c.Stroke>,select:List<Bool>,owned:List<Bool>)->Result<Layer,String> {
    if id=="" || !brush(strokes) || !validDrivers(joints,length(s.bones.dirty)) {return Err("Invalid corrective definition");}
    var rows:Buffer<Row>=Buffer.empty();
    var ok:Bool=true;
    for i in s.binding.boned {
        if editable(s,i,owned) && select.at_or(i,length(select)==0) {
            let a=rest(s.world.data,i);
            let v=c.capture(skin(a,s.bones),strokes);
            if v.status==1 {rows=rows.push(Row{rest:a,delta:v.delta,gradient:v.gradient});}
            if v.status>1 {ok=false;}
        }
    }
    let list=rows.freeze();
    if !ok || length(list)==0 || length(list)>4096 {return Err("Sculpt missed the selection, folded, or exceeded its budget");}
    return Ok(Layer{id:id,joints:joints,rows:list});
}
fn bounded(v:r.Point)->Bool {return finite(v) && m.abs(v.x)<=1000f64 && m.abs(v.y)<=1000f64 && m.abs(v.z)<=1000f64;}
fn validRow(s:live.Live,a:Row,owned:List<Bool>,allowed:List<Bool>)->Bool {
    let id=a.rest.id;
    return allowed.at_or(id,false) && editable(s,id,owned) && a.rest==rest(s.world.data,id) &&
        bounded(a.delta) && bounded(a.gradient.x) && bounded(a.gradient.y) && bounded(a.gradient.z);
}
record Plan {order:Buffer<Rest>,edits:Map<u32,List<c.Edit>>,ok:Bool,}
fn compileLayer(old:Plan,s:live.Live,l:Layer,slot:u32,owned:List<Bool>,allowed:List<Bool>)->Plan {
    var order:Buffer<Rest>=old.order;
    var edits:Map<u32,List<c.Edit>>=old.edits;
    var seen:Map<u32,Bool>=Map.empty();
    var ok:Bool=old.ok;
    for row in l.rows {
        let i=row.rest.id;
        ok=ok && !seen.get_or(i,false) && validRow(s,row,owned,allowed);
        seen=seen.set(i,true);
        let list=edits.get_or(i,[]);
        if length(list)==0 {order=order.push(row.rest);}
        let edit=c.Edit{slot:slot,delta:row.delta,gradient:row.gradient};
        edits=edits.set(i,buffer(list).push(edit).freeze());
    }
    return Plan{order:order,edits:edits,ok:ok};
}
fn allocate(plan:Plan,layers:List<Layer>,base:u32)->Result<Editor,String> {
    let order=plan.order.freeze();
    if !plan.ok || length(order)>4096 {return Err("Invalid corrective rows or stale rest binding");}
    var n:u32=base;
    var targets:Buffer<TargetRow>=Buffer.empty();
    for a in order {
        let other=if a.tag.z>0f64 {n+1} else {0};
        targets=targets.push(TargetRow{rest:a,first:n,second:other,edits:plan.edits.get_or(a.id,[])});
        n=n+(if other>0 {2} else {1});
    }
    if n>65535 {return Err("Corrective palette exceeds bone budget");}
    return Ok(Editor{layers:layers,targets:targets.freeze(),base:base,count:n});
}
pub fn set(s:live.Live,layers:List<Layer>,owned:List<Bool>)->Result<Editor,String> {
    if length(layers)>32 || !live.valid(s,s.bones) {return Err("Expected a base pose and at most 32 layers");}
    var selected:Buffer<Bool>=buffer_fill(wrapping_shr(length(s.world.data),4),false);
    for id in s.binding.boned {selected=selected.set(id,true);}
    let allowed=selected.freeze();
    var names:List<String>=[];
    var plan:Plan=Plan{order:Buffer.empty(),edits:Map.empty(),ok:true};
    var slot:u32=0;
    for l in layers {
        let ok=l.id!="" && foldl(names,true,fn(v)=>fn(unique)=>unique && v!=l.id) && validDrivers(l.joints,length(s.bones.dirty)) &&
            length(l.rows)>0 && length(l.rows)<=4096;
        names=buffer(names).push(l.id).freeze();
        plan=compileLayer(Plan{..plan,ok:plan.ok && ok},s,l,slot,owned,allowed);
        slot=slot+1;
    }
    return allocate(plan,layers,length(s.bones.dirty));
}
fn weight(l:Layer,rotations:List<r.Matrix>)->f64 {
    return c.weight(l.joints.map(fn(j)=>c.Driver{pose:c.driver(rotations.at_or(j.part,r.identity())),at:j.at,radius:j.radius}));
}
fn extend(editor:Editor,rig:packed.Rig,weights:List<f64>)->packed.Rig {
    var values:Buffer<f32>=buffer(rig.matrices);
    var flags:Buffer<u32>=buffer(rig.dirty);
    for i in packed.indices(editor.count-editor.base) {
        for k in 0..12 {values=values.push(0.0);}
        flags=flags.push(1);
    }
    for a in editor.targets {
        let pair=c.apply(c.Sample{skin:skin(a.rest,rig),edits:a.edits},weights);
        values=packed.write(values,a.first,pair.first);
        if a.second!=0 {values=packed.write(values,a.second,pair.second);}
    }
    return packed.Rig{matrices:values.freeze(),dirty:flags.freeze()};
}
pub fn viewFrame(editor:Editor,s:live.Live,weights:List<f64>)->Result<live.Live,String> {
    if editor.base!=length(s.bones.dirty) || length(weights)!=length(editor.layers) {return Err("Corrective pose mismatch");}
    if length(editor.targets)==0 {return Ok(s);}
    var out:Buffer<f32>=buffer(s.world.data);
    var rows:Buffer<u32>=buffer(s.rows);
    var ok:Bool=true;
    for a in editor.targets {
        let id=a.rest.id;
        ok=ok && editable(s,id,[]) && rest(s.world.data,id)==a.rest;
        out=out.set(id*16+12,f32_from_f64(f64_from_u32(a.first))).set(id*16+13,f32_from_f64(f64_from_u32(a.second)));
        rows=rows.set(wrapping_shr(id,9),1);
    }
    if !ok {return Err("Corrected splat was detached or rebound");}
    let world=d.World{..s.world,data:out.freeze()};
    return Ok(live.Live{..s,world:world,rows:rows.freeze(),bones:extend(editor,s.bones,weights)});
}
pub fn frame(editor:Editor,s:live.Live,rotations:List<r.Matrix>)->Result<Frame,String> {
    if !foldl(editor.layers,true,fn(l)=>fn(ok)=>ok && validDrivers(l.joints,length(rotations))) {return Err("Unknown pose driver");}
    let weights=editor.layers.map(fn(l)=>weight(l,rotations));
    let v=viewFrame(editor,s,weights)?;
    return Ok(Frame{display:v,weights:weights});
}

// KIT.poseCorrectives.meshPose. Resolve a part to its first slot, unless
// an explicit slot was supplied for that mesh joint. Rotations are still
// indexed by declaration order, independent of the mesh's joint order.
record Joint {part:u32,slot:Option<u32>,}
record MeshPose {matrices:List<f32>,rotations:List<r.Matrix>,}
pub fn meshPose(base:packed.Rig,first:List<u32>,rotations:List<r.Matrix>,joints:List<Joint>)->Result<MeshPose,String> {
    let n=length(base.dirty);
    if length(base.matrices)!=12*n || length(first)!=length(rotations) {return Err("Invalid mesh pose source");}
    let slots=joints.map(fn(j)=>j.slot.fold(fn(i)=>i,fn(unit)=>first.at_or(j.part,n)));
    if !foldl(slots,true,fn(i)=>fn(ok)=>ok && i<n) {return Err("Unknown mesh joint or bone");}
    var out:Buffer<f32>=Buffer.empty();
    for i in slots {
        for j in 0..12 {out=out.push(base.matrices.at_or(i*12+j,0.0));}
    }
    return Ok(MeshPose{matrices:out.freeze(),rotations:rotations.map(fn(v)=>c.driver(v))});
}
