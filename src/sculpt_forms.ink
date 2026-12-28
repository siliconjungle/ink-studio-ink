module Studio.SculptForms;
import "geometry_profile.ink" as p;
import "geometry_field.ink" as field;
import "geometry_mesh.ink" as geo;
import "geometry_look.ink" as look;
import "rig.ink" as r;
import "geometry_sweep.ink" as swept;

// Stored in source space. The enclosing model owns the affine transform.
// poly and convex share a halfspace field but use distinct sampling frames.
record Outline {shape:p.Shape,revolve:Bool,puff:Bool,}
record Faceted {body:p.Poly,rounding:f64,}
record Clipped {body:p.Hull,rounding:f64,}
record Mesh {points:List<r.Point>,tri:List<u32>,grid:field.Grid,volume:field.Field,paint:Option<look.Palette>,}
enum Form {OutlineOf(Outline),Poly(Faceted),Convex(Clipped),MeshOf(Mesh),Sweep(swept.Path),}

pub fn mesh(points:List<r.Point>,tri:List<u32>,cells:u32,thickness:Option<f64>)->Mesh {
    let count=if cells==0 {56} else {cells};
    let grid=field.grid(points,f64_from_u32(count));
    let volume=field.field(grid,points,tri,thickness!=None,thickness.fold(fn(t)=>t,fn(u)=>0f64));
    return Mesh{paint:None,points:points,tri:tri,grid:grid,volume:volume};
}
fn meshDistance(a:Mesh,q:r.Point)->f64 {
    let v=geo.voxel(q,a.grid.lo,a.grid.n,a.grid.h);
    return geo.sample(v.indices.map(fn(i)=>a.volume.distances.at_or(i,1f64)),v.weight,v.outside);
}
pub fn triangle(a:Mesh,q:r.Point)->u32 {
    let v=geo.voxel(q,a.grid.lo,a.grid.n,a.grid.h);
    return a.volume.near.at_or(v.near,0);
}
pub fn ramp(a:Mesh,q:r.Point,palette:look.Palette)->List<u32> {
    let hit=triangle(a,q);
    let index=if hit==0 {0} else {palette.triHue.at_or(hit-1,0)};
    return palette.ramps.at_or(index,[]);
}
fn meshSamples(a:Mesh,res:f64)->List<r.Point> {
    return look.samples(a.points,a.tri,res,if a.volume.open {a.volume.thick} else {0f64});
}
pub fn distance(form:Form,center:r.Point,frame:Option<r.Matrix>,q:r.Point)->f64 {
    return match form {
        Form.OutlineOf(a)=>p.shapeDistance(a.shape,q,a.revolve,a.puff),
        Form.Poly(a)=>p.convex(a.body.planes,q,center,a.rounding),
        Form.Convex(a)=>clippedDistance(a,q,center,frame),
        Form.Sweep(a)=>swept.distance(a,q),
        Form.MeshOf(a)=>meshDistance(a,q),
    };
}
fn clippedDistance(a:Clipped,q:r.Point,center:r.Point,frame:Option<r.Matrix>)->f64 {
    let point=r.sub(q,center);
    let local=frame.fold(fn(t)=>r.apply(t,point),fn(u)=>point);
    return p.convex(a.body.planes,local,r.zero(),a.rounding);
}
fn place(points:List<r.Point>,center:r.Point,frame:Option<r.Matrix>)->List<r.Point> {
    let axes=frame.fold(fn(t)=>r.transpose(t),fn(u)=>r.identity());
    return points.map(fn(q)=>r.add(center,r.apply(axes,q)));
}
pub fn samples(form:Form,center:r.Point,frame:Option<r.Matrix>,res:f64)->List<r.Point> {
    return match form {
        Form.OutlineOf(a)=>p.shapeSamples(a.shape,res,a.revolve,a.puff),
        Form.Poly(a)=>p.polySamples(a.body,res),
        Form.Convex(a)=>place(p.hullSamples(a.body,res),center,frame),
        Form.Sweep(a)=>swept.samples(a,res),
        Form.MeshOf(a)=>meshSamples(a,res),
    };
}
pub fn meshTone(form:Form,q:r.Point,t:f64)->Option<u32> {
    return match form {
        Form.MeshOf(a)=>a.paint.fold(fn(table)=>tone(ramp(a,q,table),t),fn(u)=>None),
        Form.OutlineOf(a)=>None,
        Form.Convex(a)=>None,
        Form.Poly(a)=>None,
        Form.Sweep(a)=>None,
    };
}
fn tone(colors:List<u32>,t:f64)->Option<u32> {
    if length(colors)==0||is_nan(t) {return None;}
    return Some(colors.at_or(look.shadeIndex(t,length(colors)),0));
}

pub fn faces(form:Form)->List<p.Facet> {
    return match form {
        Form.Poly(a)=>a.body.faces,
        Form.Convex(a)=>[],
        Form.OutlineOf(a)=>[],
        Form.MeshOf(a)=>[],
        Form.Sweep(a)=>[],
    };
}
