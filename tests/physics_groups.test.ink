module StudioPhysicsGroupsTests;
import "../src/physics_groups.ink" as m;
import "../src/physics_colliders.ink" as h;
import "../src/physics_contacts.ink" as c;
import "../src/physics_world.ink" as w;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83. pu40-world-colliders.js,
// pu41-world-contact-motion.js and pu4-world-mechanics.js.
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-8f64;}
fn part()->h.Primitive {return h.box(r.point(0.5f64,0.5f64,0.5f64));}
fn parts()->List<h.Primitive> {
    let cap=h.capsule(r.zero(),r.point(0f64,0.3f64,0f64),0.1f64);
    let toe=h.offsetBox(r.point(0.08f64,0.08f64,0.08f64),r.point(-0.14f64,0.04f64,0f64),0.4f64);
    return [toe,cap];
}
fn yard()->List<m.Body> {
    let crate=m.box("crate",r.point(-1.5f64,1.8f64,0f64),r.point(0.18f64,0.2f64,0.16f64));
    let foot=m.rigid("foot",r.point(-0.68f64,1.48f64,0f64),parts());
    let stop=m.box("stop",r.point(-0.15f64,1.44f64,0f64),r.point(0.12f64,0.48f64,0.2f64));
    return [m.Body{..stop,mass:2f64},m.Body{..foot,root:"crate"},
        m.Body{..crate,mass:3f64,velocity:r.point(12f64,-12f64,0f64)}];
}
fn canvas()->List<c.Fabric> {
    let at=r.point(-1f64,1f64,-1f64);
    let spec=w.fabricGrid(at,r.point(2f64,0f64,0f64),r.point(0f64,0f64,2f64));
    let tarp=w.sheet("tarp",cloth.Spec{..spec,nu:3,nv:3});
    let world=w.deformables(w.settings(),[tarp]).fold(fn(q)=>q,fn(e)=>w.World{config:w.settings(),meshes:[]});
    return w.surfaces(world,w.initial(world,[]));
}
fn plan(rows:List<m.Body>,o:m.Options)->m.Prepared {
    return m.prepare(rows,o).fold(fn(q)=>q,fn(e)=>m.ready([],o));
}
fn hit()->m.Impact {
    return m.Impact{a:"",b:"",partA:0,partB:-1,normal:r.zero(),at:0f64,speed:0f64,system:"",seat:c.absent(),
        measured:false,point:r.zero(),basis:"",slip:r.zero(),impulse:r.zero()};
}
fn test_compound_foot_changes_owner_momentum_and_sends_its_own_sheet_impulse()->Bool {
    let sheet=m.Sheet{system:"fabric",surfaces:canvas()};
    let o=m.Options{..m.options(),floor:true,ground:-2f64,fabric:[sheet],measure:true};
    let start=plan(yard(),o);
    let q=m.sweep(m.settle(start,10),0.05f64,10);
    let first=q.impacts.at_or(0,hit());
    let next=q.impacts.at_or(1,hit());
    return !q.limited && length(q.impacts)==2 && first.a=="foot" && first.b=="stop" &&
        first.partA==1 && first.partB==0 && close(first.at,0.5166666666666667f64) && first.basis=="overlap" &&
        close(first.impulse.x,16f64) && close(first.slip.y,-12f64) && close(first.point.y,1.32f64) &&
        next.a=="foot" && next.b=="" && next.partA==1 && next.partB== -1 && next.measured &&
        next.basis=="surface" && close(next.at,0.5666666666666664f64) && close(next.slip.x,8f64) &&
        close(next.impulse.y,-48f64) && close(next.point.x,-0.42241917345246155f64) && transferred(q);
}
fn transferred(q:m.Prepared)->Bool {
    let load=q.loads.at_or(0,w.direct("",0,r.zero()));
    let root=m.find(q.bodies,"crate");
    let toe=m.find(q.bodies,"foot");
    return length(q.loads)==1 && load.body=="foot" && load.system=="fabric" && load.shape=="tarp" && load.index==1 &&
        close(load.weights.z,0.42241917345246155f64) && close(load.impulse.y,-48f64) &&
        close(root.velocity.x,8f64) && close(root.position.x,-0.9966666666666667f64) &&
        close(toe.position.y,1.14f64) && close(toe.position.x-root.position.x,0.82f64) &&
        close(m.find(q.bodies,"stop").position.y,1.52f64);
}
fn test_simultaneous_floor_hits_emit_only_first_sorted_key_then_settle_second()->Bool {
    let a=m.rigid("a",r.point(5f64,2f64,0f64),[part()]);
    let fall=m.Body{..a,velocity:r.point(0f64,-10f64,0f64)};
    let b=m.Body{..fall,id:"b",root:"b",entity:"b",position:r.point(0f64,2f64,0f64)};
    let s=m.rigid("s",r.point(10f64,2f64,0f64),[part()]);
    let rider=m.Body{..s,velocity:r.point(-20f64,0f64,0f64),angular:r.point(0f64,3f64,0f64)};
    let start=plan([b,fall,rider],m.Options{..m.options(),floor:true,measure:true});
    let q=m.sweep(start,0.25f64,10);
    let first=q.impacts.at_or(0,hit());
    return length(q.impacts)==1 && first.a=="a" && first.basis=="ground" && close(first.at,0.6f64) &&
        first.impulse.y== -10f64 && m.find(q.bodies,"b").velocity.y==0f64 &&
        close(m.find(q.bodies,"b").position.y,0.5f64) && close(m.find(q.bodies,"s").position.x,5f64);
}
fn test_fixed_roots_never_take_impulses_and_overlaps_translate_siblings_together()->Bool {
    let root=m.rigid("root",r.zero(),[part()]);
    let arm=m.Body{..m.rigid("arm",r.point(2f64,0f64,0f64),[part()]),root:"root"};
    let beam=m.Body{..m.rigid("beam",r.point(2.75f64,0f64,0f64),[part()]),root:""};
    let q=m.settle(plan([beam,arm,root],m.options()),3);
    return m.find(q.bodies,"root").position.x== -0.25f64 && m.find(q.bodies,"arm").position.x==1.75f64 &&
        m.find(q.bodies,"beam").position.x==2.75f64 && length(q.impacts)==0;
}
fn test_bad_group_and_duplicate_ids_are_rejected()->Bool {
    let root=m.rigid("root",r.zero(),[part()]);
    let wrong=m.Body{..root,root:"typo"};
    let empty=m.Body{..root,parts:[]};
    return length(plan([wrong],m.options()).bodies)==0 && length(plan([empty],m.options()).bodies)==0 &&
        length(plan([root,root],m.options()).bodies)==0;
}
fn test_convex_order_and_winding_and_separated_tangent()->Bool {
    let points=[r.zero(),r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64)];
    let shell=h.convex(points,[[0,1,2],[0,1,3],[1,2,3],[2,0,3]]).fold(fn(p)=>p,fn(e)=>h.empty());
    let bad=h.convex(points,[[0,1,2],[0,1,3],[1,2,3],[0,1,2]]).fold(fn(p)=>false,fn(e)=>true);
    let left=h.geometry([shell],r.zero(),r.identity());
    let right=h.geometry([part()],r.point(2f64,1.5f64,0f64),r.identity());
    let lower=h.geometry([part()],r.point(2f64,1.4f64,0f64),r.identity());
    let d=r.point(4f64,0f64,0f64);
    let hit=h.sweep(left,lower,d,false);
    return bad && length(shell.edges)==6 && hit.hit && close(hit.time,0.35f64) &&
        close(hit.normal.x,0.7071067811865475f64) && close(hit.normal.y,hit.normal.x) &&
        !h.sweep(left,right,d,false).hit && !h.sweep(left,right,d,true).hit && !h.contact(left,right).hit;
}

fn test_cleanup_impulses_reach_both_floor_listeners_without_extra_timed_hit()->Bool {
    let a=m.Body{..m.rigid("a",r.point(5f64,2f64,0f64),[part()]),velocity:r.point(0f64,-10f64,0f64)};
    let b=m.Body{..a,id:"b",root:"b",entity:"b",mass:2f64,position:r.point(0f64,2f64,0f64)};
    let q=m.sweep(plan([b,a],m.Options{..m.options(),floor:true}),0.25f64,10);
    let flags=q.pushes.map(fn(p)=>p.ground && p.a==p.root && p.b=="" && p.partA==0 && p.partB== -1 &&
        p.normal==r.point(0f64,-1f64,0f64) && p.speed==10f64);
    return length(q.impacts)==1 && q.impacts.at_or(0,hit()).a=="a" && flags==[true,true] &&
        q.pushes.map(fn(p)=>p.a)==["a","b"] && q.pushes.map(fn(p)=>p.impulse)==[10f64,20f64] &&
        length(m.clearPushes(q).pushes)==0;
}
