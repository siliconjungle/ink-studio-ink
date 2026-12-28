module Studio.SplatInteraction;

import "splats_lod.ink" as lod;
import "render_shadow_art.ink" as owners;
import "js_number.ink" as number;
import "rig.ink" as rig;

// KIT.splatInteractionDetail. The visible count excludes spare slots.
// Override lists take precedence even if present and empty, just as a
// freshly detached scene can replace its original owner table.
record Range {start:f64,end:Option<f64>,bias:f64,}
record World {
    count:u32,data:List<f32>,metadata:owners.Metadata,normals:List<f32>,
    ownerIds:Option<List<owners.Label>>,objectSlots:Option<List<u32>>,materialSlots:Option<List<u32>>,
    surfaceNormals:Option<List<f32>>,fine:List<f32>,surfaceData:List<f32>,materialAlbedo:List<u32>,
    materialPixelStyles:List<f32>,footprints:List<u32>,engraving:List<u32>,back:List<u32>,sortRanges:List<Range>,
}
pub fn world(count:u32,data:List<f32>)->World {
    return World{count:count,data:data,metadata:owners.unnamed(),normals:[],ownerIds:None,
        objectSlots:None,materialSlots:None,surfaceNormals:None,fine:[],surfaceData:[],materialAlbedo:[],
        materialPixelStyles:[],footprints:[],engraving:[],back:[],sortRanges:[]};
}
record Inputs {
    slots:List<u32>,materials:List<u32>,normals:List<f32>,preserved:List<Bool>,ordered:List<Bool>,
}
record Detail {cell:f64,plan:lod.Level,}

// Bounds follow typed-array fill. Negative offsets count backwards from
// the end of the live prefix, and a zero bias leaves the group untouched.
fn offset(value:f64,count:u32)->u32 {
    if is_nan(value) {return 0;}
    let size=f64_from_u32(count);
    let i=trunc(value);
    if i>=size {return count;}
    if i<= -size {return 0;}
    return number.uint32(if i<0f64 {size+i} else {i});
}
fn ordered(w:World)->List<Bool> {
    if length(w.back)==0 && length(w.sortRanges)==0 {return [];}
    var flags:Buffer<Bool>=buffer_fill(w.count,false);
    for i in w.back {if i<w.count {flags=flags.set(i,true);}}
    for span in w.sortRanges {
        if number.truthy(span.bias) {
            let a=offset(span.start,w.count);
            let b=span.end.fold(fn(v)=>offset(v,w.count),fn(unit)=>w.count);
            if a<b {
                flags=repeat_until(b-a,flags,fn(v)=>false,fn(i)=>fn(v)=>v.set(a+i,true));
            }
        }
    }
    return flags.freeze();
}
fn preserved(labels:List<owners.Label>,keep:List<owners.Label>)->List<Bool> {
    if length(keep)==0 {return [];}
    return labels.map(fn(id)=>foldl(keep,false,fn(key)=>fn(hit)=>hit || key==id));
}
fn inputs(w:World,keep:List<owners.Label>)->Inputs {
    let names=w.ownerIds.fold(fn(v)=>v,fn(unit)=>w.metadata.objects);
    return Inputs{slots:w.objectSlots.fold(fn(v)=>v,fn(unit)=>w.metadata.objectIds),
        materials:w.materialSlots.fold(fn(v)=>v,fn(unit)=>w.metadata.materialIds),
        normals:w.surfaceNormals.fold(fn(v)=>v,fn(unit)=>w.normals),preserved:preserved(names,keep),ordered:ordered(w)};
}
fn read(values:List<f32>,i:u32)->f64 {return f64_from_f32(values.at_or(i,0.0));}
fn component(values:List<f32>,i:u32)->f64 {
    let v=read(values,i);
    return if number.truthy(v) {v} else {0f64};
}
fn position(data:List<f32>,i:u32)->rig.Point {return rig.point(read(data,i),read(data,i+1),read(data,i+2));}
fn normal(values:List<f32>,i:u32)->rig.Point {
    return rig.point(component(values,i),component(values,i+1),component(values,i+2));
}
fn labels(w:World,t:Inputs,i:u32,owner:u32)->List<f64> {
    return [f64_from_u32(owner),f64_from_u32(t.materials.at_or(i,0)),f64_from_u32(w.metadata.targetIds.at_or(i,0)),
        component(w.surfaceData,i*8),f64_from_u32(w.materialAlbedo.at_or(i,0)),component(w.materialPixelStyles,i*4)];
}
fn row(w:World,t:Inputs,i:u32)->lod.Input {
    let owner=t.slots.at_or(i,0);
    let locked=t.preserved.at_or(owner,false) || t.ordered.at_or(i,false) ||
        w.footprints.at_or(i,0)!=0 || w.engraving.at_or(i,0)!=0;
    let at=i*16;
    let names:List<f64>=if locked {[]} else {labels(w,t,i,owner)};
    return lod.Input{p:position(w.data,at),normal:normal(t.normals,i*3),alpha:read(w.data,at+3),
        flags:read(w.data,at+11),fine:read(w.fine,i*12+11),style:read(w.materialPixelStyles,i*4+1),
        locked:locked,labels:names,variance:[]};
}
fn measure(data:List<f32>,i:u32)->lod.Measure {
    let at=i*16;
    return lod.Measure{point:position(data,at),variance:read(data,at+4)+read(data,at+8)+read(data,at+10)};
}

fn density(w:World,cell:f64,t:Inputs)->Detail {
    let data=w.data;
    let plan=lod.compileRows(w.count,cell,fn(i)=>row(w,t,i),fn(i)=>measure(data,i));
    return Detail{cell:cell,plan:plan};
}
// l4-splat-interaction.js reserves 25 bits for the sample ID and five
// for its scale. Too many valid rows disable this optional density pass.
pub fn compile(w:World,cell:f64,preserveOwners:List<owners.Label>)->Result<Option<Detail>,String> {
    if !(cell>0f64) || !is_finite(cell) {return Err("Invalid splat interaction cell");}
    if w.count>wrapping_shr(length(w.data),4) {return Err("Invalid splat interaction world");}
    if w.count>=33554432 {return Ok(None);}
    return Ok(Some(density(w,cell,inputs(w,preserveOwners))));
}
pub fn restore(d:Detail,edited:List<u32>,hidden:List<u32>,isHidden:fn(u32)->Bool)->lod.Restore {
    return lod.restoreVisible(d.plan.representative,d.plan.next,edited,hidden,isHidden);
}
