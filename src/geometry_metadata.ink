module StudioGeometryMetadata;
import "rig.ink" as r;
import "js_math.ink" as math;
import "geometry_spatial.ink" as s;

// Rest measurements can use the tighter primitive extents. Export and
// recipe bounds must retain the full support radius of each live solid.
record Sphere { center:r.Point,radius:f64,blend:f64, }
record Measure { valid:Bool,bounds:s.Box, }
fn sphereBounds(body:Sphere,margin:f64)->s.Box {
    return s.expand(s.box(body.center,body.center),body.radius+margin);
}
pub fn geometryBound(body:Sphere,tight:Option<s.Box>,amplitude:f64)->Measure {
    let blend=math.max(0f64,body.blend);
    let bounds=tight.fold(fn(b)=>s.expand(b,blend+math.max(0f64,amplitude)),
        fn(unit)=>sphereBounds(body,blend));
    return Measure{valid:is_finite(body.radius)&&body.radius<1e8f64,bounds:bounds};
}
fn include(a:s.Box,b:s.Box)->s.Box {
    return s.box(r.point(math.min(a.min.x,b.min.x),math.min(a.min.y,b.min.y),math.min(a.min.z,b.min.z)),
        r.point(math.max(a.max.x,b.max.x),math.max(a.max.y,b.max.y),math.max(a.max.z,b.max.z)));
}
pub fn enclose(boxes:List<s.Box>)->s.Box {
    return foldl(boxes,boxes.at_or(0,s.box(r.zero(),r.zero())),fn(b)=>fn(a)=>include(a,b));
}
fn exported(body:Sphere,padding:f64)->s.Box {
    let margin=body.radius+math.max(0f64,body.blend)+padding;
    return s.expand(s.box(body.center,body.center),margin);
}
pub fn modelBounds(bodies:List<Sphere>,padding:f64)->Measure {
    let valid=foldl(bodies,true,fn(p)=>fn(ok)=>ok&&is_finite(p.radius)&&p.radius<=1e8f64);
    return Measure{valid:valid,bounds:enclose(bodies.map(fn(p)=>exported(p,padding)))};
}
pub fn recipeBounds(bodies:List<Sphere>)->s.Box {
    return enclose(bodies.map(fn(p)=>sphereBounds(p,0f64)));
}
pub fn corners(b:s.Box)->List<r.Point> {
    let lo=b.min;
    let hi=b.max;
    return [lo,r.point(lo.x,lo.y,hi.z),r.point(lo.x,hi.y,lo.z),r.point(lo.x,hi.y,hi.z),
        r.point(hi.x,lo.y,lo.z),r.point(hi.x,lo.y,hi.z),r.point(hi.x,hi.y,lo.z),hi];
}
pub fn worldBounds(points:List<r.Point>)->s.Box {
    return enclose(points.map(fn(p)=>s.box(p,p)));
}

// Preserve the accumulation order of user-defined distance and sample functions.
pub fn offset(center:r.Point,p:r.Point)->r.Point {return r.sub(p,center);}
pub fn local(center:r.Point,frame:r.Matrix,p:r.Point)->r.Point {
    return r.apply(frame,offset(center,p));
}
fn project(axis:r.Point,p:r.Point)->f64 {
    return 0f64+axis.x*p.x+axis.y*p.y+axis.z*p.z;
}
pub fn source(center:r.Point,frame:r.Matrix,p:r.Point)->r.Point {
    let delta=offset(center,p);
    return r.point(project(frame.x,delta),project(frame.y,delta),project(frame.z,delta));
}
pub fn translate(center:r.Point,p:r.Point)->r.Point {return r.add(center,p);}
pub fn samplePoint(center:r.Point,frame:r.Matrix,p:r.Point)->r.Point {
    return r.add(r.add(r.add(center,r.scale(frame.x,p.x)),r.scale(frame.y,p.y)),r.scale(frame.z,p.z));
}
pub fn pull(frame:r.Matrix,n:r.Point)->r.Point {return r.apply(frame,n);}
pub fn rampIndex(size:f64,t:f64)->f64 {return math.max(0f64,math.min(size-1f64,floor(size*t)));}

record Dimensions { radius:f64,reach:f64,amplitude:f64, }
pub fn rescale(d:Dimensions,scale:f64,envelope:f64)->Dimensions {
    return Dimensions{radius:if d.radius<1e8f64 {d.radius*envelope} else {d.radius},
        reach:d.reach*envelope,amplitude:d.amplitude*scale};
}
pub fn scaled(p:r.Point,scale:f64)->r.Point {return r.scale(p,scale);}
pub fn distance(value:f64,scale:f64)->f64 {return scale*value;}
pub fn spacing(value:f64,envelope:f64)->f64 {return value/envelope;}

// Export carries object identities by index. Positive solids precede the
// separate render layers, matching the order used by the sculpt renderer.
record ExportItem { ghost:Bool,overlay:Bool,separate:Bool,analytic:Bool, }
record ExportPlan { valid:Bool,field:List<u32>,parts:List<u32>,layers:List<u32>, }
pub fn partition(items:List<ExportItem>)->ExportPlan {
    var ok:Bool=true;
    var field:Buffer<u32>=Buffer.empty();
    var parts:Buffer<u32>=Buffer.empty();
    var layers:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for item in items {
        if item.ghost && item.overlay {layers=layers.push(i);}
        else {
            if item.separate && item.analytic {parts=parts.push(i);}
            else {
                if !item.ghost {
                    if item.separate {ok=false;}
                    else {field=field.push(i);}
                }
            }
        }
        i=i+1;
    }
    return ExportPlan{valid:ok,field:field.freeze(),parts:parts.freeze(),layers:layers.freeze()};
}
