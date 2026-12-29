module Studio.GeometryRoutesCamera;
import "geometry_routes_projected.ink" as model;
import "geometry_routes.ink" as r;
import "portlens_frames.ink" as lens;
import "geometry_math.ink" as m;
import "rig.ink" as v;
import "js_math.ink" as js;

record Options {at:Option<v.Point>,target:Option<v.Point>,distance:f64,offset:f64,elevation:f64,
    lookAhead:f64,lookElevation:Option<f64>,fov:f64,near:f64,far:f64,}
record View {camera:lens.Camera,width:u32,height:u32,near:f64,far:f64,time:f64,}
pub fn defaults()->Options {
    return Options{at:None,target:None,distance:0f64,offset:0f64,elevation:2f64,lookAhead:18f64,
        lookElevation:None,fov:v.pi()/3f64,near:0.2f64,far:512f64};
}
fn origin(path:model.Model,o:Options)->Result<v.Point,String> {
    if o.at!=None {return Ok(o.at.fold(fn(point)=>point,fn(u)=>v.zero()));}
    let row=model.sample(path,o.distance,o.offset,o.elevation)?;
    return Ok(row.point);
}
fn target(path:model.Model,o:Options)->Result<v.Point,String> {
    if o.target!=None {return Ok(o.target.fold(fn(point)=>point,fn(u)=>v.zero()));}
    let elevation=o.lookElevation.fold(fn(h)=>h,fn(u)=>o.elevation);
    let d=js.max(0f64,js.min(path.length,o.distance));
    let ahead=model.sample(path,d+o.lookAhead,o.offset,elevation)?;
    if o.distance>=path.length {
        let behind=model.sample(path,path.length-o.lookAhead,o.offset,elevation)?;
        return Ok(v.add(ahead.point,v.sub(ahead.point,behind.point)));
    }
    return Ok(ahead.point);
}
fn calibration(at:v.Point,to:v.Point,fov:f64,w:u32,h:u32)->Result<lens.Camera,String> {
    if !r.finite(at) || !r.finite(to) {return Err(model.issue("camera needs finite positions"));}
    let heading=v.sub(to,at);
    if !is_finite(m.len(heading)) || !(m.len(v.cross(r.upward(),heading))>1e-7f64) {
        return Err(model.issue("camera needs a nonvertical look direction"));
    }
    let forward=m.unit(heading);
    let right=m.unit(v.cross(r.upward(),forward));
    let focal=f64_from_u32(h)/2f64/js.tan(fov/2f64);
    return Ok(lens.Camera{origin:at,forward:forward,right:right,up:v.cross(forward,right),
        cx:f64_from_u32(w)/2f64,cy:f64_from_u32(h)/2f64,sx:focal,sy:focal,perspective:true});
}
pub fn prepare(path:model.Model,w:u32,h:u32,o:Options,time:f64)->Result<View,String> {
    if w==0 || h==0 || w>2048 || h>2048 || w*h>1048576 || !is_finite(time) {
        return Err(model.issue("invalid frame dimensions or time"));
    }
    if !is_finite(o.near) || !is_finite(o.far) || o.near<1e-5f64 || o.far<=o.near ||
        !is_finite(o.fov) || o.fov<0.03f64 || o.fov>=v.pi()-0.03f64 || !is_finite(o.lookAhead) || o.lookAhead<=0f64 {
        return Err(model.issue("invalid camera field of view, clip or look ahead"));
    }
    let at=origin(path,o)?;
    let to=target(path,o)?;
    let camera=calibration(at,to,o.fov,w,h)?;
    return Ok(View{camera:camera,width:w,height:h,near:o.near,far:o.far,time:time});
}
fn local(c:lens.Camera,point:v.Point)->v.Point {
    let delta=v.sub(point,c.origin);
    return v.point(v.dot(delta,c.right),v.dot(delta,c.up),v.dot(delta,c.forward));
}
fn transform(c:lens.Camera,vertex:model.Vertex)->model.Vertex {
    return model.Vertex{..vertex,point:local(c,vertex.point)};
}
fn project(c:lens.Camera,vertex:model.Vertex)->List<f64> {
    let q=vertex.point;
    return [c.cx+c.sx*q.x/q.z,c.cy-c.sy*q.y/q.z,1f64/q.z,vertex.u/q.z,vertex.v/q.z];
}
fn inside(z:f64,plane:f64,near:Bool)->Bool {
    return if near {z>=plane} else {z<=plane};
}
fn interpolate(a:model.Vertex,b:model.Vertex,limit:f64)->model.Vertex {
    let t=(limit-a.point.z)/(b.point.z-a.point.z);
    let q=m.lerp(a.point,b.point,t);
    return model.Vertex{point:v.point(q.x,q.y,limit),u:v.mix(a.u,b.u,t),v:v.mix(a.v,b.v,t)};
}
// Clip in camera space before dividing by depth. Every generated
// intersection carries the linearly interpolated texture coordinates.
fn clip(vertices:List<model.Vertex>,limit:f64,near:Bool)->List<model.Vertex> {
    if length(vertices)<3 {return [];}
    var prev:model.Vertex=vertices.at_or(length(vertices)-1,model.Vertex{point:v.zero(),u:0f64,v:0f64});
    var out:Buffer<model.Vertex>=Buffer.empty();
    for point in vertices {
        let hit=inside(point.point.z,limit,near);
        if hit!=inside(prev.point.z,limit,near) {out=out.push(interpolate(prev,point,limit));}
        if hit {out=out.push(point);}
        prev=point;
    }
    return out.freeze();
}
fn polygon(view:View,face:List<model.Vertex>)->List<List<f64>> {
    let near=clip(face,view.near,true);
    let far=clip(near,view.far,false);
    return far.map(fn(vertex)=>project(view.camera,vertex));
}
