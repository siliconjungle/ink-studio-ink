module Studio.SculptCapture;

import "rig.ink" as r;
import "bake.ink" as projection;
import "geometry_math.ink" as math;
import "geometry_metadata.ink" as meta;
import "geometry_spatial.ink" as space;
import "geometry_voxels.ink" as voxels;
import "geometry_voxel_samples.ink" as scatter;
import "sampling.ink" as sampling;
import "sculpt.ink" as model;
import "geometry_sdf.ink" as sdf;
import "geometry_profile.ink" as profile;
import "geometry_look.ink" as look;
import "sculpt_forms.ink" as forms;
import "geometry_sweep.ink" as swept;
import "rig_bake.ink" as rig;
import "gaussian.ink" as gaussian;
import "noise.ink" as noise;
import "splat_builder.ink" as builder;

// makeSculpt's retained geometry with the character capture sink. Spacing
// belongs to the part at authoring time, occlusion belongs to the bake.
record Top {min:f64,colors:List<u32>,}
record Stamp {part:rig.Part,top:Option<Top>,bump:f64,frequency:f64,reach:f64,whole:Bool,}
record Brush {options:Options,autoReach:Bool,top:Option<Top>,bump:f64,frequency:f64,reach:f64,whole:Bool,}
record Sculpt {
    res:f64, aoR:f64, aoK:f64, nextGroup:u32,streams:List<u32>,
    history:List<Stamp>,solids:Buffer<Stamp>, cuts:Buffer<Stamp>, ghosts:Buffer<Stamp>,
}
record Options { group:u32, blend:f64, spacing:f64, negative:Bool, ghost:Bool, }
record Group { next:Sculpt, options:Options, }
record Capture { next:Sculpt, scene:builder.Builder, points:List<gaussian.SkinPoint>, }

pub fn makeSculpt()->Sculpt {
    return Sculpt{res:0.09f64,aoR:0.14f64,aoK:1.5f64,nextGroup:1,streams:[],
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
    return Brush{options:o,autoReach:true,top:None,bump:0f64,frequency:0f64,reach:0f64,whole:false};
}
record Held {next:Sculpt,stamp:Stamp,}
pub fn hold(s:Sculpt,shape:model.Model,binding:Option<rig.Binding>,b:Brush)->Held {
    let o=b.options;
    let id=if o.group==0 {s.nextGroup} else {o.group};
    let counter=if o.group==0 {s.nextGroup+1} else {s.nextGroup};
    let res=if o.spacing==0f64 {s.res} else {o.spacing};
    let geometry=model.Model{..shape,bound:shape.bound+b.bump};
    let part=rig.Part{geometry:geometry,group:id,blend:o.blend,spacing:res,binding:binding};
    let p=Stamp{part:part,top:b.top,bump:b.bump,frequency:b.frequency,reach:b.reach,whole:b.whole};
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
    let reach=if o.hard||!b.autoReach||b.reach!=0f64 {b.reach} else {place.reach};
    let detail=Brush{..b,reach:reach,options:Options{..b.options,spacing:res}};
    let batch=length(s.streams);
    var out:Sculpt=Sculpt{..s,streams:s.streams.concat([12345])};
    let keys=voxels.ids(grid.values);
    if length(keys)==0 {return out;}
    let last=keys.at_or(length(keys)-1,0);
    for key in keys {
        let voxel=model.Voxel{body:body,key:key,seed:12345,batch:batch,last:key==last};
        let shape=model.Model{mapping:None,center:place.center,bound:place.radius,frame:Some(place.axes),form:model.Form.Voxels(voxel)};
        out=stamp(out,shape,materials.at_or(key-1,None),detail);
    }
    return out;
}

record Recipe {res:f64,aoR:f64,aoK:f64,nextGroup:u32,streams:List<u32>,history:List<Stamp>,solids:List<Stamp>,cuts:List<Stamp>,ghosts:List<Stamp>,}
record Prepared {recipe:Recipe,field:projection.Field,}
pub fn retain(s:Sculpt)->Recipe {
    return sequence(Recipe{streams:s.streams,res:s.res,aoR:s.aoR,aoK:s.aoK,nextGroup:s.nextGroup,history:s.history,solids:s.solids.freeze(),
        cuts:s.cuts.freeze(),ghosts:s.ghosts.freeze()});
}
pub fn resume(a:Recipe)->Sculpt {
    return Sculpt{streams:a.streams,res:a.res,aoR:a.aoR,aoK:a.aoK,nextGroup:a.nextGroup,history:a.history,solids:buffer(a.solids),cuts:buffer(a.cuts),ghosts:buffer(a.ghosts)};
}
fn member(p:Stamp,i:u32)->model.Member {
    return model.Member{model:i,group:p.part.group,blend:p.part.blend,bump:p.bump,frequency:p.frequency};
}
fn blank()->Stamp {
    return Stamp{top:None,part:rig.Part{geometry:model.no_model(),group:0,blend:0f64,spacing:0f64,binding:None},
        bump:0f64,frequency:0f64,reach:0f64,whole:false};
}
fn ordered(rows:List<Stamp>)->List<Stamp> {
    if length(rows)<2 {return rows;}
    let keys=rows.map_indexed(fn(i)=>fn(row)=>word_widen_u32_to_u64(row.part.group)*4294967296+word_widen_u32_to_u64(i)).sort();
    let fallback=blank();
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
fn owner(rows:List<Stamp>,id:u32)->Option<Stamp> {
    if id==0||id>length(rows) {return None;}
    return Some(rows.at_or(id-1,blank()));
}
fn lookup(rows:List<Stamp>,id:u32)->Option<rig.Binding> {
    if id==0||id>length(rows) {return None;}
    return rows.at_or(id-1,blank()).part.binding;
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
    return sdf.samples(p.part.geometry,spacing);
}
pub fn sourceLocal(p:Stamp,point:r.Point)->r.Point {
    return sdf.local(p.part.geometry,point);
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
        fn(binding)=>rig.capture_sample(current,sample,emitted(a,p,ghost||p.whole,sample,binding),random),fn(u)=>current));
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

// One kl-vox closure owns the jitter stream for all letters, independent
// of other calls, even if their brushes share a blend group. A checkpoint
// stores the next seed, never a list of generated samples.
fn withVoxel(p:Stamp,v:model.Voxel)->Stamp {
    let shape=model.Model{..p.part.geometry,form:model.Form.Voxels(v)};
    return Stamp{..p,part:rig.Part{..p.part,geometry:shape}};
}
fn sourceSpacing(p:Stamp)->f64 {
    let res=p.part.spacing*(if p.bump>0f64 {0.8f64} else {1f64});
    return sdf.sourceSpacing(p.part.geometry,res);
}
record Pass {rows:Buffer<Stamp>,streams:Buffer<u32>,}
fn append(pass:Pass,p:Stamp)->Pass {
    return match model.voxel(p.part.geometry.form) {
        None=>Pass{..pass,rows:pass.rows.push(p)},
        Some(v)=>schedule(pass,p,v),
    };
}
fn schedule(pass:Pass,p:Stamp,v:model.Voxel)->Pass {
    let seed=pass.streams.at_or(v.batch,12345);
    let end=if v.last {seed} else {scatter.after(v.body,v.key,sourceSpacing(p),seed)};
    let updated=withVoxel(p,model.Voxel{..v,seed:seed});
    return Pass{streams:pass.streams.set(v.batch,end),rows:pass.rows.push(updated)};
}
fn scheduleRows(rows:List<Stamp>,streams:List<u32>)->List<Stamp> {
    var pass:Pass=Pass{rows:Buffer.empty(),streams:buffer(streams)};
    for p in rows {pass=append(pass,p);}
    return pass.rows.freeze();
}
// All letters of an invocation share its target list. A transform, edit,
// or restored checkpoint may change each letter's draw count.
pub fn sequence(a:Recipe)->Recipe {
    if length(a.streams)==0 {return a;}
    return Recipe{..a,solids:scheduleRows(a.solids,a.streams),cuts:scheduleRows(a.cuts,a.streams),ghosts:scheduleRows(a.ghosts,a.streams)};
}
record Preview {next:Recipe,points:List<List<r.Point>>,}
record Visit {rows:Buffer<List<r.Point>>,streams:Buffer<u32>,}
fn visitVoxel(pass:Visit,p:Stamp,v:model.Voxel)->Visit {
    let drawn=sampling.voxelPreview(p.part.geometry,v,p.part.spacing,pass.streams.at_or(v.batch,12345));
    return Visit{rows:pass.rows.push(drawn.points),streams:pass.streams.set(v.batch,drawn.seed)};
}
fn visit(pass:Visit,p:Stamp)->Visit {
    return match model.voxel(p.part.geometry.form) {
        None=>Visit{..pass,rows:pass.rows.push(sdf.samples(p.part.geometry,p.part.spacing))},
        Some(v)=>visitVoxel(pass,p,v),
    };
}
pub fn previewRange(a:Recipe,first:u32,count:u32)->Preview {
    let selected=a.solids.concat(a.cuts).concat(a.ghosts).drop(first).take(count);
    var pass:Visit=Visit{rows:Buffer.empty(),streams:buffer(a.streams)};
    for p in selected {pass=visit(pass,p);}
    let rows=pass.rows.freeze();
    let next=sequence(Recipe{..a,streams:pass.streams.freeze()});
    return Preview{next:next,points:rows};
}
pub fn preview(a:Recipe)->Preview {
    return previewRange(a,0,solidCount(a)+length(a.ghosts));
}

// A parsed JS voxel grid is shared by the letters created by one vox call.
// Replace its bytes once per edit while retaining old snapshots and seeds.
// Painting a previously unused key does not invent an additional stamp.
record VoxelBatch {next:Recipe,id:u32,}
// A parsed model can be stamped repeatedly with per-call overrides.
// False and zero are explicit overrides for hardness and rounding.
record VoxelSpec {grid:voxels.Grid,materials:List<Option<rig.Binding>>,cell:r.Point,hard:Bool,rounding:f64,res:f64,}
record Placement {origin:r.Point,axes:Option<r.Matrix>,yaw:f64,centered:Bool,cell:Option<r.Point>,hard:Option<Bool>,rounding:Option<f64>,}
pub fn voxelSpec(grid:voxels.Grid,materials:List<Option<rig.Binding>>)->VoxelSpec {
    return VoxelSpec{grid:grid,materials:materials,cell:r.point(0.1f64,0.1f64,0.1f64),hard:false,rounding:0f64,res:0f64};
}
pub fn voxelAt(origin:r.Point)->Placement {
    return Placement{origin:origin,axes:None,yaw:0f64,centered:false,cell:None,hard:None,rounding:None};
}
pub fn addVoxels(a:Recipe,spec:VoxelSpec,o:Placement,b:Brush)->Result<VoxelBatch,u32> {
    let opts=VoxelOptions{cell:o.cell.fold(fn(c)=>c,fn(u)=>spec.cell),origin:o.origin,axes:o.axes,yaw:o.yaw,centered:o.centered,
        hard:o.hard.fold(fn(on)=>on,fn(u)=>spec.hard),rounding:o.rounding.fold(fn(x)=>x,fn(u)=>spec.rounding)};
    let brush=if b.options.spacing==0f64 {Brush{..b,options:Options{..b.options,spacing:spec.res}}} else {b};
    return stampVoxels(a,spec.grid,spec.materials,opts,brush);
}
pub fn stampVoxels(a:Recipe,grid:voxels.Grid,materials:List<Option<rig.Binding>>,o:VoxelOptions,b:Brush)->Result<VoxelBatch,u32> {
    if grid.error!=0 {return Err(grid.error);}
    let id=length(a.streams);
    let next=retain(vox(resume(a),grid,materials,o,b));
    return Ok(VoxelBatch{next:next,id:id});
}
fn batchBody(rows:List<Stamp>,id:u32)->Option<voxels.Body> {
    var body:Option<voxels.Body>=None;
    for p in rows {
        let v=model.voxel(p.part.geometry.form);
        body=v.fold(fn(x)=>if x.batch==id {Some(x.body)} else {body},fn(u)=>body);
    }
    return body;
}
fn replaceGrid(p:Stamp,id:u32,values:List<u32>)->Stamp {
    return model.voxel(p.part.geometry.form).fold(fn(v)=>if v.batch==id {
        withVoxel(p,model.Voxel{..v,body:voxels.Body{..v.body,grid:values}})
    } else {p},fn(u)=>p);
}
pub fn setVoxel(a:Recipe,id:u32,x:u32,y:u32,z:u32,key:u32)->Result<Recipe,String> {
    let body=batchBody(a.solids.concat(a.cuts).concat(a.ghosts),id);
    return body.fold(fn(b)=>edit(a,id,b,x,y,z,key),fn(u)=>Err("Unknown voxel batch"));
}
fn edit(a:Recipe,id:u32,b:voxels.Body,x:u32,y:u32,z:u32,key:u32)->Result<Recipe,String> {
    let size=b.model.size;
    if x>=size.nx||y>=size.ny||z>=size.nz {return Err("Voxel outside grid");}
    let index=voxels.index(size,x,y,z);
    let values=buffer(b.grid).set(index,key&255).freeze();
    return Ok(sequence(Recipe{..a,solids:a.solids.map(fn(p)=>replaceGrid(p,id,values)),
        cuts:a.cuts.map(fn(p)=>replaceGrid(p,id,values)),ghosts:a.ghosts.map(fn(p)=>replaceGrid(p,id,values))}));
}

// k3-shapes and kv-form use the same group, signed cut, and preview
// lifecycle as the simple brushes. The analytic form remains available
// to hold(), transformStamp() and distance queries before any sampling.
pub fn solid(center:r.Point,radius:f64,axes:Option<r.Matrix>,form:forms.Form)->model.Model {
    return model.Model{center:center,bound:radius,frame:axes,mapping:None,form:model.Form.Authored(form)};
}
fn reach(b:Brush,value:f64)->Brush {
    return if b.autoReach&&b.reach==0f64 {Brush{..b,reach:value}} else {b};
}
pub fn sweep(s:Sculpt,path:swept.Path,m:Option<rig.Binding>,b:Brush)->Sculpt {
    return stamp(s,solid(path.center,path.radius,None,forms.Form.Sweep(path)),m,reach(b,0.02f64));
}
pub fn poly(s:Sculpt,c:r.Point,planes:List<profile.Plane>,rd:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let body=profile.poly(c,planes);
    let form=forms.Form.Poly(forms.Faceted{body:body,rounding:rd});
    return stamp(s,solid(c,body.radius,None,form),m,reach(b,rd));
}
pub fn regular(a:Recipe,kind:String,c:r.Point,radius:f64,axes:r.Matrix,rd:f64,m:Option<rig.Binding>,b:Brush)->Result<Recipe,String> {
    let planes=profile.regular(kind,radius,axes);
    if length(planes)==0 {return Err(string_concat("no regular solid called ",kind));}
    return Ok(retain(poly(resume(a),c,planes,rd,m,b)));
}
pub fn convex(s:Sculpt,c:r.Point,planes:List<profile.Plane>,axes:Option<r.Matrix>,rd:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let hull=profile.hull(planes);
    let form=forms.Form.Convex(forms.Clipped{body:hull,rounding:rd});
    return stamp(s,solid(c,hull.radius,axes,form),m,b);
}
fn outline(s:Sculpt,shape:profile.Shape,turned:Bool,soft:Bool,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let bound=profile.bound(shape,turned);
    let form=forms.Form.OutlineOf(forms.Outline{shape:shape,revolve:turned,puff:soft});
    return stamp(s,solid(bound.center,bound.radius,None,form),m,b);
}
pub fn revolve(s:Sculpt,loops:List<List<profile.UV>>,c:r.Point,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let shape=profile.shape(loops,c,r.identity(),0f64,0f64,false,0f64,1f64);
    return outline(s,shape,true,false,m,b);
}
pub fn extrude(s:Sculpt,loops:List<List<profile.UV>>,c:r.Point,depth:f64,axes:r.Matrix,rd:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let shape=profile.shape(loops,c,axes,depth,rd,false,0f64,1f64);
    return outline(s,shape,false,false,m,reach(b,rd));
}
pub fn puff(s:Sculpt,loops:List<List<profile.UV>>,c:r.Point,height:f64,axes:r.Matrix,width:f64,back:f64,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let res=if b.options.spacing==0f64 {s.res} else {b.options.spacing};
    let shape=profile.shape(loops,c,axes,height,0f64,true,width,back);
    return outline(s,shape,false,true,m,Brush{..b,reach:profile.reach(height,res)});
}
pub fn mesh(s:Sculpt,a:forms.Mesh,m:Option<rig.Binding>,b:Brush)->Sculpt {
    let bound=look.bound(a.points,a.volume.thick);
    return stamp(s,solid(bound.center,bound.radius,None,forms.Form.MeshOf(a)),m,b);
}

// The capture callback reads mat.r, while surface lighting reads tex at
// the winning triangle. Do not turn every character point into a sample
// of the mesh texture. A tag still supplies its joint weights and bias.
fn palette(tag:rig.Binding,colors:List<u32>)->rig.Binding {
    let slots=vec4(colors.at_or(0,0),colors.at_or(1,0),colors.at_or(2,0),colors.at_or(3,0));
    return rig.Binding{..tag,palette:slots,tones:if length(colors)>4 {4} else {length(colors)}};
}
pub fn meshLook(s:Sculpt,a:forms.Mesh,table:look.Palette,tag:rig.Binding,b:Brush)->Sculpt {
    return mesh(s,forms.Mesh{..a,paint:Some(table)},Some(palette(tag,table.ramps.at_or(0,[]))),b);
}
fn shadeMesh(p:Stamp,q:r.Point,t:f64)->Option<u32> {
    let geometry=p.part.geometry;
    let point=geometry.mapping.fold(fn(space0)=>r.place(space0.back,q),fn(u)=>q);
    return model.authored(geometry.form).fold(fn(form)=>forms.meshTone(form,point,t),fn(u)=>None);
}
pub fn meshToneAt(a:Prepared,q:r.Point,t:f64)->Option<u32> {
    let hit=field(a,q);
    let cuts=a.recipe.cuts.concat(a.recipe.history);
    let part=if lookup(cuts,hit.cut)!=None {owner(cuts,hit.cut)} else {owner(a.recipe.solids,hit.surface)};
    return part.fold(fn(p)=>shadeMesh(p,q,t),fn(u)=>None);
}
fn topRamp(tag:rig.Binding,surface:projection.Surface,tables:noise.Noise,top:Top)->rig.Binding {
    let p=r.scale(surface.position,5f64);
    let boundary=top.min+0.35f64*(noise.noise3(tables,p.x,p.y,p.z)-0.5f64);
    return if surface.normal.y>boundary {palette(tag,top.colors)} else {tag};
}
fn emitted(a:Prepared,p:Stamp,own:Bool,sample:projection.Surface,tag:rig.Binding)->rig.Binding {
    let row=if own {p} else {winning(a.recipe,sample,p)};
    return row.top.fold(fn(top)=>topRamp(tag,sample,a.field.tables,top),fn(u)=>tag);
}
fn winning(a:Recipe,sample:projection.Surface,fallback:Stamp)->Stamp {
    if sample.cut!=0 {
        let cut=a.cuts.at_or(sample.cut-1,fallback);
        if cut.part.binding!=None {return cut;}
    }
    return a.solids.at_or(sample.surface-1,fallback);
}

pub fn faces(p:Stamp)->List<profile.Facet> {
    return model.authored(p.part.geometry.form).fold(fn(form)=>forms.faces(form),fn(u)=>[]);
}
pub fn checkedLathe(a:Recipe,c:r.Point,ax:Option<r.Matrix>,height:f64,base:f64,tip:f64,maxRadius:f64,m:Option<rig.Binding>,b:Brush)->Result<Recipe,String> {
    if !is_finite(maxRadius)||maxRadius<0f64 {return Err("Lathe radius bound must be finite and nonnegative");}
    return Ok(retain(lathe(resume(a),c,ax,height,base,tip,maxRadius,m,b)));
}

// Analytic export is distinct from tight rest measurements. For example
// a torus can stay analytic through uniform scaling but has no tight box.
record Analytic {kind:String,center:r.Point,frame:Option<r.Matrix>,radii:r.Point,major:f64,minor:f64,}
fn analyticFrame(a:model.Model,t:model.Mapping)->r.Matrix {
    let base=a.frame.fold(fn(x)=>x,fn(u)=>r.identity());
    let rotation=r.multiply(t.forward.axes,r.diagonal(1f64/t.scale,1f64/t.scale,1f64/t.scale));
    return r.multiply(base,r.transpose(rotation));
}
fn descriptor(a:model.Model,kind:String,radii:r.Point,major:f64,minor:f64)->Option<Analytic> {
    if a.mapping.fold(fn(t)=>t.affine,fn(u)=>false) {return None;}
    let scale=a.mapping.fold(fn(t)=>t.scale,fn(u)=>1f64);
    let frame:Option<r.Matrix>=a.mapping.fold(fn(t)=>Some(analyticFrame(a,t)),fn(u)=>a.frame);
    return Some(Analytic{kind:kind,center:a.center,frame:frame,radii:r.scale(radii,scale),major:major*scale,minor:minor*scale});
}
pub fn analytic(p:Stamp)->Option<Analytic> {
    let a=p.part.geometry;
    return match a.form {
        model.Form.Ellipsoid(v)=>descriptor(a,"ellipsoid",v,0f64,0f64),
        model.Form.Ring(t)=>descriptor(a,"torus",r.zero(),t.major,t.minor),
        model.Form.Boxed(x)=>None,
        model.Form.Tube(x)=>None,
        model.Form.Turned(x)=>None,
        model.Form.TurnedFromTip(x)=>None,
        model.Form.TurnedPower(x)=>None,
        model.Form.TurnedRipple(x)=>None,
        model.Form.TurnedPowerRipple(x)=>None,
        model.Form.Authored(x)=>None,
        model.Form.Voxels(x)=>None,
    };
}
fn latheBox(a:model.Model,height:f64,bump:f64)->space.Box {
    let bound=a.mapping.fold(fn(t)=>a.bound/t.envelope-t.frozen.fold(fn(n)=>n.amplitude*n.scale/t.scale,fn(u)=>bump/t.envelope),fn(u)=>a.bound-bump);
    let h=height*0.5f64;
    let radius=sqrt(r.max(0f64,bound*bound-h*h));
    return sdf.geometryBounds(a,r.point(radius,h,radius),false);
}
pub fn measurement(p:Stamp)->Option<space.Box> {
    let a=p.part.geometry;
    return match a.form {
        model.Form.Ellipsoid(v)=>Some(sdf.geometryBounds(a,v,true)),
        model.Form.Boxed(box)=>Some(sdf.geometryBounds(a,box.half,false)),
        model.Form.Tube(x)=>Some(sdf.tubeBounds(a)),
        model.Form.Turned(t)=>Some(latheBox(a,t.height,p.bump)),
        model.Form.Ring(x)=>None,
        model.Form.TurnedFromTip(x)=>None,
        model.Form.TurnedPower(x)=>None,
        model.Form.TurnedRipple(x)=>None,
        model.Form.TurnedPowerRipple(x)=>None,
        model.Form.Authored(x)=>None,
        model.Form.Voxels(x)=>None,
    };
}
pub fn geometryBound(p:Stamp)->meta.Measure {
    let a=p.part.geometry;
    return meta.geometryBound(meta.Sphere{center:a.center,radius:a.bound,blend:p.part.blend},measurement(p),p.bump);
}
