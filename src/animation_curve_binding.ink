module Studio.AnimationCurveBinding;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_curve.ink" as curve;
import "splats_author.ink" as author;
import "splats_strands.ink" as strand;
import "splats_curve.ink" as tags;
import "splats_drivers.ink" as drivers;
import "animation_spine_pose.ink" as packed;
import "animation_skeleton.ink" as sk;
import "animation_skin_pose.ink" as live;
import "deform_splats.ink" as d;

// Retained curveSplats.bind range. Attachments are in segment-local
// coordinates, including subsegments split by pigments and cap edits.
record Influence {bone:u32,second:u32,weight:f64,}
record Knots {points:List<r.Point>,normals:List<r.Point>,up:r.Point,}
record Cut {segment:u32,blend:f64,sign:f64,}
record Row {
    segment:u32,first:f64,last:f64,radius:f64,opacity:f64,aspect:f64,roll:f64,twist:f64,
    start:Option<Cut>,end:Option<Cut>,timed:Bool,pattern:Bool,side:Bool,patternRoll:f64,
}
record Binding {
    first:u32,rest:Knots,closed:Bool,followNormals:Bool,rows:List<Row>,hidden:List<Bool>,
}
record Surface {state:live.Live,clips:List<f32>,stations:List<f32>,normals:List<f32>,rest:List<f32>,timing:List<f32>,pattern:List<f32>,}
record ResultPose {surface:Surface,binding:Binding,}
pub fn joint(i:u32)->Influence {return Influence{bone:i,second:0,weight:0f64};}
pub fn segment(i:u32,radius:f64,opacity:f64)->Row {
    return Row{segment:i,first:0f64,last:1f64,radius:radius,opacity:opacity,aspect:1f64,
        roll:0f64,twist:0f64,start:None,end:None,timed:false,pattern:false,side:false,patternRoll:0f64};
}
fn validCut(cut:Option<Cut>,n:u32)->Bool {return cut.fold(fn(v)=>v.segment<n,fn(unit)=>true);}
fn validRow(a:Row,n:u32)->Bool {
    return a.segment<n && a.first>=0f64 && a.first<a.last && a.last<=1f64 && a.radius>0f64 &&
        a.aspect>0f64 && a.aspect<=1f64 && validCut(a.start,n) && validCut(a.end,n);
}
fn position(p:r.Point)->Bool {
    return m.abs(p.x)<=1e5f64 && m.abs(p.y)<=1e5f64 && m.abs(p.z)<=1e5f64;
}
fn valid(k:Knots,n:u32,closed:Bool)->Bool {
    return n>=2 && n<=60001 && length(k.points)==n && position(k.up) &&
        foldl(k.points,true,fn(p)=>fn(ok)=>ok && position(p)) &&
        foldl(k.normals,true,fn(p)=>fn(ok)=>ok && position(p)) &&
        (length(k.normals)==0 || length(k.normals)==n) &&
        m.len(k.up)>1e-8f64 && (!closed || m.dist(k.points.at_or(0,r.zero()),k.points.at_or(n-1,r.zero()))<=1e-6f64);
}
pub fn bind(first:u32,rest:Knots,closed:Bool,followNormals:Bool,rows:List<Row>)->Result<Binding,String> {
    let n=length(rest.points);
    if length(rows)>60000 || !valid(rest,n,closed) || !foldl(rows,true,fn(a)=>fn(ok)=>ok && validRow(a,n-1)) {return Err("Invalid curve attachments");}
    return Ok(Binding{first:first,rest:rest,closed:closed,followNormals:followNormals,rows:rows,hidden:rows.map(fn(a)=>false)});
}
fn matrix(rig:packed.Rig,i:Influence)->r.Transform {
    let a=sk.transform(rig,i.bone);
    if i.weight==0f64 {return a;}
    let b=sk.transform(rig,i.second);
    let w=i.weight;
    return r.Transform{axes:r.axes(m.lerp(a.axes.x,b.axes.x,w),m.lerp(a.axes.y,b.axes.y,w),m.lerp(a.axes.z,b.axes.z,w)),
        offset:m.lerp(a.offset,b.offset,w)};
}
fn finite(rig:packed.Rig,i:u32)->Bool {
    if i>=length(rig.dirty) {return false;}
    var ok:Bool=true;
    for j in 0..12 {ok=ok && is_finite(f64_from_f32(rig.matrices.at_or(12*i+j,0.0)));}
    return ok;
}
fn influence(i:Influence,rig:packed.Rig)->Bool {
    return finite(rig,i.bone) && i.weight>=0f64 && i.weight<=1f64 && (i.weight==0f64 || finite(rig,i.second));
}
// Blend matrices before transforming normals, including the singular fallback.
pub fn bones(k:Knots,weights:List<Influence>,autoClosed:Bool,rig:packed.Rig)->Result<Knots,String> {
    let n=length(k.points);
    let count=length(rig.dirty);
    if !valid(k,length(k.points),autoClosed) || length(weights)<2 || (length(weights)!=n && !(autoClosed && length(weights)+1==n)) ||
        length(rig.matrices)!=12*count || !foldl(weights,true,fn(i)=>fn(ok)=>ok && influence(i,rig)) {
        return Err("Invalid curve bone influences");
    }
    let transforms=weights.map(fn(i)=>matrix(rig,i));
    let first=transforms.at_or(0,r.Transform{axes:r.identity(),offset:r.zero()});
    let points=k.points.map_indexed(fn(i)=>fn(p)=>r.place(transforms.at_or(i,first),p));
    let normals=k.normals.map_indexed(fn(i)=>fn(p)=>drivers.normal(transforms.at_or(i,first).axes,p));
    return Ok(Knots{points:points,normals:normals,up:m.norm(r.apply(first.axes,k.up),k.up)});
}
record Path {k:Knots,steps:author.Pose,frames:List<curve.Frame>,follow:Bool,}
record Carrier {center:r.Point,axis:r.Point,major:r.Point,normal:r.Point,half:f64,cov:List<f64>,}
fn facing(path:Path,a:Row,s:author.Span)->r.Point {
    let i=a.segment;
    let chart=length(path.k.normals)>0 && path.follow && a.aspect<1f64;
    if chart {
        let normals=path.k.normals;
        let v=m.lerp(normals.at_or(i,r.zero()),normals.at_or(i+1,r.zero()),s.middle);
        return author.major(r.cross(v,s.axis),s.axis,a.twist);
    }
    let f=curve.frame(r.zero(),s.axis,path.k.up,0f64);
    let v=m.lerp(path.frames.at_or(i,f).normal,path.frames.at_or(i+1,f).normal,s.middle);
    return author.major(v,s.axis,if a.aspect<1f64 {a.roll} else {0f64});
}
fn carrier(path:Path,a:Row,s:author.Span)->Carrier {
    let delta=r.sub(s.to,s.from);
    let half=m.len(delta)*0.5f64;
    let axis=m.divide(delta,2f64*half);
    let major=facing(path,a,s);
    let normal=r.cross(axis,major);
    let variance=a.radius*a.radius;
    let ratio=half/a.radius;
    let along=variance*m.clamp(1f64+ratio*ratio/3f64,4f64,64f64);
    let cov=if a.aspect==1f64 {strand.roundTensor(axis,half,variance)}
        else {strand.tensor(axis,r.cross(normal,axis),normal,along,variance,variance*(a.aspect*a.aspect))};
    return Carrier{center:m.mad(s.from,delta,0.5f64),axis:axis,major:major,normal:normal,half:half,cov:cov};
}
record Plane {point:r.Point,normal:r.Point,}
fn plane(path:Path,cut:Cut,center:r.Point)->Plane {
    let i=cut.segment;
    let span=path.steps.lengths.at_or(i,0f64);
    if span<1e-7f64 || cut.sign==0f64 {return Plane{point:r.zero(),normal:r.zero()};}
    let delta=path.steps.ends.at_or(i,r.zero());
    let point=m.mad(path.k.points.at_or(i,r.zero()),delta,cut.blend);
    return Plane{point:r.sub(point,center),normal:r.scale(delta,cut.sign/span)};
}
fn clip(out:Buffer<f32>,q:u32,path:Path,cut:Option<Cut>,center:r.Point)->Buffer<f32> {
    let v=plane(path,cut.fold(fn(c)=>c,fn(unit)=>Cut{segment:0,blend:0f64,sign:0f64}),center);
    return d.put(d.put(out,q,v.point),q+3,v.normal);
}
record Output {
    data:Buffer<f32>,dirty:Buffer<u32>,hidden:Buffer<Bool>,clips:Buffer<f32>,stations:Buffer<f32>,
    normals:Buffer<f32>,rest:Buffer<f32>,timing:Buffer<f32>,pattern:Buffer<f32>,
}
fn triple(c:List<f64>,i:u32)->r.Point {return r.point(c.at_or(i,0f64),c.at_or(i+1,0f64),c.at_or(i+2,0f64));}
fn geometry(out:Buffer<f32>,q:u32,g:Carrier,hidden:Bool,a:Row)->Buffer<f32> {
    let restore=hidden && out.at_or(q+3,0.0)<=0.0;
    let base=if restore {out.set(q+3,f32_from_f64(a.opacity))} else {out};
    let data=d.put(d.put(base,q,g.center),q+4,triple(g.cov,0));
    return d.put(data,q+8,triple(g.cov,3)).set(q+13,f32_from_f64(g.half));
}
fn writePattern(out:Buffer<f32>,i:u32,a:Row,g:Carrier,path:Path)->Buffer<f32> {
    if !a.pattern {return out;}
    let values=d.put(out,i*16+8,g.axis);
    if !a.side {return values;}
    let chart=length(path.k.normals)>0;
    let row=Row{..a,aspect:0.5f64,roll:a.patternRoll,twist:0f64};
    let s=author.Span{from:r.zero(),to:r.zero(),hidden:false,axis:g.axis,middle:(a.first+a.last)*0.5f64};
    let side=facing(Path{..path,follow:chart},row,s);
    return d.put(values,i*16+11,side);
}
fn write(out:Output,i:u32,a:Row,g:Carrier,path:Path,hidden:Bool)->Output {
    let data=geometry(out.data,i*16,g,hidden,a);
    let clips=if a.start!=None || a.end!=None {
        clip(clip(out.clips,i*12,path,a.start,g.center),i*12+6,path,a.end,g.center)
    } else {out.clips};
    let normals=if a.aspect<1f64 && out.normals.len()>0 {d.put(out.normals,i*3,g.normal)} else {out.normals};
    let stations=if out.stations.len()>0 {d.put(out.stations,i*7+4,g.axis)} else {out.stations};
    let rest=if out.rest.len()>0 {d.put(out.rest,i*16+12,g.major)} else {out.rest};
    let timing=if a.timed {d.put(out.timing,i*8+5,g.axis)} else {out.timing};
    return Output{data:data,dirty:out.dirty,hidden:out.hidden,clips:clips,stations:stations,normals:normals,rest:rest,timing:timing,pattern:writePattern(out.pattern,i,a,g,path)};
}
fn step(out:Output,i:u32,path:Path,a:Row,active:Bool,hidden:Bool)->Output {
    let j=a.segment;
    let span=author.placement(path.k.points.at_or(j,r.zero()),path.steps.ends.at_or(j,r.zero()),
        path.steps.lengths.at_or(j,0f64),a.first,a.last,active);
    let dirty=out.dirty.set(wrapping_shr(i,9),1);
    let flags=out.hidden.push(span.hidden);
    let next=Output{..out,dirty:dirty,hidden:flags};
    if span.hidden {return Output{..next,data:next.data.set(i*16+3,0.0)};}
    return write(next,i,a,carrier(path,a,span),path,hidden);
}
fn allowed(data:List<f32>,index:u32)->Bool {
    let q=index*16;
    let marker=f64_from_f32(data.at_or(q+15,0.0));
    let code=strand.section(marker,tags.curveGroup(marker));
    return strand.isRow(code,f64_from_f32(data.at_or(q+11,0.0)),f64_from_f32(data.at_or(q+12,0.0)),f64_from_f32(data.at_or(q+13,0.0)));
}
fn sized(size:u32,n:u32,stride:u32)->Bool {return size==0 || size>=n*stride;}
fn accepts(v:Surface,b:Binding)->Bool {
    let data=v.state.world.data;
    let count=wrapping_shr(length(data),4);
    if b.first>count || length(b.rows)>count-b.first {return false;}
    let n=b.first+length(b.rows);
    let cuts=foldl(b.rows,false,fn(a)=>fn(any)=>any || a.start!=None || a.end!=None);
    let timed=foldl(b.rows,false,fn(a)=>fn(any)=>any || a.timed);
    let patterned=foldl(b.rows,false,fn(a)=>fn(any)=>any || a.pattern);
    if (timed && length(v.timing)<8*n) || (patterned && length(v.pattern)<16*n) {return false;}
    if length(data)<16*n || (cuts && length(v.clips)<12*n) || !sized(length(v.stations),n,7) ||
        !sized(length(v.normals),n,3) || !sized(length(v.rest),n,16) || !sized(length(v.timing),n,8) {return false;}
    return foldl(packed.indices(length(b.rows)),true,fn(i)=>fn(ok)=>ok && allowed(data,b.first+i));
}
fn finish(v:Surface,out:Output,b:Binding,isolated:Bool)->ResultPose {
    let world=d.World{..v.state.world,data:out.data.freeze()};
    let state=live.Live{..v.state,world:world,rows:out.dirty.freeze()};
    let surface=Surface{state:state,clips:out.clips.freeze(),stations:out.stations.freeze(),
        rest:out.rest.freeze(),timing:out.timing.freeze(),pattern:out.pattern.freeze(),normals:out.normals.freeze()};
    let flags=out.hidden.freeze();
    return ResultPose{surface:surface,binding:if isolated {b} else {Binding{..b,hidden:flags}}};
}
pub fn pose(v:Surface,b:Binding,k:Knots,active:List<Bool>,isolated:Bool)->Result<ResultPose,String> {
    if !valid(k,length(b.rest.points),b.closed) || (length(active)>0 && length(active)+1!=length(k.points)) ||
        !accepts(v,b) {return Err("Detached curve, changed topology or invalid sidecar");}
    let path=Path{k:k,steps:author.pose(k.points),frames:curve.frames(k.points,k.up),follow:b.followNormals};
    var out:Output=Output{data:buffer(v.state.world.data),dirty:buffer(v.state.rows),hidden:Buffer.empty(),
        clips:buffer(v.clips),stations:buffer(v.stations),normals:buffer(v.normals),rest:buffer(v.rest),timing:buffer(v.timing),pattern:buffer(v.pattern)};
    var i:u32=0;
    for a in b.rows {
        out=step(out,b.first+i,path,a,active.at_or(a.segment,true),b.hidden.at_or(i,false));
        i=i+1;
    }
    return Ok(finish(v,out,b,isolated));
}
