module Studio.RenderRelightScene;

import "std:json" as j;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "facing_colors.ink" as colors;
import "render_material_bindings.ink" as material;
import "geometry_math.ink" as g;
import "render_relight_frame.ink" as light;
import "render_relight_rows.ink" as rows;
import "render_optical_frame.ink" as optical;
import "render_stage_select.ink" as names;
import "render_shadow_art.ink" as art;
import "splats_frames.ink" as posed;

// cli/render.js prepares the relative and optical tables from the same
// animated centers. A light-only scene can omit the optical storage and
// a material-only scene can omit the relative table.
record Scene {world:material.World,targets:names.Selection,live:Option<rows.Live>,}
record Camera {time:f64,timeline:light.Timeline,lens:optical.Camera,}
record Tables {relight:Option<List<f32>>,optical:Option<List<f32>>,}
record Storage {gains:Buffer<f32>,slabs:Buffer<f32>,}
record Fragment {rgb:r.Point,alpha:f64,}
pub fn storage()->Storage {return Storage{gains:Buffer.empty(),slabs:Buffer.empty()};}
fn label(settings:j.Json)->String {
    let id=v.text(v.get(v.fields(settings),"id"));
    return if art.named(id) {id} else {""};
}
fn attach(w:material.World,selection:names.Selection)->names.Selection {
    if length(w.surfaces)==0 {return selection;}
    let metadata=selection.meta;
    let surfaces=w.surfaces.map(fn(q)=>label(q.settings));
    return names.Selection{..selection,meta:art.Metadata{..metadata,surfaces:surfaces}};
}
pub fn scene(w:material.World,selection:names.Selection)->Scene {
    return Scene{world:w,targets:attach(w,selection),live:None};
}
fn receivers(s:Scene)->rows.Scene {
    return rows.Scene{count:s.world.count,world:s.world.geometry,targets:s.targets,live:s.live};
}
fn positions(pose:Option<rows.Live>)->Option<List<r.Point>> {
    return pose.fold(fn(q)=>Some(q.positions),fn(unit)=>None);
}
pub fn render(s:Scene,plan:Option<light.Plan>,camera:Camera,reuse:Storage)->Result<Tables,String> {
    let sampled=light.frame(plan,camera.timeline);
    let problem=sampled.fold(fn(q)=>"",fn(issue)=>issue);
    if problem!="" {return Err(problem);}
    let rig=sampled.fold(fn(q)=>q,fn(issue)=>None);
    let gains=rows.render(receivers(s),rig,camera.time,reuse.gains);
    let slabs=material.render(s.world,camera.time,camera.lens,positions(s.live),reuse.slabs);
    return Ok(Tables{relight:gains,optical:slabs});
}
// Apply to the finished material, including fine texels. Contact light,
// directional probes and scene effects may still consume this RGB before
// the slab return is composed.
fn gain(x:f64,y:f64)->f64 {return r.min(1f64,x*y);}
fn channel(table:List<f32>,i:u32,c:r.Point)->r.Point {
    let at=i*4;
    if posed.value(table,at+3)==0f64 {return c;}
    return r.point(gain(c.x,posed.value(table,at)),gain(c.y,posed.value(table,at+1)),gain(c.z,posed.value(table,at+2)));
}
pub fn relight(t:Tables,i:u32,c:r.Point)->r.Point {
    return t.relight.fold(fn(table)=>channel(table,i,c),fn(unit)=>c);
}
fn through(table:List<f32>,i:u32,f:Fragment)->Fragment {
    let at=i*12;
    if posed.value(table,at+3)==0f64 {return f;}
    let tint=if posed.value(table,at+4)>=0f64 {posed.triple(table,at+4)} else {f.rgb};
    let reflect=posed.triple(table,at+8);
    let rgb=r.add(r.scale(tint,posed.value(table,at+1)),r.scale(reflect,posed.value(table,at+2)));
    return Fragment{rgb:rgb,alpha:f.alpha*posed.value(table,at)};
}
pub fn slab(t:Tables,i:u32,f:Fragment)->Fragment {
    return t.optical.fold(fn(table)=>through(table,i,f),fn(unit)=>f);
}
pub fn shade(t:Tables,i:u32,f:Fragment)->Fragment {
    return slab(t,i,Fragment{..f,rgb:relight(t,i,f.rgb)});
}

// A fine tile stores four six-bit palette indices on each row. The
// caller supplies the projected camera axes and the existing texture
// weight after the normal fine-detail eligibility and budget checks.
record Fine {data:List<f32>,palette:List<u32>,}
record Projection {x:r.Point,y:r.Point,scale:f64,dx:f64,dy:f64,weight:f64,}
fn cell(vv:f64)->u32 {return v.as_word(r.min(3f64,r.max(0f64,floor(vv*2f64+2f64))));}
fn slot(a:List<f32>,at:u32,p:Projection)->u32 {
    let x=posed.triple(a,at+4);
    let y=posed.triple(a,at+8);
    let aa=r.dot(p.x,x)*p.scale;
    let ab=r.dot(p.x,y)*p.scale;
    let ba=r.dot(p.y,x)*p.scale;
    let bb=r.dot(p.y,y)*p.scale;
    let det=aa*bb-ab*ba;
    if g.abs(det)<=1e-4f64*(g.abs(aa*bb)+g.abs(ab*ba)+1e-9f64) {return 64;}
    let u=cell((bb/det)*p.dx+(-ab/det)*p.dy);
    let vv=cell((-ba/det)*p.dx+(aa/det)*p.dy);
    let word=v.as_word(posed.value(a,at+vv));
    return wrapping_shr(word,u*6)&63;
}
pub fn fine(t:Fine,i:u32,key:f32,p:Projection,base:r.Point)->r.Point {
    let at=i*12;
    if p.weight<=0f64 || posed.value(t.data,at+11)==0f64 || t.data.at_or(at+7,0.0)!=key {return base;}
    let index=slot(t.data,at,p);
    if index>=64 || index>=length(t.palette) {return base;}
    let pigment=colors.rgb(t.palette.at_or(index,0));
    return r.add(r.scale(pigment,p.weight),r.scale(base,1f64-p.weight));
}
