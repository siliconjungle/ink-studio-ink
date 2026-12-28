module StudioPhysicsSandTests;

import "../src/physics_sand.ink" as sand;
import "../src/particle_stage.ink" as ps;
import "../src/splat_builder.ink" as b;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "../src/physics_world.ink" as w;
import "../src/physics_contacts.ink" as contact;
import "../src/physics_cloth.ink" as cloth;

// k0-math, k1-stage and k9-matter from ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The pinned makeBuilder emitted one static splat before K.pool(B,n).
fn pool(n:u32)->Result<ps.Stage,String> {
    let builder=b.makeBuilder(42,[0x223344,0xfedcba,0x123456,0x020407]);
    let paint=b.swatch(builder.settings,1,1f64);
    return ps.create(b.iso(builder,r.zero(),0.4f64,paint),n);
}
fn hillside(x:f64,z:f64)->f64 {return r.max(0.3f64,0.6f64-0.5f64*x+0.25f64*z);}
fn tick(s:sand.Sand)->sand.Sand {return sand.update(s,0.06f64,fn(x,z)=>hillside(x,z));}
fn first(st:ps.Stage)->sand.Sand {
    let base=sand.sand(st,0.2f64,1.2f64);
    return sand.pour(base,r.point(0.1f64,0.75f64,0.1f64),6,[1,2,3],0.02f64);
}
fn buffers(st:ps.Stage)->Bool {
    let poured=first(st);
    let frame=tick(poured);
    let expected:List<f32>=[0.09859972447156906,0.9294300675392151,0.09281063824892044,3.0,
        0.01209999993443489,0.0,0.0,5649426.0,0.01209999993443489,0.0,0.01209999993443489,16.0];
    return poured.stage.cursor==6 && poured.stage.scene==st.scene && poured.count==6 &&
        frame.stage.rows==[1] && frame.stage.scene.data.take(16)==st.scene.data.take(16) &&
        frame.stage.scene.data.drop(16).take(12)==expected && length(frame.columns)==1 &&
        frame.stage.scene.base.at_or(17,0.0)== -99.0 && frame.stage.scene.base.at_or(19,0.0)==3.0 &&
        frame.stage.scene.base.at_or(23,0.0)==5649426.0 && !frame.dirty && length(frame.falling)==6;
}
fn test_seeded_pour_updates_visible_splats_and_painter_input()->Bool {
    return pool(8).fold(fn(st)=>buffers(st),fn(e)=>false);
}
fn slots(s:sand.Sand)->List<u32> {
    return foldl(s.columns,[],fn(c)=>fn(order)=>order.concat(c.grains.map(fn(row)=>row.i)));
}
fn downhill(st:ps.Stage)->Bool {
    let four=tick(tick(tick(tick(first(st)))));
    let five=tick(four);
    let six=tick(sand.Sand{..five,stage:ps.clearRows(five.stage)});
    let height=sand.heightAt(six,0.5f64,0.1f64,fn(x,z)=>100f64);
    let expected:List<f32>=[0.5170804858207703,0.3799999952316284,-0.3109382092952728,3.0,
        0.015375999733805656,0.0,0.0,5649426.0,0.015375999733805656,0.0,0.015375999733805656,16.0];
    return length(four.columns)==14 && slots(four)==[3,1,2] && four.dirty &&
        four.stage.scene.data.at_or(16,0.0)==0.6904293894767761 && length(five.columns)==23 &&
        slots(five)==[3,1,2,6,4,5] && five.dirty && !six.dirty && six.stage.rows==[0] &&
        g.abs(height.value-0.535f64)<0.00000001f64 && six.stage.scene.data.drop(64).take(12)==expected &&
        length(six.falling)==0 && tick(six)==six;
}
fn test_three_pass_sloped_settling_reaches_plateau_and_quiesces()->Bool {
    return pool(8).fold(fn(st)=>downhill(st),fn(e)=>false);
}

fn settle(s:sand.Sand,n:u32)->sand.Sand {
    return repeat_until(n,s,fn(state)=>false,fn(i)=>fn(state)=>sand.flat(state,0.033f64,0f64));
}
fn wrap(st:ps.Stage)->Bool {
    let seeded=ps.Stage{..st,seed:123,physicsOwned:[false,false,true]};
    let a=sand.pour(sand.sand(seeded,0f64,0f64),r.point(0.24f64,0.1f64,0.08f64),3,[1,2],0f64);
    let first=settle(a,1);
    let rest=settle(first,5);
    let resume=sand.Sand{..rest,stage:ps.Stage{..ps.clearRows(rest.stage),physicsOwned:[]}};
    let more=sand.pour(resume,r.point(0.24f64,0.06f64,0.08f64),2,[3],0.02f64);
    let final=settle(more,9);
    return first.stage.scene.data.at_or(16,0.0)==0.10002704709768295 &&
        first.stage.scene.data.at_or(23,0.0)==12246270.0 && first.stage.cursor==1 &&
        rest.stage.scene.data.drop(32)==st.scene.data.drop(32) && slots(rest)==[1,2,1] &&
        rest.stage.scene.data.at_or(16,0.0)==0.08448212593793869 && !rest.dirty &&
        final.stage.scene.data.at_or(16,0.0)==0.21649739146232605 &&
        final.stage.scene.data.at_or(18,0.0)== -0.09005998075008392 &&
        final.stage.scene.data.at_or(32,0.0)==0.265402227640152 && final.stage.scene.data.at_or(39,0.0)==459778.0 &&
        final.stage.cursor==1 && final.stage.rows==[1] && slots(final)==[1,2,1,2,1] &&
        length(final.columns)==13 && final.count==5 && !final.dirty;
}
fn test_ring_overwrite_skips_owned_slots_and_resumes_after_sleep()->Bool {
    return pool(2).fold(fn(st)=>wrap(st),fn(e)=>false);
}

fn rainSheet()->w.World {
    let at=r.point(-1f64,1f64,-1f64);
    let u=r.point(2f64,0f64,0f64);
    let v=r.point(0f64,0f64,2f64);
    let grid=cloth.Spec{..w.fabricGrid(at,u,v),nu:3,nv:3,stretch:0.001f64,shear:0.001f64};
    let anchors=[w.fixed("a",0,at),w.fixed("b",2,r.add(at,u)),w.fixed("c",6,r.add(at,v)),
        w.fixed("d",8,r.add(r.add(at,u),v))];
    let rain=w.Collector{..w.collector(0.08f64),rain:0.035f64,density:160f64};
    let tarp=w.Shape{..w.sheet("tarp",grid),mass:2f64,attachments:anchors,water:rain};
    let config=w.Config{..w.settings(),damping:4f64,ground:-2f64};
    return w.deformables(config,[tarp]).fold(fn(world)=>world,fn(message)=>w.World{config:config,meshes:[]});
}
fn soaked(world:w.World,n:u32)->List<contact.Fabric> {
    let initial=w.initial(world,[]);
    let s=repeat_until(n,initial,fn(q)=>false,fn(i)=>fn(q)=>
        w.step(world,q,w.idle(),0.05f64,0.05f64*f64_from_u32(i+1)).fold(fn(next)=>next,fn(e)=>q));
    return w.surfaces(world,s);
}
fn floorAt(s:List<contact.Fabric>,x:f64,z:f64)->f64 {
    let seat=contact.columns(s,x,z,-3f64,1.5f64,"").at_or(0,contact.absent());
    return if seat.hit {seat.point.y} else {-2f64};
}
fn onTarp(system:sand.Sand,surface:List<contact.Fabric>)->sand.Sand {
    return sand.update(system,0.032f64,fn(x,z)=>floorAt(surface,x,z));
}
fn wetTarp(st:ps.Stage)->Bool {
    let world=rainSheet();
    let initial=soaked(world,4);
    let later=soaked(world,8);
    let issued=sand.pour(sand.sand(st,0.35f64,1.5f64),r.point(0f64,1.12f64,0f64),6,[1,2,3],0.05f64);
    let settled=repeat(9,issued,fn(i)=>fn(q)=>onTarp(q,initial));
    let cached=sand.heightAt(settled,-0.175f64,0.175f64,fn(x,z)=>floorAt(later,x,z));
    let live=floorAt(later,-0.175f64,0.175f64);
    let expected:List<f32>=[-0.13857674598693848,1.0285149812698364,-0.11783356964588165,3.0,
        0.047088999301195145,0.0,0.0,5649426.0,0.047088999301195145,0.0,0.047088999301195145,16.0];
    return !settled.dirty && length(settled.columns)==16 && slots(settled)==[5,1,2,4,3,6] &&
        settled.stage.scene.data.drop(16).take(12)==expected &&
        g.abs(live-0.7530831531814497f64)<0.00000001f64 && g.abs(cached.value-0.9149152299295359f64)<0.00000001f64;
}
fn test_rain_sags_tarp_while_sand_remembers_first_sample_of_each_column()->Bool {
    return pool(6).fold(fn(st)=>wetTarp(st),fn(e)=>false);
}
