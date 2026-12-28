module Studio.SceneMeshQuery;
import "scene_meshes.ink" as s;
import "scene_mesh.ink" as mesh;
import "scene_layers.ink" as layers;
import "geometry_math.ink" as math;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as space;
import "portmesh_core.ink" as core;
import "rig.ink" as r;

// scene-meshes.js intersect. Candidates and hit IDs refer to original
// triangles even when a material owns a noncontiguous run in source order.
record Ray {origin:r.Point,direction:r.Point,maxDistance:f64,}
record Options {restSpace:Bool,pigment:Bool,candidates:Option<List<u32>>,}
pub fn options()->Options {return Options{restSpace:false,pigment:false,candidates:None};}
record Target {object:String,material:String,entity:Option<String>,part:Option<String>,}
record Hit {
    kind:String,index:f64,id:String,mesh:String,triangle:u32,target:Target,distance:f64,point:r.Point,
    normal:r.Point,geometricNormal:Option<r.Point>,shadingNormal:Option<r.Point>,uv:core.UV,
    restPosition:r.Point,alpha:f64,solid:Bool,pigment:Option<u32>,root:Option<s.Root>,
}
record Choice {hit:Option<Hit>,stop:f64,slot:u32,}
record Context {m:s.SceneMesh,ray:Ray,rest:Bool,pigment:Bool,pos:List<f64>,uvs:List<f64>,}
record Face {triangle:u32,slot:u32,rule:s.Settings,ids:List<u32>,}
fn target(m:s.SceneMesh,slot:u32)->Target {
    return Target{object:m.objectId,material:m.materials.at_or(slot,""),part:m.partId,
        entity:if m.partId==None {None} else {Some(m.objectId)}};
}
fn shading(c:Context,f:Face,root:s.Root,n:r.Point)->Option<r.Point> {
    if length(c.m.normals)==0 {return None;}
    let i=c.m.sourceToDraw.at_or(f.triangle,0)*3;
    let live=if c.rest {s.weighted(c.m.normals,root)} else {
        s.weighted(c.m.layer.cornerNormals,s.Root{vertices:[i,i+1,i+2],weights:root.weights})
    };
    let normal=if math.len(live)>0f64 {math.unit(live)} else {n};
    return Some(if r.dot(normal,n)<0f64 {r.scale(normal,-1f64)} else {normal});
}
fn surface(c:Context,f:Face,w:r.Point,n:r.Point,d:f64)->Option<Hit> {
    let i=f.triangle*3;
    let u=r.sat(s.component(c.uvs,c.m.indices,i,0,w));
    let v=r.sat(s.component(c.uvs,c.m.indices,i,1,w));
    let word=s.texel(c.m,f.triangle,u,v);
    let opacity=core.byte(f64_from_u32(wrapping_shr(word,24)));
    let blend=f.rule.alphaMode=="blend";
    if core.invisible(opacity,blend,f.rule.alphaMode=="opaque",f.rule.alphaCutoff) {return None;}
    let root=s.Root{vertices:f.ids,weights:w};
    let shade=shading(c,f,root,n);
    return Some(Hit{kind:"mesh",index: -1f64,id:c.m.objectId,mesh:c.m.id,triangle:f.triangle,target:target(c.m,f.slot),
        distance:d,point:math.mad(c.ray.origin,c.ray.direction,d),normal:n,
        geometricNormal:if shade==None {None} else {Some(n)},shadingNormal:shade,uv:core.UV{x:u,y:v},
        restPosition:s.weighted(c.m.rest,root),alpha:if blend {opacity} else {1f64},solid:!blend||opacity==1f64,
        pigment:if c.pigment {Some(layers.hex(word))} else {None},root:if c.rest {Some(root)} else {None}});
}
fn candidate(c:Context,f:Face,prior:Choice)->Option<Hit> {
    let frame=s.frame(c.pos,f.ids,0);
    let h=r.cross(c.ray.direction,frame.v);
    let det=r.dot(frame.u,h);
    if core.parallel(det,math.len(frame.u),math.len(frame.v),c.rest||f.rule.sidedness=="front") {return None;}
    let delta=r.sub(c.ray.origin,mesh.point(c.pos,f.ids.at_or(0,0)));
    let v=r.dot(delta,h)/det;
    if core.rejectV(v) {return None;}
    let q=r.cross(delta,frame.u);
    let w=r.dot(c.ray.direction,q)/det;
    if core.rejectW(v,w) {return None;}
    let d=r.dot(frame.v,q)/det;
    if core.blocked(d,prior.stop,f64_from_u32(f.slot),f64_from_u32(prior.slot)) {return None;}
    let n=math.unit(r.scale(r.cross(frame.u,frame.v),if det<0f64 {-1f64} else {1f64}));
    return surface(c,f,r.point(1f64-v-w,v,w),n,d);
}
fn visit(c:Context,id:u32,prior:Choice)->Option<Hit> {
    if id>=c.m.triangles {return None;}
    let slot=c.m.slots.at_or(id,0);
    let rule=c.m.layer.settings.at_or(slot,None).fold(fn(v)=>v,fn(u)=>s.defaults());
    let ids=s.corners(s.Chart{indices:c.m.indices,uvs:c.uvs},id*3);
    return candidate(c,Face{slot:slot,triangle:id,rule:rule,ids:ids},prior);
}
fn context(m:s.SceneMesh,ray:Ray,opt:Options)->Context {
    return Context{m:m,ray:ray,rest:opt.restSpace,pigment:opt.pigment,pos:if opt.restSpace {m.rest} else {m.positions},
        uvs:s.coords(m.layouts,s.resolve(m.bindings,"pigment"))};
}
fn inBounds(m:s.SceneMesh,ray:Ray,opt:Options)->Bool {
    let b=if opt.restSpace {s.box(m.rest)} else {s.bounds(m)};
    return space.rayBox(space.box(b.min,b.max),ray.origin,ray.direction,ray.maxDistance).hit;
}
fn nearer(m:s.SceneMesh,h:Hit)->Choice {
    return Choice{stop:h.distance,slot:m.slots.at_or(h.triangle,0),hit:Some(h)};
}
pub fn intersect(m:s.SceneMesh,ray:Ray,opt:Options,accept:fn(Hit)->Bool)->Option<Hit> {
    if !inBounds(m,ray,opt) {return None;}
    let c=context(m,ray,opt);
    var best:Choice=Choice{stop:ray.maxDistance,slot:65,hit:None};
    for id in opt.candidates.fold(fn(ids)=>ids,fn(u)=>profile.indices(m.triangles)) {
        let prior=best;
        best=visit(c,id,prior).fold(fn(h)=>if accept(h) {nearer(m,h)} else {prior},fn(u)=>prior);
    }
    return best.hit;
}

// Keep immutable prepared bounds with the exact posed mesh. No mutable
// query cache can outlive a geometry revision or alias a withPose fork.
record Query {mesh:s.SceneMesh,boxes:List<space.Box>,}
fn faceBox(m:s.SceneMesh,pos:List<f64>,i:u32)->space.Box {
    let ids=s.corners(s.Chart{indices:m.indices,uvs:[]},i*3);
    return space.boxOf(ids.map(fn(id)=>mesh.point(pos,id)));
}
pub fn rayQuery(m:s.SceneMesh)->Query {
    return Query{mesh:m,boxes:profile.indices(m.triangles).map(fn(i)=>space.expand(faceBox(m,m.positions,i),1e-7f64))};
}
fn selection(q:Query,ray:Ray)->Options {
    var ids:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for box in q.boxes {
        if space.rayBox(box,ray.origin,ray.direction,ray.maxDistance).hit {ids=ids.push(i);}
        i=i+1;
    }
    return Options{restSpace:false,pigment:true,candidates:Some(ids.freeze())};
}
pub fn trace(q:Query,ray:Ray,accept:fn(Hit)->Bool)->Option<Hit> {
    return intersect(q.mesh,ray,selection(q,ray),accept);
}

record Stamp {at:r.Point,normal:r.Point,up:r.Point,size:core.UV,depth:f64,minFacing:f64,face:Option<String>,}
record Plane {id:u32,bounds:space.Box,}
record Projector {m:s.SceneMesh,stamp:Stamp,axes:r.Matrix,planes:List<Plane>,}
fn flatten(b:space.Box)->space.Box {
    return space.expand(space.box(r.point(b.min.x,b.min.y,0f64),r.point(b.max.x,b.max.y,0f64)),1e-7f64);
}
pub fn projector(m:s.SceneMesh,stamp:Stamp)->Result<Projector,String> {
    let active=s.scope(m,s.Filter{..s.unrestricted(),face:stamp.face})?;
    let axes=r.Matrix{x:r.cross(stamp.up,stamp.normal),y:stamp.up,z:stamp.normal};
    let local=mesh.flatten(mesh.triples(m.rest).map(fn(p)=>r.apply(axes,r.sub(p,stamp.at))));
    var planes:Buffer<Plane>=Buffer.empty();
    for i in profile.indices(m.triangles) {
        if active.at_or(i,false) {
            let b=faceBox(m,local,i);
            if b.min.z<=stamp.depth && b.max.z>= -stamp.depth &&
                !core.outside(b.min.x,b.max.x,stamp.size.x) && !core.outside(b.min.y,b.max.y,stamp.size.y) {
                planes=planes.push(Plane{id:i,bounds:flatten(b)});
            }
        }
    }
    return Ok(Projector{m:m,stamp:stamp,axes:axes,planes:planes.freeze()});
}
pub fn project(p:Projector,point:r.Point)->Option<Hit> {
    let t=p.stamp;
    let local=r.apply(p.axes,r.sub(point,t.at));
    let query=r.point(local.x,local.y,0f64);
    let ids=p.planes.filter(fn(plane)=>space.contains(plane.bounds,query)).map(fn(plane)=>plane.id);
    let ray=Ray{origin:math.mad(point,t.normal,t.depth),direction:r.scale(t.normal,-1f64),maxDistance:2f64*t.depth};
    return intersect(p.m,ray,Options{restSpace:true,pigment:false,candidates:Some(ids)},
        fn(h)=>core.facing(r.dot(h.normal,t.normal),t.minFacing));
}
pub fn pick(m:s.SceneMesh,ray:Ray,opt:Options)->Option<Hit> {
    return intersect(m,ray,opt,fn(h)=>true);
}
