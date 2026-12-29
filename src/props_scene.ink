module Studio.PropsScene;
import "props_library.ink" as p;
import "props_ground.ink" as g;
import "sculpt_capture.ink" as scene;
import "props_clutter.ink" as rules;
import "props_starter.ink" as maker;
import "props_geometry.ink" as geo;
import "rig.ink" as r;

// Project all trials in one finder against the same prepared sculpt.
// After adding a batch, call sculpt_capture.ready before the next rule.
pub fn sample(field:scene.Prepared,q:g.Target)->Option<p.Site> {
    let y=scene.heightAt(field,q.x,q.z,q.field.top,q.field.depth);
    return g.ground(q,y,fn(a)=>scene.distance(field,a));
}

// An additive stage holds ordinary scene models and expanded maker solids.
// Models with cuts and smooth groups use sample() above. These independent
// shapes use the same bounding-sphere rejection and field margin as sculpt.
record Stage {solids:List<geo.Solid>,placed:List<maker.Built>,}
pub fn stage(solids:List<geo.Solid>)->Stage {return Stage{solids:solids,placed:[]};}
pub fn put(state:Stage,item:maker.Built)->Stage {
    return Stage{solids:state.solids.concat(geo.solids([item])),placed:state.placed.concat([item])};
}
fn nearer(best:f64,solid:geo.Solid,point:r.Point)->f64 {
    let bound=best+solid.bound;
    let delta=r.sub(point,solid.center);
    if solid.bound<1e8f64 && (bound<=0f64 || r.dot(delta,delta)>bound*bound) {return best;}
    let d=geo.distance(solid,point);
    return if d<best {d} else {best};
}
pub fn distance(state:Stage,point:r.Point)->f64 {
    return r.min(1f64,foldl(state.solids,1e9f64,fn(shape)=>fn(d)=>nearer(d,shape,point)));
}
pub fn project(state:Stage,target:g.Target)->Option<p.Site> {
    return g.project(target,fn(point)=>distance(state,point));
}
fn locate(state:Stage,finder:rules.Finder)->List<p.Site> {
    return rules.find(finder,fn(x)=>1f64,fn(q)=>project(state,q));
}
fn add(state:Stage,frame:p.Frame)->Stage {return put(state,maker.make(frame));}
// Dress this stage with the starter library (including reweighted copies).
// For per-rule chance callbacks or custom makers, pass project and put
// through the locate and make adapters of rules.clutter, as above.
pub fn dress(initial:Stage,lib:p.Library,style:p.Look,items:List<rules.Rule>)->Stage {
    return rules.clutter<Stage>(initial,lib,style,items,fn(s,i,f)=>locate(s,f),fn(s,frame)=>add(s,frame));
}
