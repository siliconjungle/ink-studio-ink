module Studio.PropsSceneTest;
import "../src/props_library.ink" as p;
import "../src/props_ground.ink" as g;
import "../src/props_area.ink" as area;
import "../src/props_clutter.ink" as c;
import "../src/geometry_sdf.ink" as sdf;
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

// The combined clutter call and the CLI's standalone assign use the
// same 22 sites. Clutter reuses the wall's seed (2) for assignment. The
// original makes 34 additional solids here, one fewer than with seed 1.
fn test_wall_clutter_reuses_the_layout_seed_for_prop_assignment()->Bool {
    let wall=sdf.box(r.point(0f64,0.5f64,0f64),None,r.point(0.6f64,0.5f64,0.4f64),0f64);
    let field=scene.stage(base().solids.concat([geo.native(wall,"wall",0.05f64)]));
    let look=p.look(0.05f64,["stone","leaf"]);
    let out=scene.dress(field,s.starter(),look,[c.wall(footOptions())]);
    let seeded=p.Selection{..p.defaults(),seed:2f64};
    return length(out.solids)==36 && out.placed==s.assign(s.starter(),wallSites(),look,seeded) &&
        out.placed.map(fn(b)=>b.key)==["pebble","tuft","pebble","tuft","tuft","pebble","stones","pebble","pebble",
            "pebble","tuft","tuft","pebble","tuft","pebble","tuft","pebble","tuft","stones","pebble","pebble","pebble"];
}

// A second, real makeSculpt run with four rules on a plain slab. The pot
// lands on the crate before a ring and a path use the changed surface.
fn choices()->List<String> {return ["crate","pot","pebble","tuft"];}
fn just(rule:c.Rule,key:String)->c.Rule {
    return c.Rule{..rule,weights:choices().map(fn(k)=>p.value(k,if k==key {1f64} else {0f64}))};
}
fn settings(seed:f64,top:f64)->l.Settings {
    return l.Settings{..l.defaults(),seed:seed,field:g.Field{..g.field(),top:top}};
}
fn stack()->List<c.Rule> {
    let center=area.Area{..area.defaults(),n:1,settings:l.Settings{..settings(9f64,1.2f64),gap:Some(0f64)},
        box:Some(area.box(0f64,0f64,0f64,0f64))};
    let ring=l.Around{..l.ringOptions([p.xz(0f64,0f64)]),settings:settings(12f64,0.8f64),n:3,radius:0.65f64};
    let path=l.Along{..l.pathOptions(),settings:settings(3f64,0.75f64),off:0.45f64,side:"left",every:0.45f64,skip:0f64};
    return [just(c.area(center),"crate"),just(c.area(center),"pot"),just(c.around(ring),"pebble"),
        just(c.along([p.xz(-0.6f64,0.3f64),p.xz(0.6f64,0.3f64)],path),"tuft")];
}
fn base()->scene.Stage {
    let ground=sdf.box(r.point(0f64,-0.2f64,0f64),None,r.point(2f64,0.2f64,2f64),0f64);
    return scene.stage([geo.native(ground,"base",0.05f64)]);
}
fn style()->p.Look {return p.look(0.05f64,["wood","planks","clay","stone","leaf"]);}
fn center(field:scene.Stage)->Option<p.Site> {
    let t=g.target(settings(9f64,1.2f64).field,p.xz(0f64,0f64),0f64,1f64,false,0f64);
    return scene.project(field,t);
}
fn test_dress_projects_later_rules_onto_the_actual_crate_and_pot()->Bool {
    let lib=p.only(s.starter(),choices());
    let out=scene.dress(base(),lib,style(),stack());
    let heights=out.placed.map(fn(b)=>b.q.p.y);
    let top=center(out);
    return length(out.solids)==22 && out.placed.map(fn(b)=>b.key)==["crate","pot","pebble","pebble","pebble","tuft","tuft"] &&
        m.abs(heights.at_or(0,0f64)-0.003f64)<1e-12f64 && m.abs(heights.at_or(1,0f64)-0.34503372225328627f64)<1e-12f64 &&
        m.abs(heights.at_or(4,0f64)-0.003478381374030594f64)<1e-12f64 &&
        m.abs(heights.at_or(6,0f64)-0.018199070492342262f64)<1e-12f64 &&
        top.fold(fn(q)=>m.abs(q.p.y-0.6010833850307534f64)<1e-12f64,fn(u)=>false);
}
fn test_empty_ground_and_missing_roles_do_not_add_solids()->Bool {
    let empty=scene.stage([]);
    let slab=base();
    let lib=p.only(s.starter(),choices());
    let one=stack().take(1);
    return scene.distance(empty,r.zero())==1f64 && center(empty)==None &&
        scene.dress(empty,lib,style(),one)==empty && scene.dress(slab,lib,p.look(0.05f64,[]),one)==slab;
}

// Look down from below an overhang. Its shadow spans fully occluded,
// partly lit and fully lit sites even though every floor normal is up.
fn overhang()->scene.Stage {
    let plate=sdf.box(r.point(-0.42f64,0.72f64,0.43f64),None,r.point(0.38f64,0.02f64,0.36f64),0f64);
    return scene.stage(base().solids.concat([geo.native(plate,"roof",0.05f64)]));
}
fn partialShade()->area.Area {
    let field=g.Field{..g.field(),top:0.35f64,shade:Some(p.span(0.4f64,0.51f64))};
    let setup=l.Settings{..l.defaults(),seed:17f64,gap:Some(0f64),field:field};
    return area.Area{..area.defaults(),settings:setup,n:3,box:Some(area.box(-0.5f64,0.5f64,-0.65f64,0.65f64))};
}
fn matchLight(sites:List<p.Site>,index:u32,x:f64,sun:f64)->Bool {
    let q=sites.at_or(index,p.site(r.zero(),0f64,0f64));
    return m.abs(q.p.x-x)<1e-13f64 && m.abs(q.p.y-0.0035f64)<1e-13f64 && q.n==r.identity().y &&
        q.sun.fold(fn(light)=>m.abs(light-sun)<1e-13f64,fn(u)=>false);
}
fn test_area_selects_only_the_partial_shade_of_an_overhang()->Bool {
    let before=overhang();
    let sites=area.area(partialShade(),fn(x)=>1f64,fn(q)=>scene.project(before,q));
    return length(sites)==3 && matchLight(sites,0,0.1771502960473299f64,0.5039276038000002f64) &&
        matchLight(sites,1,-0.4360638586804271f64,0.47876502743565574f64) &&
        matchLight(sites,2,0.45703472616150975f64,0.4203761486990164f64);
}
fn chance(i:u32,x:p.XZ)->f64 {return if i==0 && x.z<=0f64 {0f64} else {1f64};}
fn locate(state:scene.Stage,i:u32,f:c.Finder)->List<p.Site> {
    return c.find(f,fn(x)=>chance(i,x),fn(q)=>scene.project(state,q));
}
fn test_custom_chance_applies_to_one_rule_then_the_new_rock_redirects_the_next()->Bool {
    let lib=p.only(s.starter(),["pebble"]);
    let rule=c.area(partialShade());
    let out=c.clutter<scene.Stage>(overhang(),lib,style(),[rule,rule],
        fn(state,i,f)=>locate(state,i,f),fn(state,f)=>scene.put(state,s.make(f)));
    let sites=out.placed.map(fn(item)=>item.q);
    return length(out.solids)==6 && out.placed.map(fn(item)=>item.key)==["pebble","pebble","pebble","pebble"] &&
        matchLight(sites,0,-0.4360638586804271f64,0.47876502743565574f64) &&
        matchLight(sites,1,0.1771502960473299f64,0.5039276038000002f64) &&
        matchLight(sites,2,0.45703472616150975f64,0.4203761486990164f64) &&
        matchLight(sites,3,0.45009332173503935f64,0.43381571334498453f64);
}
