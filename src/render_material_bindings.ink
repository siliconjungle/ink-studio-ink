module Studio.RenderMaterialBindings;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "render_material_controls.ink" as c;
import "render_material.ink" as mat;
import "render_material_optics.ink" as optics;
import "render_optical_frame.ink" as view;
import "rig.ink" as r;
import "splats_frames.ink" as posed;
import "surface_look.ink" as look;

// Keep the builder's one-based surfaceData binding and 512-splat dirty
// pages. An edit returns a new immutable world with the old geometry.
record World {
    count:u32,geometry:posed.World,surfaces:List<look.Surface>,opticalSplats:Option<List<f32>>,
    animRows:Option<List<u32>>,materialRevision:u32,
}
record Receipt {world:World,binding:u32,count:u32,controls:c.Controls,}
pub fn world(geometry:posed.World,surfaces:List<look.Surface>)->World {
    return World{count:quot_or(length(geometry.data),16,0),geometry:geometry,surfaces:surfaces,
        opticalSplats:None,animRows:None,materialRevision:0};
}
fn available(w:World)->Bool {
    if w.count>quot_or(length(w.geometry.data),16,0) || w.count>quot_or(length(w.geometry.surfaceData),8,0) {return false;}
    return w.opticalSplats.fold(fn(a)=>length(a)==w.count*12,fn(unit)=>true);
}
fn controls(settings:j.Json,raw:j.Json,replace:Bool)->Result<c.Controls,String> {
    let patch=c.controls(raw)?;
    if replace {return c.describe(raw);}
    let old=d.get(settings,"materialControls");
    let combined=d.overlay(old,patch);
    let coat=v.get(patch,"coating");
    if !d.object(coat) {return c.describe(combined);}
    let next=d.overlay(d.get(old,"coating"),v.fields(coat));
    return c.describe(d.overlay(combined,[d.member("coating",next)]));
}
fn prepare(settings:j.Json,raw:j.Json,replace:Bool)->Result<mat.Prepared,String> {
    let next=controls(settings,raw,replace)?;
    let input=j.object([d.member("surface",settings),d.member("albedo",d.get(settings,"materialBaseColor"))]);
    return mat.prepare(input,mat.options(),next);
}
fn profile(slab:Option<optics.Slab>)->List<f32> {
    return slab.fold(fn(s)=>optics.pack(s).map(fn(n)=>f32_from_f64(n)),fn(unit)=>[]);
}
record Changes {profiles:Buffer<f32>,dirty:Buffer<u32>,count:u32,active:Bool,}
fn start(w:World,allocate:Bool)->Changes {
    let prior=w.opticalSplats.fold(fn(a)=>a,fn(unit)=>[]);
    let profiles=if allocate && length(prior)==0 {buffer_fill(w.count*12,0.0)} else {buffer(prior)};
    let flags=w.animRows.fold(fn(a)=>a,fn(unit)=>[]);
    return Changes{profiles:profiles,dirty:buffer(flags),count:0,active:false};
}
fn put(rows:Buffer<f32>,at:u32,p:List<f32>)->Buffer<f32> {
    if rows.len()==0 {return rows;}
    return repeat(12,rows,fn(k)=>fn(a)=>a.set(at+k,p.at_or(k,0.0)));
}
fn recordPage(rows:Buffer<u32>,page:u32)->Buffer<u32> {
    if page>=rows.len() {return rows;}
    return rows.set(page,1);
}
fn edit(s:Changes,i:u32,binding:f64,ids:List<f32>,prior:List<f32>,p:List<f32>)->Changes {
    if posed.value(ids,i*8)!=binding {
        let active=s.active || posed.value(prior,i*12+3)>0f64;
        return Changes{profiles:s.profiles,dirty:s.dirty,count:s.count,active:active};
    }
    return Changes{profiles:put(s.profiles,i*12,p),dirty:recordPage(s.dirty,wrapping_shr(i,9)),
        count:s.count+1,active:s.active || length(p)>0};
}
fn editRows(w:World,binding:u32,p:List<f32>)->Changes {
    let ids=w.geometry.surfaceData;
    let prior=w.opticalSplats.fold(fn(a)=>a,fn(unit)=>[]);
    let key=f64_from_u32(binding);
    return repeat_until(w.count,start(w,length(p)>0),fn(s)=>false,fn(i)=>fn(s)=>edit(s,i,key,ids,prior,p));
}
fn changed(w:World,binding:u32,surface:look.Surface,s:Changes)->World {
    let tables=buffer(w.surfaces).set(binding-1,surface).freeze();
    let profiles:Option<List<f32>>=if s.active {Some(s.profiles.freeze())} else {None};
    let flags:Option<List<u32>>=if w.animRows==None {None} else {Some(s.dirty.freeze())};
    return World{..w,surfaces:tables,opticalSplats:profiles,animRows:flags,materialRevision:w.materialRevision+1};
}
// KIT.material.update
pub fn update(w:World,binding:u32,patch:j.Json,replace:Bool)->Result<Receipt,String> {
    if binding==0 || binding>length(w.surfaces) || !available(w) {return Err("Expected a one-based surface binding");}
    let surface=w.surfaces.at_or(binding-1,look.Surface{settings:j.null(),facingRamp:None});
    if !d.object(d.get(surface.settings,"materialControls")) {return Err("Surface has no material controls");}
    let candidate=prepare(surface.settings,patch,replace)?;
    let rows=editRows(w,binding,profile(candidate.optical));
    let touched=rows.count;
    if touched==0 {return Err("Material binding has no carrier splats");}
    let next=changed(w,binding,look.Surface{..surface,settings:candidate.surface},rows);
    return Ok(Receipt{world:next,binding:binding,count:touched,controls:candidate.controls});
}
pub fn render(w:World,time:f64,camera:view.Camera,positions:Option<List<r.Point>>,reuse:Buffer<f32>)->Option<List<f32>> {
    return view.render(w.geometry,time,w.opticalSplats,camera,positions,reuse);
}
