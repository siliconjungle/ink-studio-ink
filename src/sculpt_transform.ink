module Studio.SculptTransform;
import "sculpt_capture.ink" as s;
import "sculpt.ink" as m;
import "geometry_metadata.ink" as meta;
import "geometry_voxels.ink" as v;
import "rig_bake.ink" as rig;
import "geometry_spatial.ink" as spatial;
import "rig.ink" as r;

// Positive uniform scale followed by a rigid transform. Retain the original
// sampler, since rebuilding an oriented tube would choose a new seam.
fn point(t:r.Transform,k:f64,p:r.Point)->r.Point {return r.place(t,r.scale(p,k));}
fn line(t:r.Transform,k:f64,a:m.Segment)->m.Segment {
    return m.Segment{start:point(t,k,a.start),delta:r.scale(r.apply(t.axes,a.delta),k),
        length_squared:a.length_squared*k*k,base:a.base*k,tip:a.tip*k};
}
fn cells(a:m.Voxel,k:f64)->m.Voxel {
    let b=a.body.model;
    let scaled=v.Model{..b,cell:r.scale(b.cell,k),half:r.scale(b.half,k),small:b.small*k,rounding:b.rounding*k};
    return m.Voxel{..a,body:v.Body{..a.body,model:scaled}};
}
fn turned(a:m.Lathe,k:f64)->m.Lathe {
    return m.Lathe{height:a.height*k,base:a.base*k,slope:a.slope*k};
}
fn scalePower(a:m.PowerLathe,k:f64)->m.Form {
    return m.Form.TurnedPower(m.PowerLathe{..a,height:a.height*k,base:a.base*k,slope:a.slope*k});
}
fn scaleRipple(a:m.RippleLathe,k:f64)->m.Form {
    return m.Form.TurnedRipple(m.RippleLathe{..a,height:a.height*k,base:a.base*k});
}
fn scalePowerRipple(a:m.PowerRippleLathe,k:f64)->m.Form {
    return m.Form.TurnedPowerRipple(m.PowerRippleLathe{..a,height:a.height*k,radius:a.radius*k,tip:a.tip*k});
}
fn scaleBoxed(a:m.Box,k:f64)->m.Form {
    return m.Form.Boxed(m.Box{half:r.scale(a.half,k),rounding:a.rounding*k});
}
fn scaleEllipsoid(a:r.Point,k:f64)->m.Form {
    return m.Form.Ellipsoid(r.scale(a,k));
}
fn scaleTube(rows:List<m.Segment>,t:r.Transform,k:f64)->m.Form {
    return m.Form.Tube(rows.map(fn(a)=>line(t,k,a)));
}
fn scaleRing(a:m.Torus,k:f64)->m.Form {
    return m.Form.Ring(m.Torus{major:a.major*k,minor:a.minor*k});
}
fn scaleTurned(a:m.Lathe,k:f64)->m.Form {
    return m.Form.Turned(turned(a,k));
}
fn scaleTurnedFromTip(a:m.Lathe,k:f64)->m.Form {
    return m.Form.TurnedFromTip(turned(a,k));
}
fn scaleVoxels(a:m.Voxel,k:f64)->m.Form {
    return m.Form.Voxels(cells(a,k));
}
fn transformedForm(f:m.Form,t:r.Transform,k:f64)->m.Form {
    return match f {
        m.Form.Boxed(a)=>scaleBoxed(a,k),
        m.Form.Ellipsoid(a)=>scaleEllipsoid(a,k),
        m.Form.Ring(a)=>scaleRing(a,k),
        m.Form.Tube(rows)=>scaleTube(rows,t,k),
        m.Form.Voxels(a)=>scaleVoxels(a,k),
        m.Form.Turned(a)=>scaleTurned(a,k),
        m.Form.TurnedFromTip(a)=>scaleTurnedFromTip(a,k),
        m.Form.TurnedPower(a)=>scalePower(a,k),
        m.Form.TurnedRipple(a)=>scaleRipple(a,k),
        m.Form.TurnedPowerRipple(a)=>scalePowerRipple(a,k),
    };
}
fn compose(src:s.Source,t:r.Transform,k:f64)->s.Source {
    let pose=r.Transform{axes:r.multiply(t.axes,src.pose.axes),offset:point(t,k,src.pose.offset)};
    return s.Source{shape:src.shape,pose:pose,scale:src.scale*k};
}
fn stamp(p:s.Stamp,t:r.Transform,k:f64)->s.Stamp {
    let a=p.part.geometry;
    let size=meta.rescale(meta.Dimensions{radius:a.bound,reach:p.reach,amplitude:p.bump},k,k);
    let shape=geometry(a,t,k,size.radius);
    let src=p.source.fold(fn(x)=>compose(x,t,k),fn(u)=>s.Source{shape:a,pose:t,scale:k});
    return s.Stamp{..p,source:Some(src),part:rig.Part{..p.part,geometry:shape},reach:size.reach,bump:size.amplitude};
}
fn geometry(a:m.Model,t:r.Transform,k:f64,radius:f64)->m.Model {
    let basis=a.frame.fold(fn(x)=>x,fn(u)=>r.identity());
    let pose=r.multiply(basis,r.transpose(t.axes));
    return m.Model{center:point(t,k,a.center),bound:radius,frame:Some(pose),form:transformedForm(a.form,t,k)};
}
// The retained recipe represents exactly the solids built inside the block.
pub fn transformSolids(a:s.Recipe,t:r.Transform,k:f64)->s.Recipe {
    return s.Recipe{..a,solids:a.solids.map(fn(p)=>stamp(p,t,k)),cuts:a.cuts.map(fn(p)=>stamp(p,t,k)),
        ghosts:a.ghosts.map(fn(p)=>stamp(p,t,k))};
}
pub fn bounds(a:s.Recipe)->Option<spatial.Box> {
    let rows=a.solids.concat(a.cuts).concat(a.ghosts);
    if length(rows)==0 {return None;}
    return Some(meta.recipeBounds(rows.map(fn(p)=>meta.Sphere{center:p.part.geometry.center,radius:p.part.geometry.bound,blend:0f64})));
}
