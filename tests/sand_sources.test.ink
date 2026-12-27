module Studio.SandSourcesTests;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/sand_sources.ink" as feed;
import "../src/rig.ink" as r;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, KIT.sandbox.step, sampled
// just before the motion pass. Grid 12 x 7 x 7 including its shell.
fn room()->Result<g.Grid,String> {
    return g.grid(r.point(2f64,-3f64,1f64),r.point(2.5f64,1.25f64,1.25f64),0.25f64,None);
}
fn point(x:f64,y:f64,z:f64)->r.Point {
    return r.point(2f64+(x-0.5f64)*0.25f64,-3f64+(y-0.5f64)*0.25f64,1f64+(z-0.5f64)*0.25f64);
}
fn initial(spec:g.Spec)->st.Live {
    let s=st.create(spec);
    return st.Live{..s,sid:1,awake:buffer([0,0]),redraw:buffer([0,0])};
}
fn drop(base:g.Grid,m:String,x:f64,y:f64,z:f64)->g.Source {
    return g.Source{..g.source(base,m,point(x,y,z)),radius:0f64};
}
fn spouts()->Result<g.Spec,String> {
    let a=room()?;
    let b=g.emitter(a,g.Source{..drop(a,"steam",2f64,2f64,2f64),amount:2,every:2})?;
    let c=g.emitter(b,g.Source{..drop(a,"water",4f64,1f64,2f64),amount:3,radius:0.39f64,temp:Some(34.1f64)})?;
    let d=g.emitter(c,g.Source{..drop(a,"lava",8f64,4f64,3f64),amount:2,radius:0.43f64,every:2,
        velocity:Some(r.point(1.1f64,3.6f64,-0.8f64))})?;
    return g.spec(g.Grid{..d,rate:20f64},None,[],[]);
}
fn none()->g.Particle {return g.Particle{p:r.zero(),v:r.zero(),material:0,temp:0f64};}
fn jets(spec:g.Spec)->Bool {
    let s=feed.feed(initial(spec),feed.prepare(spec));
    let v=r.point(0.2199999988079071f64,0.7200000286102295f64,-0.1599999964237213f64);
    let a=s.flying.at_or(0,none());
    let b=s.flying.at_or(1,none());
    return s.rng==3441846421 && s.flyDirty && s.ages==[0,0] && a.material==4 && a.temp==1150f64 &&
        a.v==v && b.v==v && a.p==r.point(9.521343231201172f64,4.5f64,2.1630947589874268f64) &&
        b.p==r.point(9.565122604370117f64,4.5f64,4.611880779266357f64) &&
        s.awake.freeze()==[8,8] && s.redraw.freeze()==[1,0] && s.changed.freeze()==[0];
}
fn test_disk_jets_use_world_velocity_and_full_random_order()->Bool {
    return spouts().fold(fn(spec)=>jets(spec),fn(e)=>false);
}
fn cadence(spec:g.Spec)->Bool {
    let plan=feed.prepare(spec);
    let s=feed.feed(initial(spec),plan);
    let first=s.material.at_or(194,0)==2 && s.life.at_or(194,0)==847 && s.tone.at_or(194,0)==240 &&
        s.temp.at_or(194,0f64)==108f64 && s.temp.at_or(112,0f64)==34.099998474121094f64 &&
        s.tone.at_or(112,0)==139 && s.tone.at_or(123,0)==188 && s.tone.at_or(125,0)==110;
    let q=feed.feed(st.Live{..s,steps:1,sid:2,changed:Buffer.empty(),flyDirty:false},plan);
    return first && q.rng==2381376499 && !q.flyDirty && length(q.flying)==2 &&
        q.material.at_or(124,0)==3 && q.tone.at_or(124,0)==141 && q.stamp.at_or(124,0)==2 && q.stamp.at_or(194,0)==1;
}
fn test_second_step_skips_jets_and_preserves_occupied_cells()->Bool {
    return spouts().fold(fn(spec)=>cadence(spec),fn(e)=>false);
}
fn heated()->Result<g.Spec,String> {
    let a=room()?;
    let centre=point(7f64,2f64,2f64);
    let wide=g.Heater{at:centre,radius:0.5f64,temp:100.1f64,rate:0.17f64};
    let narrow=g.Heater{at:centre,radius:0.25f64,temp: -8.3f64,rate:0.37f64};
    let b=g.sink(g.Grid{..a,heaters:[wide,narrow]},point(1f64,1f64,1f64));
    return g.spec(b,None,[],[]);
}
fn bounds(spec:g.Spec)->Bool {
    let plan=feed.prepare(spec);
    let blank=feed.Region{cells:[],chunks:[]};
    let regions=plan.heaters.map(fn(h)=>h.region);
    let wide=regions.at_or(0,blank);
    let narrow=regions.at_or(1,blank);
    return wide.chunks==[0,1] && narrow.chunks==[0] && narrow.cells==[199] &&
        wide.cells==[102,103,104,114,115,116,126,127,128,186,187,188,198,199,200,210,211,212,270,271,272,282,283,284,294,295,296] &&
        plan.drains.at_or(0,blank).cells==[97,98,109,110,181,182,193,194];
}
fn test_clipped_sphere_strict_distance_and_chunk_order()->Bool {
    return heated().fold(fn(spec)=>bounds(spec),fn(e)=>false);
}
fn warming(spec:g.Spec)->Bool {
    let s=initial(spec);
    let q=feed.feed(st.Live{..s,awake:s.awake.set(1,5)},feed.prepare(spec));
    return q.awake.freeze()==[2,5] && q.redraw.freeze()==[0,0] &&
        q.temp.at_or(197,0f64)==20f64 && q.temp.at_or(198,0f64)==33.617000579833984f64 &&
        q.temp.at_or(199,0f64)==18.107709884643555f64;
}
fn test_ordered_float32_heaters_only_raise_sleeping_chunks()->Bool {
    return heated().fold(fn(spec)=>warming(spec),fn(e)=>false);
}

fn mixed()->Result<g.Grid,String> {
    let a=room()?;
    let b=g.emitter(a,drop(a,"water",1f64,1f64,1f64))?;
    let c=g.emitter(b,drop(a,"sand",2f64,1f64,1f64))?;
    let d=g.emitter(c,drop(a,"steam",1f64,2f64,1f64))?;
    return g.emitter(d,drop(a,"fire",3f64,5f64,2f64));
}
fn drains(open:Bool)->Result<g.Spec,String> {
    let a=mixed()?;
    let f=g.emitter(a,drop(a,"steam",3f64,4f64,2f64))?;
    let h=g.emitter(f,drop(a,"fire",3f64,3f64,2f64))?;
    let i=g.emitter(h,drop(a,"stone",1f64,1f64,2f64))?;
    let j=g.emitter(i,drop(a,"water",3f64,1f64,1f64))?;
    let at=point(1f64,1f64,1f64);
    let field=g.sink(g.heater(j,at,0.25f64,220f64),at);
    return g.spec(g.Grid{..field,open:open},None,[],[]);
}
fn drainage(spec:g.Spec)->Bool {
    let q=feed.feed(initial(spec),feed.prepare(spec));
    return q.rng==2851325772 && q.material.at_or(97,1)==0 && q.material.at_or(98,1)==0 &&
        q.temp.at_or(97,0f64)==60f64 && q.stamp.at_or(97,0)==1 && q.tone.at_or(97,0)==222 &&
        q.material.at_or(99,0)==2 && q.material.at_or(109,0)==6 && q.material.at_or(181,0)==4 &&
        q.material.at_or(279,0)==5 && q.material.at_or(363,1)==choose(spec.field.open,0,4) &&
        q.material.at_or(447,1)==choose(spec.field.open,0,5) && q.life.at_or(363,0)==882 &&
        q.life.at_or(447,0)==12 && q.temp.at_or(447,0f64)==950f64;
}
fn test_vent_top_two_layers_after_heat_then_drain_only_loose_matter()->Bool {
    return drains(true).fold(fn(spec)=>drainage(spec),fn(e)=>false);
}
fn test_closed_lid_keeps_gases_and_fire()->Bool {
    return drains(false).fold(fn(spec)=>drainage(spec),fn(e)=>false);
}

fn outside()->Result<g.Spec,String> {
    let a=room()?;
    let b=g.emitter(a,g.Source{..drop(a,"water",-3f64,1f64,2f64),amount:2})?;
    let c=g.emitter(b,g.Source{..drop(a,"sand",11f64,2f64,2f64),velocity:Some(r.zero()),temp:Some(0f64)})?;
    let d=g.emitter(c,g.Source{..drop(a,"ice",8f64,2f64,2f64),every:0})?;
    return g.spec(d,None,[],[]);
}
fn misses(spec:g.Spec)->Bool {
    let q=feed.feed(initial(spec),feed.prepare(spec));
    let jet=q.flying.at_or(0,none());
    return q.rng==1855837785 && q.ages==[0] && jet.p==r.point(11.5f64,2.5f64,2.5f64) &&
        jet.temp==0f64 && jet.material==3 && jet.v==r.zero() &&
        q.material.at_or(200,0)==4 && q.temp.at_or(200,0f64)== -12f64 && q.tone.at_or(200,0)==110 &&
        q.redraw.freeze()==[1,1];
}
fn test_outside_spring_and_zero_velocity_are_distinct()->Bool {
    return outside().fold(fn(spec)=>misses(spec),fn(e)=>false);
}
