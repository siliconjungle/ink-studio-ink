module Studio.ShadeShadows;

import "geometry_profile.ink" as ranges;
import "js_number.ink" as number;
import "splats_frames.ink" as frames;
import "render_shadow_art.ink" as art;
import "shade_pbr.ink" as pbr;
import "shade_frames.ink" as carriers;
import "shade_depth.ink" as depth;
import "shade_shadow_map.ink" as projection;
import "shade_shadow_scene.ink" as scene;
import "shade_shadow_mesh.ink" as mesh;
import "shade_cutouts.ink" as cutouts;
import "shade_strands.ink" as curves;
import "shade_strand_map.ink" as strands;

// Frames, surface cells and animated curve windows refer to the same
// evaluation time. The caller can reuse the renderer's posed frame cache.
record World {
    geometry:carriers.World,back:List<u32>,shadowArt:Option<art.Settings>,curves:curves.Source,cutouts:cutouts.Source,
}
record Options {
    layers:List<mesh.Layer>,shadowArt:Option<art.Settings>,footprint:f64,enabled:Bool,curveMode:String,
}
pub fn world(geometry:carriers.World)->World {
    return World{geometry:geometry,back:[],shadowArt:None,curves:curves.empty(),cutouts:cutouts.empty()};
}
pub fn options()->Options {
    return Options{layers:[],shadowArt:None,footprint:0f64,enabled:true,curveMode:"curves"};
}
record Selection {index:u32,curve:Bool,disk:Bool,}
fn select(w:World,casts:Option<List<Bool>>,geometry:Bool)->List<Selection> {
    let data=w.geometry.splats.data;
    var back:Map<u32,Bool>=Map.empty();
    for i in w.back {back=back.set(i,true);}
    var out:Buffer<Selection>=Buffer.empty();
    for index in ranges.indices(w.geometry.count) {
        if !back.contains(index) && casts.fold(fn(rows)=>rows.at_or(index,false),fn(e)=>true) {
            let curve=curves.isCurve(data,index);
            let flags=number.uint32(number.round(frames.value(data,16*index+11)));
            let disk=(flags & (16|64|256))==0;
            let selected=if curve {(w.curves.shadows.at_or(index,0)&1)!=0} else {disk};
            if selected {out=out.push(Selection{index:index,curve:curve && geometry,disk:disk});}
        }
    }
    return out.freeze();
}
record Job {
    lights:List<pbr.Light>,controls:Option<art.Settings>,receives:Option<List<Bool>>,footprint:f64,
    geometry:scene.Scene,selected:List<Selection>,
}
fn request(plan:Option<pbr.Plan>,w:World,config:Options)->Result<Option<Job>,String> {
    let lights=plan.fold(fn(p)=>p.lights,fn(e)=>[]);
    if !config.enabled || !foldl(lights,false,fn(s)=>fn(any)=>s.shadows || any) {return Ok(None);}
    let settings=if config.shadowArt!=None {config.shadowArt} else {w.shadowArt};
    let controls=art.prepare(settings)?;
    let meta=w.geometry.targets.meta;
    let surface=w.geometry.splats.surfaceData;
    let casts=art.bind(controls,meta,surface,w.geometry.count,true);
    let receives=art.bind(controls,meta,surface,w.geometry.count,false);
    let mask=controls.fold(fn(q)=>q.cast,fn(e)=>None);
    let geometry=scene.compile(w.cutouts,config.layers,mask)?;
    let rows=select(w,casts,config.curveMode!="splats");
    return Ok(Some(Job{lights:lights,controls:controls,receives:receives,footprint:config.footprint,
        geometry:geometry,selected:rows}));
}

record Posed {selection:Selection,frame:frames.Frame,}
record Casters {disks:List<frames.Frame>,curves:List<curves.Strand>,}
record Writer {disks:Buffer<frames.Frame>,curves:Buffer<curves.Strand>,}
fn disk(before:Writer,row:Posed)->Writer {
    if row.selection.disk && row.frame.opacity>=1f64 {return Writer{..before,disks:before.disks.push(row.frame)};}
    return before;
}
fn add(before:Writer,w:World,row:Posed)->Writer {
    let index=row.selection.index;
    let data=w.geometry.splats.data;
    let frame=row.frame;
    if frame.position.y< -30f64 || !(frame.opacity>0f64) {return before;}
    if !row.selection.curve {return disk(before,row);}
    let alpha=curves.opacity(w.curves,index,data,frame.opacity);
    if !(alpha>0f64) {return before;}
    let shape=curves.build(w.curves,index,data,frame,alpha);
    return shape.fold(fn(s)=>Writer{..before,curves:before.curves.push(s)},fn(e)=>disk(before,row));
}
fn casters(w:World,rows:List<Posed>)->Casters {
    var out:Writer=Writer{disks:Buffer.empty(),curves:Buffer.empty()};
    for row in rows {out=add(out,w,row);}
    return Casters{disks:out.disks.freeze(),curves:out.curves.freeze()};
}

fn project(sun:pbr.Light,staticScene:scene.Scene,source:Casters)->Result<Option<depth.Depth>,String> {
    if !sun.shadows {return Ok(None);}
    let axes=projection.axes(sun.direction);
    let objects=scene.project(staticScene,source.disks,axes);
    let spans=source.curves.map(fn(q)=>curves.project(q,axes));
    var bounds:projection.Bounds=objects.bounds;
    for item in spans {bounds=projection.union(bounds,item.box);}
    if !projection.contains(bounds) {return Ok(None);}
    let grid=projection.grid(sun,axes,bounds);
    let base=scene.raster(objects,grid);
    let map=strands.raster(base,grid,spans)?;
    return Ok(Some(map));
}
fn run(job:Job,source:Casters)->Result<Option<depth.Shadows>,String> {
    var out:Buffer<Option<depth.Depth>>=Buffer.empty();
    var present:Bool=false;
    var issue:String="";
    for sun in job.lights {
        if issue=="" {
            let layer=project(sun,job.geometry,source);
            issue=layer.fold(fn(q)=>"",fn(e)=>e);
            let d=layer.fold(fn(q)=>q,fn(e)=>None);
            present=present || d!=None;
            out=out.push(d);
        }
    }
    if issue!="" {return Err(issue);}
    if !present {return Ok(None);}
    return Ok(Some(depth.settings(out.freeze(),job.controls,job.footprint,job.receives)));
}
// Keep inactive lights in the returned list. Light indices must agree
// with both the BRDF's visibility calls and the packed uniform slots.
pub fn prepare(plan:Option<pbr.Plan>,w:World,frameAt:fn(u32)->frames.Frame,config:Options)->Result<Option<depth.Shadows>,String> {
    let job=request(plan,w,config)?;
    let ids=job.fold(fn(q)=>q.selected,fn(e)=>[]);
    let posed=ids.map(fn(s)=>Posed{selection:s,frame:frameAt(s.index)});
    let source=casters(w,posed);
    return job.fold(fn(q)=>run(q,source),fn(e)=>Ok(None));
}
