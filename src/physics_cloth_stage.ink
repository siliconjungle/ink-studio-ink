module StudioPhysicsClothStage;
import "physics_cloth.ink" as cloth;
import "physics_solver.ink" as solver;
import "physics_review.ink" as review;
import "animation_curve_binding.ink" as curve;
import "animation_skin_pose.ink" as live;
import "deform_splats.ink" as stage;
import "splats_growth.ink" as growth;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// ks-xpbd.present and p02-curve-pose-drivers.chart. The same immutable
// rest UVs drive live simulation, explicit drawPose and baked playback.
record Site {u:f64,v:f64,offset:f64,}
record Path {knots:curve.Knots,active:List<Bool>,}
record Source {sites:List<Site>,strand:Option<growth.Growth>,segments:u32,}
record Attachment {source:Source,binding:curve.Binding,}
record Panel {sheet:cloth.Sheet,first:u32,paint:cloth.Binding,attachments:List<Attachment>,}
record Presentation {panel:Panel,surface:curve.Surface,}
pub fn panel(s:cloth.Sheet,first:u32,paint:cloth.Binding)->Panel {
    return Panel{sheet:s,first:first,paint:paint,attachments:[]};
}
fn local(s:cloth.Sheet)->cloth.Sheet {return cloth.Sheet{..s,base:0,edge:0};}
fn pose(x:List<r.Point>)->solver.Motion {return solver.Motion{positions:x,velocities:[],broken:[]};}
fn valid(p:Site)->Bool {
    return p.u>=0f64 && p.u<=1f64 && p.v>=0f64 && p.v<=1f64 && is_finite(p.offset);
}
fn empty()->Site {return Site{u:0f64,v:0f64,offset:0f64};}
fn intact(s:cloth.Sheet,m:solver.Motion,a:Site,b:Site)->Bool {
    return cloth.sample(s,m,a.u,a.v).intact && cloth.sample(s,m,b.u,b.v).intact &&
        cloth.sample(s,m,(a.u+b.u)*0.5f64,(a.v+b.v)*0.5f64).intact;
}
fn stroke(s:cloth.Sheet,m:solver.Motion,sites:List<Site>)->Path {
    let anchors=sites.map(fn(v)=>cloth.sample(s,m,v.u,v.v));
    let points=anchors.map_indexed(fn(i)=>fn(q)=>g.mad(q.p,q.normal,sites.at_or(i,empty()).offset));
    let normals=anchors.map(fn(q)=>q.normal);
    let active=sites.drop(1).map_indexed(fn(i)=>fn(v)=>intact(s,m,sites.at_or(i,empty()),v));
    let up=normals.at_or(0,r.point(0f64,1f64,0f64));
    return Path{knots:curve.Knots{points:points,normals:normals,up:up},active:active};
}
fn tangent(q:cloth.Surface)->r.Point {
    return g.norm(g.mad(q.tangent,q.normal,-r.dot(q.tangent,q.normal)),g.perp(q.normal));
}
fn frame(q:cloth.Surface)->growth.Frame {
    let b=r.cross(q.normal,tangent(q));
    let across=if r.dot(b,q.bitangent)<0f64 {r.scale(b,-1f64)} else {b};
    return growth.Frame{p:q.p,n:q.normal,b:across,u:0f64};
}
// Growth tests the roots only. A stitch may bridge a missing cell.
fn strand(s:cloth.Sheet,m:solver.Motion,src:Source,o:growth.Growth)->Path {
    let from=src.sites.at_or(0,empty());
    let to=src.sites.at_or(1,from);
    let a=cloth.sample(s,m,from.u,from.v);
    let b=cloth.sample(s,m,to.u,to.v);
    let points=growth.grow(frame(a),tangent(a),frame(b),o,src.segments);
    let flags=buffer_fill(src.segments,a.intact && b.intact).freeze();
    return Path{knots:curve.Knots{points:points,normals:[],up:tangent(a)},active:flags};
}
pub fn path(s:cloth.Sheet,m:solver.Motion,src:Source)->Path {
    return src.strand.fold(fn(o)=>strand(s,m,src,o),fn(u)=>stroke(s,m,src.sites));
}
fn attach(p:Panel,src:Source,first:u32,rows:List<curve.Row>)->Result<Panel,String> {
    if !foldl(src.sites,true,fn(v)=>fn(ok)=>ok && valid(v)) {return Err("Invalid cloth UV");}
    let rest=path(local(p.sheet),pose(p.sheet.grid.points),src);
    let binding=curve.bind(first,rest.knots,false,src.strand==None,rows)?;
    let item=Attachment{source:src,binding:binding};
    return Ok(Panel{..p,attachments:p.attachments.concat([item])});
}
pub fn bindStroke(p:Panel,sites:List<Site>,first:u32,rows:List<curve.Row>)->Result<Panel,String> {
    if length(sites)<2 {return Err("A cloth stroke needs two UVs");}
    return attach(p,Source{sites:sites,strand:None,segments:length(sites)-1},first,rows);
}
pub fn bindGrowth(p:Panel,roots:List<Site>,o:growth.Growth,n:u32,first:u32,rows:List<curve.Row>)->Result<Panel,String> {
    if n<2 || n>32 || length(roots)!=choose(o.bridge,2,1) || g.abs(o.offset)>100f64 ||
        g.abs(o.lean)>4f64 || g.abs(o.bend)>4f64 {return Err("Invalid cloth growth");}
    if o.bridge && !(o.lift>=0f64 && o.lift<=100f64) {return Err("Invalid stitch lift");}
    if !o.bridge && !(o.height>=0.0001f64 && o.height<=100f64 && g.abs(o.heading)<=1e6f64) {return Err("Invalid strand");}
    return attach(p,Source{sites:roots,strand:Some(o),segments:n},first,rows);
}
fn write(data:Buffer<f32>,slot:u32,q:cloth.Splat)->Buffer<f32> {
    let i=slot*16;
    let c=q.covariance;
    let v=stage.put(stage.put(data,i,q.position),i+4,c.x);
    let rgb=f32_from_f64(f64_from_u32(q.color));
    return stage.put(v.set(i+7,rgb),i+8,r.point(c.y.y,c.y.z,c.z.z));
}
fn paint(v:curve.Surface,first:u32,items:List<cloth.Splat>)->Result<curve.Surface,String> {
    let count=quot_or(length(v.state.world.data),16,0);
    if first>count || length(items)>count-first || length(v.state.rows)*512<count {return Err("Detached cloth stage");}
    var data:Buffer<f32>=buffer(v.state.world.data);
    var rows:Buffer<u32>=buffer(v.state.rows);
    var i:u32=first;
    for q in items {
        data=write(data,i,q);
        rows=rows.set(wrapping_shr(i,9),1);
        i=i+1;
    }
    let world=stage.World{..v.state.world,data:data.freeze()};
    return Ok(curve.Surface{..v,state:live.Live{..v.state,world:world,rows:rows.freeze()}});
}
fn present(p:Panel,s:cloth.Sheet,m:solver.Motion,v:curve.Surface)->Result<Presentation,String> {
    let painted=paint(v,p.first,cloth.draw(s,m,p.paint))?;
    var surface:curve.Surface=painted;
    var updated:Buffer<Attachment>=Buffer.empty();
    for item in p.attachments {
        let q=path(s,m,item.source);
        let result=curve.pose(surface,item.binding,q.knots,q.active,false);
        surface=result.fold(fn(a)=>a.surface,fn(e)=>surface);
        updated=result.fold(fn(a)=>updated.push(Attachment{..item,binding:a.binding}),fn(e)=>updated);
    }
    if updated.len()!=length(p.attachments) {return Err("Detached cloth attachment");}
    return Ok(Presentation{surface:surface,panel:Panel{..p,attachments:updated.freeze()}});
}
pub fn draw(p:Panel,m:solver.Motion,v:curve.Surface)->Result<Presentation,String> {
    if length(m.positions)<p.sheet.base+length(p.sheet.grid.points) {return Err("Missing cloth positions");}
    return present(p,p.sheet,m,v);
}
pub fn drawPose(p:Panel,x:List<r.Point>,v:curve.Surface)->Result<Presentation,String> {
    if !solver.valid(x,length(p.sheet.grid.points)) {return Err("Invalid cloth pose");}
    return present(p,local(p.sheet),pose(x),v);
}
pub fn playback(p:Panel,c:review.Clip,time:f64,v:curve.Surface)->Result<Presentation,String> {
    if c.header.nu!=p.sheet.spec.nu || c.header.nv!=p.sheet.spec.nv {return Err("Mismatched cloth topology");}
    let x=review.sample(c,time)?;
    return drawPose(p,x,v);
}

// ks-xpbd.update advances the solver before testing art-direction cadence.
// On a shared solver the host advances once and passes the same motion
// to every panel. Even an empty host owns that clock.
record Playback {panel:Panel,surface:curve.Surface,sim:solver.Simulation,presented:Option<f64>,}
pub fn begin(p:Panel,v:curve.Surface,s:solver.Simulation)->Playback {
    return Playback{panel:p,surface:v,sim:s,presented:None};
}
pub fn publish(q:Playback,s:solver.Simulation,time:f64,rate:f64)->Result<Playback,String> {
    let sample=if rate>0f64 {floor(time*rate+1e-8f64)/rate} else {time};
    if rate>0f64 && q.presented==Some(sample) {return Ok(Playback{..q,sim:s});}
    let shown=draw(q.panel,s.motion,q.surface)?;
    return Ok(Playback{panel:shown.panel,surface:shown.surface,sim:s,presented:Some(sample)});
}
pub fn update(q:Playback,seconds:f64,time:f64,rate:f64,drive:fn(solver.Motion,f64)->solver.Drive)->Result<Playback,String> {
    if q.panel.sheet.shared || seconds<=0f64 {return publish(q,q.sim,time,rate);}
    return publish(q,solver.advanceN(q.sim,seconds,time,q.sim.options.substeps,drive,fn(b)=>b.positions),time,rate);
}

// The host supplies its current scene wind on each update. A shared panel
// still presents the host's solved pose and never advances it a second time.
pub fn updateScene(q:Playback,seconds:f64,time:f64,rate:f64,
    simulate:fn(solver.Simulation,f64,f64)->solver.Simulation)->Result<Playback,String> {
    if q.panel.sheet.shared || seconds<=0f64 {return publish(q,q.sim,time,rate);}
    return publish(q,simulate(q.sim,seconds,time),time,rate);
}
