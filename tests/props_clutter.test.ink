module Studio.PropsClutterTest;
import "../src/props_library.ink" as p;
import "../src/props_ground.ink" as g;
import "../src/props_layout.ink" as l;
import "../src/props_area.ink" as a;
import "../src/props_clutter.ink" as c;
import "../src/props_starter.ink" as s;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

// In the pinned custom scene each make raises the surface by a tenth.
// All sites for one rule are found before the first of its makers runs.
record Sheet {sites:List<p.Site>,keys:List<String>,y:f64,}
fn empty()->Sheet {return Sheet{sites:[],keys:[],y:0f64};}
fn marks()->p.Library {
    return p.library("marks",[p.prop("red",[]),p.Prop{..p.prop("blue",[]),weight:1.2f64},
        p.prop("green",["green"]),p.Prop{..p.prop("blank",["missing"]),weight:8f64}]);
}
fn forbid(rule:c.Rule,keys:List<String>)->c.Rule {
    return c.Rule{..rule,weights:keys.map(fn(k)=>p.value(k,0f64))};
}
fn settings(seed:f64)->l.Settings {return l.Settings{..l.defaults(),seed:seed};}
fn rules()->List<c.Rule> {
    let common=l.Settings{..settings(2f64),gap:Some(0.12f64)};
    let box=c.area(a.Area{..a.defaults(),settings:common,n:3,box:Some(a.box(-1f64,1f64,-0.25f64,0.45f64))});
    let path=c.along([p.xz(0f64,0f64),p.xz(0.8f64,0f64)],l.Along{..l.pathOptions(),
        settings:settings(7f64),side:"left",skip:0f64,every:0.32f64});
    let edge=l.Segment{a:p.xz(0f64,0.5f64),b:p.xz(1f64,0.5f64)};
    let wall=c.wall(l.Wall{..l.wallOptions(),settings:settings(42f64),walls:[edge],every:0.5f64,skip:0f64,corners:0});
    let around=c.around(l.Around{..l.ringOptions([p.xz(0.2f64,0.1f64),p.xz(0.9f64,0.7f64)]),
        n:2,reach:0.17f64,settings:settings(-3f64)});
    let off=c.area(a.Area{..a.defaults(),n:2});
    let end=c.area(a.Area{..a.defaults(),n:2,settings:settings(22f64),disc:a.disc(0.5f64,0.25f64,0.3f64)});
    return [forbid(box,["red"]),forbid(path,["blue"]),wall,forbid(around,["green"]),forbid(off,["blue","red","green"]),end];
}
fn chance(index:u32,x:p.XZ)->f64 {
    if index==0 {return if x.x>0f64 {1f64} else {0f64};}
    return if index==1 {0f64} else {1f64};
}
fn raised(state:Sheet,q:g.Target)->Option<p.Site> {return g.plane(q,state.y);}
fn find(before:Sheet,i:u32,which:c.Finder)->List<p.Site> {
    return c.find(which,fn(x)=>chance(i,x),fn(q)=>raised(before,q));
}
fn draw(scene:Sheet,f:p.Frame)->Sheet {
    let keys=scene.keys.concat([f.key]);
    return Sheet{keys:keys,sites:scene.sites.concat([f.q]),y:f64_from_u32(length(keys))/10f64};
}
fn batch(items:List<c.Rule>)->Sheet {
    return c.clutter<Sheet>(empty(),marks(),p.look(0.05f64,["green"]),items,
        fn(b,i,which)=>find(b,i,which),fn(b,f)=>draw(b,f));
}
fn test_clutter_uses_each_rule_seed_and_weights_on_a_single_ground_snapshot()->Bool {
    let scene=c.clutter<Sheet>(empty(),marks(),p.look(0.05f64,["green"]),rules(),
        fn(b,i,which)=>find(b,i,which),fn(b,f)=>draw(b,f));
    let first=scene.sites.at_or(0,p.site(r.zero(),0f64,0f64));
    let last=scene.sites.at_or(13,first);
    return scene.keys==["blue","blue","green","red","green","green","blue","blue","blue","red","blue","blue","blue","green"] &&
        scene.sites.map(fn(q)=>q.p.y)==[0f64,0f64,0f64,0.3f64,0.3f64,0.3f64,0.6f64,0.6f64,0.8f64,0.8f64,0.8f64,0.8f64,1.2f64,1.2f64] &&
        scene.y==1.4f64 && m.dist(first.p,r.point(0.4685018886812031f64,0f64,-0.022501097386702917f64))<1e-13f64 &&
        m.dist(last.p,r.point(0.23242375995307746f64,1.2f64,0.3456279484178923f64))<1e-13f64 && batch([])==empty();
}
fn test_plain_starter_clutter_retains_mixed_geometry_and_original_site_order()->Bool {
    let lib=p.only(s.starter(),["rock","pebble","twig","mushroom"]);
    let style=p.look(0.05f64,["wood","stone","leaf","cap","stem"]);
    let built=c.onPlane(0.125f64,lib,style,rules().take(4));
    let total:u32=foldl(built,0,fn(b)=>fn(n)=>n+length(b.parts));
    return built.map(fn(b)=>b.key)==["twig","twig","pebble","mushroom","pebble","pebble",
        "pebble","mushroom","pebble","twig","pebble","twig"] && total==18 &&
        foldl(built,true,fn(b)=>fn(ok)=>ok && b.q.p.y==0.125f64 && b.px==0.05f64) &&
        c.onPlane(0.125f64,lib,p.look(0f64,[]),rules())==[];
}
