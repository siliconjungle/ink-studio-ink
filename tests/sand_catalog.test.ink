module Studio.SandCatalogTests;

import "../src/sand_grid.ink" as g;
import "../src/sand_materials.ink" as mat;
import "../src/sand_state.ink" as st;
import "../src/sand_runtime.ink" as sim;
import "../src/sand_draw.ink" as draw;
import "../src/sand_tools.ink" as tools;
import "../src/rig.ink" as r;

// kq-sandbox.js at ee23e527. Eight additions to KIT.sandbox.materials
// and one pair in KIT.sandbox.reactions, before creating the grid.
fn solid(name:String,tint:u32)->mat.Material {
    return mat.base(name,2,4f64,0.1f64,1f64,[tint]);
}
fn authored()->List<mat.Material> {
    return [
        mat.Material{..solid("glaze",0xab2255),temp:Some(41.25f64),melt:mat.change(600f64,"slip"),breaks:"chips"},
        mat.Material{..solid("salt",0x7744cc),temp:Some(16f64)},
        mat.Material{..solid("slip",0xf08822),freeze:mat.change(40f64,"glaze")},
        mat.Material{..solid("chips",0xbaca99),state:3},
        mat.Material{..solid("flash",0xaf233c),cols:[0xaf233c,0x420f31,0x1457a0],glow1:60f64,
            life0:1f64,life1:1f64,leaves:"coal"},
        mat.Material{..solid("tile",0x445566),brittle:true,breaks:"bead"},
        solid("coal",0x359824),mat.Material{..solid("bead",0xcaffee),state:3}
    ];
}
fn raw()->Result<g.Grid,String> {
    return g.grid(r.zero(),r.point(0.5f64,0.5f64,0.25f64),0.25f64,None);
}
fn registered(q:g.Grid)->g.Grid {
    return g.register(g.Grid{..q,seed:2f64},authored(),[mat.rule("glaze","salt","flash","tile",1f64)]);
}
fn tint(p:r.Point)->String {
    return if p.y>0.25f64 {""} else {choose(p.x<0.25f64,"glaze","salt")};
}
fn painted()->Result<g.Grid,String> {
    let q=raw()?;
    return g.fill(registered(q),fn(p)=>tint(p));
}
fn spec()->Result<g.Spec,String> {
    let q=painted()?;
    return g.spec(q,None,[],[]);
}
fn order()->List<String> {
    return ["air","wall","glaze","salt","fire","smoke","steam","water","ice","snow","acid","gravel",
        "dust","slip","chips","fumes","lava","basalt","flash","tile","coal","bead"];
}
fn test_grid_expands_cycles_pair_products_and_their_breakage_before_resolving_ids()->Bool {
    return spec().fold(fn(q)=>q.field.names==order() && q.colors.at_or(18,[])==[3941295,3215170,10508052] &&
        st.row(q,2).melt==13 && st.row(q,13).freeze==2 && st.row(q,18).leaves==20 && st.row(q,19).breaks==21 &&
        mat.reaction(q.table,3,2)==Some(mat.Reaction{a:19,b:18,chance:1f64}),fn(e)=>false);
}
fn overridden()->Result<g.Spec,String> {
    let q=painted()?;
    let glaze=mat.Material{..solid("glaze",0xff0000),temp:Some(99f64),alpha:0.5f64,breaks:"stone"};
    return g.spec(q,None,[glaze],[mat.rule("glaze","salt","slip","stone",0.2f64)]);
}
fn test_runtime_override_changes_behavior_after_authoring_temperature_and_color()->Bool {
    return overridden().fold(fn(q)=>q.field.names==order() && q.field.temp.at_or(17,0f64)==41.25f64 &&
        st.row(q,2).temp==99f64 && st.row(q,2).alpha==0.5f64 && q.colors.at_or(2,[])==[5579435] &&
        st.row(q,2).breaks== -1 && mat.reaction(q.table,2,3)==Some(mat.Reaction{a:13,b:-1,chance:0.2f64}),
        fn(e)=>false);
}
fn bad()->Result<g.Spec,String> {
    let q=painted()?;
    let tile=mat.Material{..solid("tile",0x445566),breaks:"not-authored"};
    return g.spec(g.register(q,[tile],[]),None,[],[]);
}
fn test_unregistered_names_do_not_leak_and_unresolved_products_mark_invalid_grids()->Bool {
    return raw().fold(fn(q)=>g.fill(q,fn(p)=>"salt").fold(fn(v)=>false,fn(e)=>e=="Unknown sandbox material") &&
        bad().fold(fn(v)=>false,fn(e)=>e=="Invalid sandbox material list"),fn(e)=>false);
}

record View {cells:st.State,art:draw.State,}
fn display(a:st.State,art:draw.State)->View {
    let b=draw.draw(draw.clearRows(art),a.cells,a.stamp,a.flyDirty);
    return View{cells:st.afterDraw(a),art:b};
}
fn initial(q:g.Spec)->View {
    let a=st.snapshot(st.create(q));
    return View{cells:st.afterDraw(a),art:draw.draw(draw.create(544),a.cells,a.stamp,a.flyDirty)};
}
fn advance(a:View)->View {
    let b=st.snapshot(sim.step(st.restore(a.cells),sim.prepare(a.cells.cells.spec)));
    return display(b,a.art);
}
fn first(a:View,b:View)->Bool {
    let before=draw.slot(a.art,0);
    let flash=draw.Splat{x:0.145382359623909,y:0.1351911723613739,z:0.1046176478266716,
        alpha:3.0,variance:0.02250000089406967,rgb:10508052,flags:32};
    let tile=draw.slot(b.art,1);
    return a.art.rows==[1,1] && before.rgb==5579435 && before.x==0.1252647042274475 &&
        draw.slot(a.art,1).rgb==13386871 && b.art.rows==[1,0] && draw.slot(b.art,0)==flash &&
        tile.x==0.3944999873638153 && tile.rgb==6706500 && b.cells.cells.material.at_or(17,0)==18 &&
        b.cells.cells.material.at_or(18,0)==19 && b.cells.cells.temp.at_or(17,0f64)==39.66239929199219f64 &&
        b.cells.cells.temp.at_or(18,0f64)==16.571138381958008f64;
}
fn kicked(a:View)->View {
    let p=r.point(0.375f64,0.125f64,0.125f64);
    return display(st.snapshot(tools.push(st.restore(a.cells),p,0.15f64,0.4f64)),a.art);
}
fn brittle(a:View,b:View)->Bool {
    let loose=draw.Splat{x:0.375,y:0.125,z:0.125,alpha:3.0,variance:0.018906250596046448,rgb:15663050,flags:0};
    let hidden=draw.Splat{..draw.slot(a.art,1),y: -100.0,alpha:0.0};
    return a.art.rows==[0,0] && a.cells.cells.temp.at_or(17,0f64)==38.197330474853516f64 &&
        a.cells.cells.temp.at_or(18,0f64)==17.08005714416504f64 && b.art.rows==[1,0] &&
        b.cells.cells.material.at_or(18,1)==0 && b.cells.cells.flying.map(fn(f)=>f.material)==[21] &&
        draw.slot(b.art,1)==hidden && draw.slot(b.art,32)==loose;
}
fn replay(q:g.Spec)->Bool {
    let a=initial(q);
    let b=advance(a);
    let c=advance(b);
    let d=kicked(c);
    let e=advance(d);
    let coal=draw.slot(e.art,0);
    return first(a,b) && brittle(c,d) && e.cells.cells.material.at_or(17,0)==20 && coal.rgb==2398261 &&
        e.cells.cells.temp.at_or(17,0f64)==37.14916229248047f64 && coal.y==0.12636764347553253 &&
        draw.slot(e.art,32).y==0.13708332180976868;
}
fn test_touch_heats_and_glows_then_airborne_powder_and_decay_use_the_same_catalog()->Bool {
    return spec().fold(fn(q)=>replay(q),fn(e)=>false);
}

fn walls(q:g.Grid)->Result<g.Grid,String> {
    return g.walls(registered(q),fn(p)=>p.y-0.25f64,None,fn(p)=>"salt");
}
fn kiln()->Result<g.Grid,String> {
    let q=raw()?;
    let a=walls(q)?;
    return g.bakedBox(a,r.zero(),r.point(0.25f64,0.25f64,0.25f64),"glaze");
}
fn feedAt(a:g.Grid)->Result<g.Grid,String> {
    let feed=g.Source{..g.source(a,"slip",r.point(0.375f64,0.375f64,0.125f64)),radius:0.15f64};
    return g.emitter(a,feed);
}
fn feeder()->Result<g.Spec,String> {
    let a=kiln()?;
    let b=feedAt(a)?;
    return g.spec(b,None,[],[]);
}
fn emitted(q:g.Spec)->Bool {
    let a=initial(q);
    let b=advance(a);
    let c=advance(b);
    return q.field.names.take(5)==["air","wall","salt","glaze","slip"] && q.field.baked.at_or(17,0)==1 &&
        q.field.baked.at_or(18,0)==1 && q.field.material.at_or(17,0)==3 && q.field.material.at_or(18,0)==2 &&
        b.cells.cells.material.at_or(30,1)==0 && c.cells.cells.material.at_or(30,0)==4 &&
        c.cells.cells.temp.at_or(30,0f64)==19.958663940429688f64 && c.cells.cells.material.at_or(17,0)==3 &&
        c.cells.cells.material.at_or(18,0)==2 && draw.slot(b.art,0).rgb==0 && draw.slot(c.art,0).rgb==2263280;
}
fn test_authored_walls_do_not_react_and_source_emits_into_neighbor_with_authored_color()->Bool {
    return feeder().fold(fn(q)=>emitted(q),fn(e)=>false);
}
