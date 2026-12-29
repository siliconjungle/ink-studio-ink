module Studio.GeometryRoutesStrips;
import "geometry_routes.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_planes.ink" as plane;
import "portcurve_strips.ink" as strips;
import "js_math.ink" as js;
import "rig.ink" as v;

// The public XZ plane uses UV values. Only the numeric strip kernels
// need coordinate arrays, and generated vertices are checked on return.
fn coords(q:p.UV)->List<f64> {return [q.x,q.y];}
fn uv(q:List<f64>)->p.UV {return p.uv(strips.x(q),strips.z(q));}
fn finite(q:p.UV)->Bool {return is_finite(q.x)&&is_finite(q.y);}
fn valid(points:List<p.UV>)->Bool {return foldl(points,true,fn(q)=>fn(ok)=>ok && finite(q));}
fn positive(x:f64)->Bool {return is_finite(x) && x>0f64;}
fn distance(a:p.UV,b:p.UV)->f64 {return js.hypot(a.x-b.x,a.y-b.y);}
pub fn stripFootprint(start:p.UV,end:p.UV,halfWidth:f64,extension:f64)->Result<List<p.UV>,String> {
    if !finite(start) || !finite(end) || !positive(halfWidth) || !is_finite(extension) || extension<0f64 {
        return Err("Strip footprints need finite endpoints, positive width and nonnegative extension");
    }
    let length0=distance(start,end);
    if !is_finite(length0+extension) {return Err("Strip distances must be finite");}
    let points=strips.footprint(coords(start),coords(end),halfWidth,extension,length0).map(fn(q)=>uv(q));
    if !valid(points) {return Err("Strip points must be finite");}
    return Ok(points);
}

record Join {center:p.UV,normal:p.UV,exterior:List<p.UV>,}
fn defaultArc()->f64 {return 0.39269908169872414f64;}
pub fn stripJoin(before:p.UV,at:p.UV,after:p.UV,halfWidth:f64,maxArcAngle:f64)->Result<Option<Join>,String> {
    if !valid([before,at,after]) || !positive(halfWidth) || !is_finite(maxArcAngle) ||
        maxArcAngle<0.04908738521234052f64 || maxArcAngle>3.141592653589793f64 {
        return Err("A strip join needs three finite planar points, positive width and a bounded arc angle");
    }
    let a=distance(at,before);
    let b=distance(after,at);
    if !is_finite(a+b) {return Err("Strip join distances must be finite");}
    let join=strips.join(coords(before),coords(at),coords(after),halfWidth,maxArcAngle,a,b);
    if !join.valid {return Ok(None);}
    let outside=join.exterior.map(fn(q)=>uv(q));
    if !valid(outside) {return Err("Strip join points must be finite");}
    return Ok(Some(Join{center:at,normal:uv(join.normal),exterior:outside}));
}
fn vertex(poly:List<p.UV>,q:strips.Vertex)->p.UV {
    return if q.index<length(poly) {p.get(poly,q.index)} else {uv(q.point)};
}
pub fn clip(join:Join,poly:List<p.UV>,side:String)->Result<List<p.UV>,String> {
    if (side!="incoming" && side!="outgoing") || length(poly)<3 || length(poly)>256 || !valid(poly) {
        return Err("Strip clipping needs a finite polygon and an incoming or outgoing side");
    }
    let cut=strips.clip(poly.map(fn(q)=>coords(q)),coords(join.center),coords(join.normal),side=="incoming");
    return Ok(if cut.same {poly} else {cut.vertices.map(fn(q)=>vertex(poly,q))});
}

record Approach {point:v.Point,direction:v.Point,}
fn heading(tangent:v.Point)->Result<v.Point,String> {
    let run=js.hypot(tangent.x,tangent.z);
    if !r.finite(tangent) || !is_finite(run) || run<1e-8f64 {
        return Err("Landing directions need a finite horizontal component");
    }
    return Ok(v.point(tangent.x/run,0f64,tangent.z/run));
}
fn appendPlane(prior:Result<List<plane.Plane>,String>,a:Approach)->Result<List<plane.Plane>,String> {
    let cuts=prior?;
    if !r.finite(a.point) {return Err("Landing approaches need finite points");}
    let normal=heading(a.direction)?;
    return Ok(cuts.concat([plane.Plane{id:length(cuts),normal:normal,offset:m.dot(normal,a.point)}]));
}
fn planes(approaches:List<Approach>)->Result<List<plane.Plane>,String> {
    let blank:Result<List<plane.Plane>,String>=Ok([]);
    return foldl(approaches,blank,fn(a)=>fn(rows)=>appendPlane(rows,a));
}
fn pad(center:v.Point,along:v.Point,width:f64,depth:f64)->plane.Shell {
    let side=v.point(-along.z,0f64,along.x);
    let corners=[p.uv(-1f64,-1f64),p.uv(1f64,-1f64),p.uv(1f64,1f64),p.uv(-1f64,1f64)];
    let points=corners.map_indexed(fn(i)=>fn(q)=>plane.Vertex{id:i,
        p:m.mad(m.mad(center,along,q.x*depth/2f64),side,q.y*width/2f64)});
    let face=plane.Face{id:0,points:points,unchanged:true,cap:false};
    return plane.Shell{faces:[face],next:4};
}
pub fn landingFootprint(center:v.Point,tangent:v.Point,width:f64,depth:f64,approaches:List<Approach>)->Result<List<p.UV>,String> {
    if !r.finite(center) || !positive(width) || !positive(depth) || length(approaches)>16 {
        return Err("Landing footprints need a finite center, positive dimensions and bounded approaches");
    }
    let along=heading(tangent)?;
    let cuts=planes(approaches)?;
    let faces=plane.clip(pad(center,along,width,depth),cuts,false);
    let none=plane.Face{id:0,points:[],unchanged:false,cap:false};
    return Ok(faces.at_or(0,none).points.map(fn(q)=>plan.vec(q.p)));
}
