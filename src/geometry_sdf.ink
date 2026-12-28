module StudioGeometrySdf;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as space;
import "sculpt.ink" as sculpt;
import "sampling.ink" as sample;

// Solids are the same values used by the native sculpt and bake kernels.
// A callback-defined profile supplies radii only at the requested positions.
pub fn ball(center:r.Point,frame:Option<r.Matrix>,radii:r.Point)->sculpt.Model {
    return sculpt.ellipsoid(center,frame,r.max(radii.x,r.max(radii.y,radii.z)),radii);
}
pub fn box(center:r.Point,frame:Option<r.Matrix>,half:r.Point,rounding:f64)->sculpt.Model {
    return sculpt.boxed(center,frame,m.len(half),half,rounding);
}
pub fn torus(center:r.Point,frame:Option<r.Matrix>,major:f64,minor:f64)->sculpt.Model {
    return sculpt.ring(center,frame,major+minor,major,minor);
}
pub fn lathe(base:r.Point,frame:Option<r.Matrix>,height:f64,bottom:f64,top:f64,radius:f64)->sculpt.Model {
    let up=frame.fold(fn(matrix)=>matrix.y,fn(unit)=>r.point(0f64,1f64,0f64));
    let center=r.add(base,m.divide(r.scale(up,height),2f64));
    let bound=m.len(r.point(radius,height/2f64,0f64));
    return sculpt.turned(center,frame,bound,height,bottom,top-bottom);
}
pub fn sourceSpacing(model:sculpt.Model,spacing:f64)->f64 {
    return model.mapping.fold(fn(t)=>spacing/t.envelope,fn(u)=>spacing);
}
fn mapped(model:sculpt.Model,points:List<r.Point>)->List<r.Point> {
    return model.mapping.fold(fn(t)=>points.map(fn(q)=>r.place(t.forward,q)),fn(u)=>points);
}
pub fn profileTimes(height:f64,spacing:f64)->List<f64> {
    let n=sample.lathe_rows(height,spacing);
    return sample.indexed(n).map(fn(i)=>(f64_from_u32(i)+0.5f64)/f64_from_u32(n));
}
pub fn profile(model:sculpt.Model,height:f64,side:List<f64>,bottom:f64,top:f64,spacing:f64)->List<r.Point> {
    let center=model.mapping.fold(fn(t)=>t.center,fn(u)=>model.center);
    return mapped(model,sample.profile_candidates(center,model.frame,height,side,bottom,top,sourceSpacing(model,spacing)));
}
pub fn profileDistance(p:r.Point,h:f64,radius:f64)->f64 { return sculpt.lathe_distance(h,radius,p); }
pub fn profilePosition(p:r.Point,h:f64)->f64 { return r.sat(p.y/h+0.5f64); }
pub fn local(model:sculpt.Model,p:r.Point)->r.Point {
    return model.mapping.fold(fn(t)=>sculpt.local_point(sculpt.original(model,t),r.place(t.back,p)),
        fn(u)=>sculpt.local_point(model,p));
}
pub fn distance(model:sculpt.Model,p:r.Point)->f64 { return sculpt.solid_distance(model,p); }
pub fn samples(model:sculpt.Model,spacing:f64)->List<r.Point> { return sample.model_candidates(model,spacing); }

fn extent(row:r.Point,half:r.Point,ellipsoid:Bool)->f64 {
    let p=r.point(row.x*half.x,row.y*half.y,row.z*half.z);
    return if ellipsoid { m.len(p) } else { m.abs(p.x)+m.abs(p.y)+m.abs(p.z) };
}
pub fn geometryBounds(model:sculpt.Model,half:r.Point,ellipsoid:Bool)->space.Box {
    let frame=model.frame.fold(fn(matrix)=>r.transpose(matrix),fn(unit)=>r.identity());
    let size=r.point(extent(frame.x,half,ellipsoid),extent(frame.y,half,ellipsoid),extent(frame.z,half,ellipsoid));
    return model.mapping.fold(fn(t)=>space.bounds(t.forward,space.box(r.sub(t.center,size),r.add(t.center,size))),
        fn(u)=>space.box(r.sub(model.center,size),r.add(model.center,size)));
}

record Path { center:r.Point,bound:f64,total:f64,cumulative:List<f64>,segments:List<sculpt.Segment>, }
fn blank()->sculpt.Segment { return sample.empty_segment(); }
pub fn path(points:List<r.Point>)->Path {
    let n=f64_from_u32(length(points));
    let center=foldl(points,r.zero(),fn(p)=>fn(c)=>r.add(c,m.divide(p,n)));
    var bound:f64=0f64;
    var total:f64=0f64;
    var cumulative:Buffer<f64>=Buffer.empty();
    var segments:Buffer<sculpt.Segment>=Buffer.empty();
    var i:u32=0;
    for p in points {
        bound=r.max(bound,m.dist(p,center));
        cumulative=cumulative.push(total);
        let delta=r.sub(points.at_or(i+1,p),p);
        let d=r.dot(delta,delta);
        let start=total;
        total=total+m.len(delta);
        if d>1e-10f64 {
            segments=segments.push(sculpt.Segment{start:p,delta:delta,length_squared:d,base:start,tip:total});
        }
        i=i+1;
    }
    let rows=segments.freeze();
    return Path{center:center,bound:bound,total:total,cumulative:cumulative.freeze(),
        segments:rows.map(fn(s)=>sculpt.Segment{..s,base:s.base/total,tip:s.tip/total})};
}
fn taper(s:sculpt.Segment,index:u32,radii:List<f64>)->sculpt.Segment {
    return sculpt.Segment{..s,base:radii.at_or(index*2,0f64),tip:radii.at_or(index*2+1,0f64)};
}
pub fn tube(path:Path,radii:List<f64>,width:f64)->sculpt.Model {
    return sculpt.tube(path.center,path.bound+width,path.segments.map_indexed(fn(i)=>fn(s)=>taper(s,i,radii)));
}
fn parts(model:sculpt.Model)->List<sculpt.Segment> {
    return match model.form {
        sculpt.Form.Authored(other)=>[],
        sculpt.Form.Voxels(other)=>[],
        sculpt.Form.Tube(rows)=>rows,
        sculpt.Form.Boxed(other)=>[],
        sculpt.Form.Ellipsoid(other)=>[],
        sculpt.Form.Turned(other)=>[],
        sculpt.Form.Ring(other)=>[],
        sculpt.Form.TurnedFromTip(other)=>[],
        sculpt.Form.TurnedPower(other)=>[],
        sculpt.Form.TurnedRipple(other)=>[],
        sculpt.Form.TurnedPowerRipple(other)=>[],
    };
}
pub fn tubeSamples(model:sculpt.Model,first:sample.Endpoint,last:sample.Endpoint,spacing:f64)->List<r.Point> {
    return mapped(model,sample.tube_candidates(parts(model),first,last,sourceSpacing(model,spacing)));
}
pub fn tubeBounds(model:sculpt.Model)->space.Box {
    let boxes=parts(model).map(fn(s)=>segmentBounds(s));
    let bounds=space.enclose(boxes);
    return model.mapping.fold(fn(t)=>space.bounds(t.forward,bounds),fn(u)=>bounds);
}
fn segmentBounds(s:sculpt.Segment)->space.Box {
    let end=r.add(s.start,s.delta);
    return space.include(space.expand(space.box(s.start,s.start),s.base),space.expand(space.box(end,end),s.tip));
}
pub fn along(path:Path,p:r.Point)->f64 {
    var best:f64=1e9f64;
    var at:f64=0f64;
    var i:u32=0;
    for s in path.segments {
        let a=r.sub(p,s.start);
        let t=r.sat(r.dot(a,s.delta)/s.length_squared);
        let d=m.len(m.mad(a,s.delta,-t));
        if d<best {
            best=d;
            at=r.mix(path.cumulative.at_or(i,0f64),path.cumulative.at_or(i+1,0f64),t)/path.total;
        }
        i=i+1;
    }
    return at;
}

// Each distance can be evaluated independently before publication. The
// broad phase and blend state can also be resumed around an authored field.
record Sphere { center:r.Point,radius:f64,blend:f64, }
fn padded(b:Sphere)->space.Box { return space.expand(space.box(b.center,b.center),b.radius+b.blend+1f64); }
pub fn grid(spheres:List<Sphere>)->sculpt.Grid {
    let finite=spheres.filter(fn(b)=>b.radius<=1e8f64);
    let b=if length(finite)==0 { space.box(r.zero(),r.point(1f64,1f64,1f64)) }
        else { space.enclose(finite.map(fn(q)=>padded(q))) };
    return sculpt.grid_geometry(sculpt.Bounds{low:b.min,high:b.max});
}
fn bucket(size:sculpt.Index,x:u32,y:u32,z:u32)->u32 { return (x*size.y+y)*size.z+z; }
pub fn locate(g:sculpt.Grid,p:r.Point)->u32 {
    let cell=sculpt.bucket_point(g,p);
    if cell.x<0f64 || cell.y<0f64 || cell.z<0f64 || cell.x>=f64_from_u32(g.size.x) ||
        cell.y>=f64_from_u32(g.size.y) || cell.z>=f64_from_u32(g.size.z) { return 0; }
    return bucket(g.size,m.unsigned(cell.x),m.unsigned(cell.y),m.unsigned(cell.z))+1;
}
fn slot(size:sculpt.Index,start:sculpt.Index,width:u32,sheet:u32,i:u32)->u32 {
    return bucket(size,start.x+quot_or(i,sheet,0),start.y+quot_or(rem_or(i,sheet,0),width,0),
        start.z+rem_or(i,width,0))+1;
}
pub fn buckets(g:sculpt.Grid,b:Sphere)->List<u32> {
    let bounds=padded(b);
    let a=sculpt.bucket_limit(g,bounds.min);
    let end=sculpt.bucket_limit(g,bounds.max);
    let width=end.z-a.z+1;
    let sheet=width*(end.y-a.y+1);
    let size=sheet*(end.x-a.x+1);
    return sample.indexed(size).map(fn(i)=>slot(g.size,a,width,sheet,i));
}
pub fn begin()->sculpt.Blend { return sculpt.begin_union(1e9f64); }
record Probe { next:sculpt.Blend,sample:Bool,limit:f64, }
pub fn probe(current:sculpt.Blend,b:Sphere,group:u32,bump:f64,p:r.Point)->Probe {
    let entry=sculpt.Member{model:0,group:group,blend:b.blend,bump:bump,frequency:0f64};
    let next=sculpt.push_group(current,entry);
    let limit=r.min(next.best.distance,next.local.distance)+next.width;
    let reach=limit+b.radius;
    let delta=r.sub(p,b.center);
    return Probe{next:next,sample:b.radius>=1e8f64 || (reach>0f64 && r.dot(delta,delta)<=reach*reach),
        limit:limit+bump+1e-9f64};
}
pub fn union(state:sculpt.Blend,id:u32,d:f64)->sculpt.Blend {
    if is_nan(d) { return state; }
    let winner=if d<state.local.distance { id } else { state.local.id };
    let local=sculpt.Owner{id:winner,distance:sculpt.local_join(state.local.distance,d,state.width)};
    return sculpt.Blend{..state,local:local};
}
pub fn finish(state:sculpt.Blend)->sculpt.SurfaceHit {
    let winner=sculpt.nearer(state.best,state.local);
    return sculpt.SurfaceHit{surface:winner.id,cut:0,distance:r.min(1f64,winner.distance)};
}
pub fn cuts(b:Sphere,p:r.Point)->Bool {
    let delta=r.sub(p,b.center);
    let reach=b.radius+0.5f64;
    return r.dot(delta,delta)<=reach*reach;
}
pub fn remove(hit:sculpt.SurfaceHit,id:u32,d:f64)->sculpt.SurfaceHit {
    return if -d>hit.distance { sculpt.SurfaceHit{..hit,distance:-d,cut:id} } else { hit };
}
record Rough { skip:Bool,point:r.Point, }
pub fn rough(p:r.Point,d:f64,size:f64,frequency:f64,phase:f64)->Rough {
    return Rough{skip:d>size+0.25f64,point:r.point(p.x*frequency+phase*3.7f64,p.y*frequency,p.z*frequency)};
}
pub fn bump(d:f64,size:f64,value:f64,skip:Bool)->f64 {
    return d-size*(if skip { 1f64 } else { value*1.5f64-0.75f64 });
}
pub fn step(height:f64,d:f64)->f64 { return height-r.max(d*0.9f64,0.02f64); }
