module Studio.SculptCapture;

import "rig.ink" as r;
import "bake.ink" as projection;
import "geometry_math.ink" as math;
import "geometry_metadata.ink" as meta;
import "geometry_spatial.ink" as space;
import "geometry_voxels.ink" as voxels;
import "geometry_voxel_samples.ink" as scatter;
import "sculpt.ink" as model;
import "geometry_sdf.ink" as sdf;
import "rig_bake.ink" as rig;
import "gaussian.ink" as gaussian;
import "noise.ink" as noise;
import "splat_builder.ink" as builder;

// makeSculpt's retained geometry with the character capture sink. Spacing
// belongs to the part at authoring time, occlusion belongs to the bake.
record Source {shape:model.Model,pose:r.Transform,scale:f64,}
record Stamp {part:rig.Part,source:Option<Source>,bump:f64,frequency:f64,reach:f64,whole:Bool,}
record Brush {options:Options,bump:f64,frequency:f64,reach:f64,whole:Bool,}
record Sculpt {
    res:f64, aoR:f64, aoK:f64, nextGroup:u32,
    history:List<Stamp>,solids:Buffer<Stamp>, cuts:Buffer<Stamp>, ghosts:Buffer<Stamp>,
}
record Options { group:u32, blend:f64, spacing:f64, negative:Bool, ghost:Bool, }
record Group { next:Sculpt, options:Options, }
record Capture { next:Sculpt, scene:builder.Builder, points:List<gaussian.SkinPoint>, }

pub fn makeSculpt()->Sculpt {
    return Sculpt{res:0.09f64,aoR:0.14f64,aoK:1.5f64,nextGroup:1,
        history:[],solids:Buffer.empty(),cuts:Buffer.empty(),ghosts:Buffer.empty()};
}
pub fn defaults()->Options {
    return Options{group:0,blend:0f64,spacing:0f64,negative:false,ghost:false};
}
pub fn grp(s:Sculpt,k:f64)->Group {
    let o=Options{..defaults(),group:s.nextGroup,blend:k};
    return Group{next:Sculpt{..s,nextGroup:s.nextGroup+1},options:o};
}
pub fn add(s:Sculpt,shape:model.Model,binding:Option<rig.Binding>,o:Options)->Sculpt {
    return stamp(s,shape,binding,brush(o));
}
pub fn brush(o:Options)->Brush {
    return Brush{options:o,bump:0f64,frequency:0f64,reach:0f64,whole:false};
}
record Held {next:Sculpt,stamp:Stamp,}
pub fn hold(s:Sculpt,shape:model.Model,binding:Option<rig.Binding>,b:Brush)->Held {
    let o=b.options;
    let id=if o.group==0 {s.nextGroup} else {o.group};
    let counter=if o.group==0 {s.nextGroup+1} else {s.nextGroup};
    let res=if o.spacing==0f64 {s.res} else {o.spacing};
    let geometry=model.Model{..shape,bound:shape.bound+b.bump};
    let part=rig.Part{geometry:geometry,group:id,blend:o.blend,spacing:res,binding:binding};
    let p=Stamp{source:None,part:part,bump:b.bump,frequency:b.frequency,reach:b.reach,whole:b.whole};
    return Held{next:Sculpt{..s,nextGroup:counter},stamp:p};
}
pub fn stamp(s:Sculpt,shape:model.Model,binding:Option<rig.Binding>,b:Brush)->Sculpt {
    let h=hold(s,shape,binding,b);
    let a=h.next;
    if b.options.ghost {return Sculpt{..a,ghosts:a.ghosts.push(h.stamp)};}
    if b.options.negative {return Sculpt{..a,cuts:a.cuts.push(h.stamp)};}
    return Sculpt{..a,solids:a.solids.push(h.stamp)};
}

// S.tube interpolates radii by cumulative distance, not point index.
pub fn taper(points:List<r.Point>,base:f64,tip:f64)->model.Model {
    let path=sdf.path(points);
    var radii:Buffer<f64>=Buffer.empty();
    for seg in path.segments {
        radii=radii.push(r.mix(base,tip,seg.base)).push(r.mix(base,tip,seg.tip));
    }
    return sdf.tube(path,radii.freeze(),r.max(base,tip));
}

pub fn pick(ramp:List<u32>,t:f64)->Option<u32> {
    if length(ramp)==0||is_nan(t) {return None;}
    let i=math.unsigned(meta.rampIndex(f64_from_u32(length(ramp)),t));
    return Some(ramp.at_or(i,0));
}
pub fn ball(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,radii:r.Point,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,sdf.ball(c,ax,radii),m,b);
}
pub fn box(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,half:r.Point,rounding:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,sdf.box(c,ax,half,rounding),m,b);
}
pub fn torus(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,major:f64,minor:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,sdf.torus(c,ax,major,minor),m,b);
}
pub fn rock(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,radii:r.Point,m:Option<rig.Binding>,o:Options)->Sculpt {
    return roughBall(s,c,ax,radii,radii.y,m,o);
}
fn roughBall(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,radii:r.Point,size:f64,m:Option<rig.Binding>,o:Options)->Sculpt {
    return ball(s,c,ax,radii,m,Brush{..brush(o),bump:size*0.42f64,frequency:1.1f64/size});
}
pub fn stone(s:Sculpt,c:r.Point,radius:f64,m:Option<rig.Binding>,o:Options)->Sculpt {
    return roughBall(s,c,None,r.point(1.15f64*radius,0.8f64*radius,radius),radius,m,o);
}
pub fn tube(s:Sculpt,pts:List<r.Point>,base:f64,tip:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,taper(pts,base,tip),m,b);
}
pub fn lathe(s:Sculpt,c:r.Point,ax:Option<r.Matrix>,height:f64,base:f64,tip:f64,maxRadius:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,sdf.lathe(c,ax,height,base,tip,r.max(maxRadius,r.max(base,tip))),m,b);
}

// kl-vox shares support and one jitter sequence among the occupied keys.
// A custom axis overrides yaw, and explicit spacing bypasses the cell cap.
record VoxelOptions {cell:r.Point,origin:r.Point,axes:Option<r.Matrix>,yaw:f64,centered:Bool,hard:Bool,rounding:f64,}
pub fn cells(cell:r.Point)->VoxelOptions {
    return VoxelOptions{cell:cell,origin:r.zero(),axes:None,yaw:0f64,centered:false,hard:false,rounding:0f64};
}
fn placement(o:VoxelOptions,size:voxels.Size,res:f64)->voxels.Placement {
    let up=o.axes.fold(fn(t)=>t.y,fn(u)=>r.point(0f64,1f64,0f64));
    let placed=voxels.place(size,voxels.Options{cell:o.cell,hard:o.hard,rounding:o.rounding,yaw:o.yaw,
        up:up,frame:o.axes!=None,origin:o.origin,res:res});
    return voxels.Placement{..placed,axes:o.axes.fold(fn(t)=>t,fn(u)=>placed.axes),
        center:if o.centered {o.origin} else {placed.center}};
}
pub fn vox(s:Sculpt,grid:voxels.Grid,materials:List<Option<rig.Binding>>,o:VoxelOptions,b:Brush)->Sculpt {
    if grid.error!=0 {return s;}
    let place=placement(o,grid.size,s.res);
    let body=voxels.Body{model:place.model,grid:grid.values};
    let res=if b.options.spacing==0f64 {place.res} else {b.options.spacing};
    let reach=if o.hard||b.reach!=0f64 {b.reach} else {place.reach};
    let detail=Brush{..b,reach:reach,options:Options{..b.options,spacing:res}};
    var seed:u32=12345;
    var out:Sculpt=s;
    let keys=voxels.ids(grid.values);
    if length(keys)==0 {return out;}
    let last=keys.at_or(length(keys)-1,0);
    for key in keys {
        let voxel=model.Voxel{body:body,key:key,seed:seed};
        let shape=model.Model{center:place.center,bound:place.radius,frame:Some(place.axes),form:model.Form.Voxels(voxel)};
        out=stamp(out,shape,materials.at_or(key-1,None),detail);
        if key!=last {seed=scatter.after(body,key,if b.bump>0f64 {res*0.8f64} else {res},seed);}
    }
    return out;
}

record Recipe {res:f64,aoR:f64,aoK:f64,nextGroup:u32,history:List<Stamp>,solids:List<Stamp>,cuts:List<Stamp>,ghosts:List<Stamp>,}
record Prepared {recipe:Recipe,field:projection.Field,}
pub fn retain(s:Sculpt)->Recipe {
    return Recipe{res:s.res,aoR:s.aoR,aoK:s.aoK,nextGroup:s.nextGroup,history:s.history,solids:s.solids.freeze(),
        cuts:s.cuts.freeze(),ghosts:s.ghosts.freeze()};
}
pub fn resume(a:Recipe)->Sculpt {
    return Sculpt{res:a.res,aoR:a.aoR,aoK:a.aoK,nextGroup:a.nextGroup,history:a.history,solids:buffer(a.solids),cuts:buffer(a.cuts),ghosts:buffer(a.ghosts)};
}
fn member(p:Stamp,i:u32)->model.Member {
    return model.Member{model:i,group:p.part.group,blend:p.part.blend,bump:p.bump,frequency:p.frequency};
}
fn ordered(rows:List<Stamp>)->List<Stamp> {
    if length(rows)<2 {return rows;}
    let keys=rows.map_indexed(fn(i)=>fn(row)=>word_widen_u32_to_u64(row.part.group)*4294967296+word_widen_u32_to_u64(i)).sort();
    let fallback=Stamp{source:None,part:rig.Part{geometry:model.no_model(),group:0,blend:0f64,spacing:0f64,binding:None},
        bump:0f64,frequency:0f64,reach:0f64,whole:false};
    return keys.map(fn(key)=>rows.at_or(word_narrow_u64_to_u32(key),fallback));
}
pub fn ready(s:Sculpt,seed:u32)->Prepared {
    let a=retain(s);
    let pos=ordered(a.solids);
    let models=pos.concat(a.cuts).map(fn(row)=>row.part.geometry);
    let spec=model.SceneSpec{positive:pos.map_indexed(fn(i)=>fn(row)=>member(row,i)),
        negative:a.cuts.map_indexed(fn(i)=>fn(row)=>member(row,i+length(pos)))};
    return Prepared{recipe:Recipe{..a,solids:pos},field:projection.prepare_indexed_bake(models,spec,seed,None)};
}
// Snapshot the positive list length before building the operands. As in
// takeSolids, negative and ghost side effects remain in the live recipe.
record Taken {next:Recipe,parts:List<Stamp>,}
pub fn takeSolids(start:u32,a:Recipe)->Taken {
    return Taken{next:Recipe{..a,solids:a.solids.take(start)},parts:a.solids.drop(start)};
}
pub fn solidCount(a:Recipe)->u32 {return length(a.solids)+length(a.cuts);}
pub fn modelBounds(a:Recipe,padding:f64)->Result<space.Box,String> {
    if length(a.solids)==0 && length(a.cuts)==0 {return Err("Model export needs an unbaked sculpt");}
    if length(a.solids)==0 {return Err("Model export needs at least one positive solid");}
    let bodies=a.solids.map(fn(p)=>meta.Sphere{center:p.part.geometry.center,radius:p.part.geometry.bound,blend:p.part.blend});
    let result=meta.modelBounds(bodies,padding);
    if !result.valid {return Err("Model export needs finite solids; put the ground in a separate render pass");}
    return Ok(result.bounds);
}
pub fn psd(a:Prepared,p:Stamp,point:r.Point)->f64 {
    return model.bumped_distance(p.part.geometry,member(p,0),a.field.tables,point);
}
// fieldAll keeps old openings for queries, but the next projection and
// solidCount see only the new batch.
pub fn field(a:Prepared,point:r.Point)->model.SurfaceHit {
    var hit:model.SurfaceHit=projection.surface_hit(a.field,point);
    var id:u32=length(a.recipe.cuts);
    for p in a.recipe.history {
        id=id+1;
        let row=model.Placed{geometry:p.part.geometry,member:member(p,0),id:id};
        hit=model.cut_one(a.field.tables,point,hit,row);
    }
    return hit;
}
record Surface {hit:model.SurfaceHit,binding:Option<rig.Binding>,}
fn lookup(rows:List<Stamp>,id:u32)->Option<rig.Binding> {
    if id==0||id>length(rows) {return None;}
    return rows.drop(id-1).take(1).map(fn(p)=>p.part.binding).at_or(0,None);
}
pub fn surfaceAt(a:Prepared,point:r.Point)->Surface {
    let hit=field(a,point);
    let base=lookup(a.recipe.solids,hit.surface);
    let cut=if hit.cut>length(a.recipe.cuts) {lookup(a.recipe.history,hit.cut-length(a.recipe.cuts))} else {lookup(a.recipe.cuts,hit.cut)};
    return Surface{hit:hit,binding:cut.fold(fn(tag)=>Some(tag),fn(u)=>base)};
}
pub fn distance(a:Prepared,point:r.Point)->f64 {return field(a,point).distance;}
record Ray {y:f64,d:f64,}
fn probe(a:Prepared,x:f64,z:f64,y:f64)->Ray {return Ray{y:y,d:distance(a,r.point(x,y,z))};}
pub fn heightAt(a:Prepared,x:f64,z:f64,origin:f64,depth:f64)->f64 {
    let start=probe(a,x,z,origin);
    if start.d<0.02f64 {return 1e9f64;}
    let end=origin-(if depth==0f64 {6f64} else {depth});
    let hit=repeat_until(320,start,fn(v)=>v.y<=end||v.d<0.02f64,fn(i)=>fn(v)=>probe(a,x,z,sdf.step(v.y,v.d)));
    return if hit.d<0.02f64 {hit.y} else {-1e9f64};
}

// Whole moving parts keep their hidden sides. Use only this part's
// distance during refinement, including the last iteration's normal.
record Step {point:r.Point,d:f64,n:r.Point,done:Bool,}
fn refine(a:Prepared,p:Stamp,x:Step)->Step {
    let q=x.point;
    let e=0.012f64;
    let g=projection.axial_gradient(psd(a,p,r.point(q.x+e,q.y,q.z))-x.d,psd(a,p,r.point(q.x,q.y+e,q.z))-x.d,
        psd(a,p,r.point(q.x,q.y,q.z+e))-x.d,e);
    if math.abs(x.d)<0.004f64 {return Step{..x,n:g.direction,done:true};}
    let point=r.sub(q,r.scale(g.direction,x.d/g.slope));
    return Step{point:point,d:psd(a,p,point),n:g.direction,done:false};
}
fn whole(a:Prepared,p:Stamp,position:r.Point)->Step {
    let initial=Step{point:position,d:psd(a,p,position),n:r.zero(),done:false};
    return repeat_until(6,initial,fn(x)=>x.done,fn(i)=>fn(x)=>refine(a,p,x));
}
pub fn samples(p:Stamp)->List<r.Point> {
    let spacing=p.part.spacing*(if p.bump>0f64 {0.8f64} else {1f64});
    return p.source.fold(fn(src)=>sdf.samples(src.shape,meta.spacing(spacing,src.scale))
        .map(fn(q)=>r.place(src.pose,r.scale(q,src.scale))),fn(u)=>sdf.samples(p.part.geometry,spacing));
}
pub fn sourceLocal(p:Stamp,point:r.Point)->r.Point {
    let q=model.local_point(p.part.geometry,point);
    return p.source.fold(fn(src)=>math.divide(q,src.scale),fn(u)=>q);
}
pub fn surfaces(a:Prepared,p:Stamp,ghost:Bool)->List<projection.Surface> {
    let shape=p.part.geometry;
    let settings=projection.BakeSettings{spacing:p.part.spacing,reach:p.reach,normal_step:0.012f64,
        occlusion_step:a.recipe.aoR,occlusion_strength:if ghost {0f64} else {a.recipe.aoK}};
    let points=samples(p);
    if ghost {
        let job=projection.ProjectionJob{member:member(p,0),settings:settings,candidates:[],ghost:true};
        return points.map(fn(q)=>projection.ghost_surface(a.field,shape,job,q));
    }
    if !p.whole {return projection.project_candidates(a.field,shape,member(p,0),points,settings);}
    return points.map(fn(point)=>whole(a,p,point)).filter(fn(row)=>math.abs(row.d)<=p.part.spacing*0.5f64)
        .map(fn(row)=>projection.Surface{position:row.point,normal:row.n,surface:0,cut:0,occlusion:1f64,spacing:p.part.spacing});
}
fn capturePart(a:Prepared,tags:rig.Bindings,out:rig.Capture,p:Stamp,ghost:Bool,random:u32)->rig.Capture {
    let rows=surfaces(a,p,ghost);
    return foldl(rows,out,fn(sample)=>fn(current)=>rig.captured(sample,tags,ghost||p.whole,p.part).fold(
        fn(binding)=>rig.capture_sample(current,sample,binding,random),fn(u)=>current));
}
fn bind(a:Prepared,random:u32)->List<gaussian.SkinPoint> {
    let tags=rig.Bindings{solid:a.recipe.solids.map(fn(p)=>p.part.binding),cut:a.recipe.cuts.map(fn(p)=>p.part.binding)};
    var out:rig.Capture=rig.Capture{rows:Buffer.empty(),count:0};
    for p in a.recipe.solids.concat(a.recipe.cuts) {out=capturePart(a,tags,out,p,false,random);}
    for p in a.recipe.ghosts {out=capturePart(a,tags,out,p,true,random);}
    return out.rows.freeze();
}
pub fn bake(s:Sculpt,b:builder.Builder)->Capture {
    return bakePrepared(ready(s,b.settings.seed),b);
}
// Keep a reference to a for collision queries after the live buffers clear.
pub fn bakePrepared(a:Prepared,b:builder.Builder)->Capture {
    let points=bind(a,b.settings.random.state);
    let stream=noise.advance(b.settings.random,length(points));
    let settings=builder.Settings{..b.settings,random:stream,born:None,wet:None};
    let next=Sculpt{..makeSculpt(),res:a.recipe.res,aoR:a.recipe.aoR,aoK:a.recipe.aoK,nextGroup:a.recipe.nextGroup,history:a.recipe.history.concat(a.recipe.cuts)};
    return Capture{next:next,scene:builder.Builder{..b,settings:settings},points:points};
}
