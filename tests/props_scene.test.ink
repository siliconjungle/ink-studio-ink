module Studio.PropsSceneTest;
import "../src/props_library.ink" as p;
import "../src/props_ground.ink" as g;
import "../src/props_layout.ink" as l;
import "../src/props_geometry.ink" as geo;
import "../src/props_scene.ink" as scene;
import "../src/props_starter.ink" as s;
import "../src/sculpt_capture.ink" as sculpt;
import "../src/sculpt.ink" as model;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

// Original cli/selftest.js 2925-2952. The slab and wall are separate
// retained solids. Cast down from below the top face of the wall.
fn slab()->sculpt.Prepared {
    let b=sculpt.brush(sculpt.Options{..sculpt.defaults(),spacing:0.05f64});
    let base=sculpt.box(sculpt.makeSculpt(),r.point(0f64,-0.2f64,0f64),None,r.point(2f64,0.2f64,2f64),0f64,None,b);
    let wall=sculpt.box(base,r.point(0f64,0.5f64,0f64),None,r.point(0.6f64,0.5f64,0.4f64),0f64,None,b);
    return sculpt.ready(wall,5);
}
fn footOptions()->l.Wall {
    let base=l.defaults();
    let options=l.Settings{..base,field:g.Field{..base.field,top:0.3f64},seed:2f64};
    return l.Wall{..l.wallOptions(),settings:options,box:Some(l.box(0f64,0f64,0.6f64,0.4f64)),
        reach:0.2f64,every:0.2f64};
}
fn atFoot(q:p.Site)->Bool {
    let d=m.max(m.abs(q.p.x)-0.6f64,m.abs(q.p.z)-0.4f64);
    return d>0f64 && d<0.22f64 && m.abs(q.p.y)<0.02f64;
}
fn boxes(a:r.Point)->f64 {
    let floor=model.Box{half:r.point(2f64,0.2f64,2f64),rounding:0f64};
    let wall=model.Box{half:r.point(0.6f64,0.5f64,0.4f64),rounding:0f64};
    return m.min(model.box_distance(floor,r.sub(a,r.point(0f64,-0.2f64,0f64))),
        model.box_distance(wall,r.sub(a,r.point(0f64,0.5f64,0f64))));
}
fn direct(t:g.Target)->Option<p.Site> {return g.project(t,fn(a)=>boxes(a));}
fn wallSites()->List<p.Site> {return l.wallBase(footOptions(),fn(q)=>direct(q));}
fn test_foot_of_wall_is_outside_close_grounded_and_deterministic()->Bool {
    let first=l.wallBase(footOptions(),fn(q)=>direct(q));
    let second=wallSites();
    return length(first)==22 && first==second && foldl(first,true,fn(q)=>fn(ok)=>ok && atFoot(q));
}
// The full two-box pass also agrees with sculpt_capture.ready. Sample
// one edge ray against the indexed scene here to keep its test cost low.
fn test_retained_scene_matches_the_wall_edge_ray()->Bool {
    let q=g.target(footOptions().settings.field,p.xz(0.7837874331115745f64,-0.15233937893528493f64),
        1.6623796661759283f64,1f64,false,0.05f64);
    let hit=scene.sample(slab(),q);
    return hit==direct(q) && hit.fold(fn(v)=>v.p.y==0.013459131019958312f64 && v.n==r.identity().y,fn(u)=>false);
}
fn test_only_supported_wall_props_are_made_in_original_order()->Bool {
    let qs=wallSites();
    let built=s.assign(s.starter(),qs,p.look(0.05f64,["stone","leaf"]),p.defaults());
    return length(built)==length(qs) && built.map(fn(b)=>b.q)==qs &&
        built.map(fn(b)=>b.key)==["pebble","tuft","pebble","pebble","pebble","pebble","tuft","pebble","stones",
            "pebble","pebble","tuft","stones","stones","pebble","stones","stones","tuft","pebble","tuft","tuft","pebble"] &&
        foldl(built,true,fn(b)=>fn(ok)=>ok && length(b.parts)>0) && length(geo.solids(built))==35;
}
