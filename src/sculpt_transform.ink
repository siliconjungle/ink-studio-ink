module Studio.SculptTransform;
import "sculpt_capture.ink" as s;
import "sculpt.ink" as m;
import "geometry_metadata.ink" as meta;
import "geometry_math.ink" as math;
import "rig_bake.ink" as rig;
import "geometry_spatial.ink" as spatial;
import "rig.ink" as r;

// The field advances at a conservative distance scale. The sampler and
// bounds use the larger envelope, including for shears and reflections.
record Space {forward:r.Transform,back:r.Transform,scale:f64,envelope:f64,affine:Bool,}
fn inverse(t:r.Transform)->r.Transform {
    let axes=math.inv(t.axes);
    return r.Transform{axes:axes,offset:r.scale(r.apply(axes,t.offset),-1f64)};
}
pub fn affine(t:r.Transform)->Result<Space,String> {
    let d=math.det(t.axes);
    if !is_finite(d)||d==0f64 {return Err("Distance scaling needs an invertible matrix");}
    let back=inverse(t);
    let scale=spatial.distanceScale(t.axes);
    let envelope=1f64/spatial.distanceScale(back.axes);
    if !is_finite(scale)||!is_finite(envelope)||scale<1e-4f64||envelope>1024f64 {
        return Err("A sculpt affine needs usable distance and sampling scales");
    }
    if !is_finite(t.offset.x)||!is_finite(t.offset.y)||!is_finite(t.offset.z) {return Err("Invalid affine translation");}
    return Ok(Space{forward:t,back:back,scale:scale,envelope:envelope,affine:true});
}
fn uniform(t:r.Transform,k:f64)->Space {
    let axes=r.multiply(t.axes,r.diagonal(k,k,k));
    let forward=r.Transform{..t,axes:axes};
    return Space{forward:forward,back:inverse(forward),scale:k,envelope:k,affine:false};
}
fn carry(n:m.FrozenNoise,t:Space)->m.FrozenNoise {
    return m.FrozenNoise{..n,back:spatial.combine(n.back,t.back),scale:n.scale*t.scale};
}
fn compose(src:m.Mapping,t:Space)->m.Mapping {
    return m.Mapping{center:src.center,forward:spatial.combine(t.forward,src.forward),back:spatial.combine(src.back,t.back),
        scale:src.scale*t.scale,envelope:src.envelope*t.envelope,affine:src.affine||t.affine,
        frozen:src.frozen.fold(fn(n)=>Some(carry(n,t)),fn(u)=>None)};
}
fn mapping(p:s.Stamp,t:Space)->m.Mapping {
    let a=p.part.geometry;
    let initial=m.Mapping{center:a.center,forward:t.forward,back:t.back,scale:t.scale,envelope:t.envelope,affine:t.affine,frozen:None};
    let combined=a.mapping.fold(fn(src)=>compose(src,t),fn(u)=>initial);
    if !t.affine||p.bump==0f64 {return combined;}
    let n=m.FrozenNoise{back:t.back,scale:t.scale,amplitude:p.bump,frequency:p.frequency};
    return m.Mapping{..combined,frozen:Some(n)};
}
pub fn transformStamp(p:s.Stamp,t:Space)->s.Stamp {
    let a=p.part.geometry;
    let size=meta.rescale(meta.Dimensions{radius:a.bound,reach:p.reach,amplitude:p.bump},t.scale,t.envelope);
    let shape=m.Model{..a,center:r.place(t.forward,a.center),bound:size.radius,mapping:Some(mapping(p,t))};
    return s.Stamp{..p,part:rig.Part{..p.part,geometry:shape},reach:size.reach,bump:if t.affine {0f64} else {size.amplitude}};
}
// Save offsets before the build block. Prior solids and previously baked
// openings remain in world space, while all three newly emitted lists move.
record Start {positive:u32,negative:u32,ghost:u32,}
pub fn start(a:s.Recipe)->Start {
    return Start{positive:length(a.solids),negative:length(a.cuts),ghost:length(a.ghosts)};
}
fn move(rows:List<s.Stamp>,first:u32,t:Space)->List<s.Stamp> {
    return rows.take(first).concat(rows.drop(first).map(fn(p)=>transformStamp(p,t)));
}
pub fn apply(a:s.Recipe,from:Start,t:Space)->s.Recipe {
    return s.sequence(s.Recipe{..a,solids:move(a.solids,from.positive,t),cuts:move(a.cuts,from.negative,t),ghosts:move(a.ghosts,from.ghost,t)});
}
pub fn transformSolids(a:s.Recipe,t:r.Transform,k:f64)->s.Recipe {
    return apply(a,Start{positive:0,negative:0,ghost:0},uniform(t,k));
}
pub fn bounds(a:s.Recipe)->Option<spatial.Box> {
    return boundsSince(a,Start{positive:0,negative:0,ghost:0});
}
pub fn boundsSince(a:s.Recipe,from:Start)->Option<spatial.Box> {
    let rows=a.solids.drop(from.positive).concat(a.cuts.drop(from.negative)).concat(a.ghosts.drop(from.ghost));
    if length(rows)==0 {return None;}
    return Some(meta.recipeBounds(rows.map(fn(p)=>meta.Sphere{center:p.part.geometry.center,radius:p.part.geometry.bound,blend:0f64})));
}
