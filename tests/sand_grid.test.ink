module Studio.SandGridTests;

import "../src/sand_grid.ink" as g;
import "../src/rig.ink" as r;
import "../src/sand_state.ink" as st;
import "../src/sand_runtime.ink" as physics;

// Original src/kit/kq-sandbox.js at ee23e527. Include non-integral
// bounds, a clipped SDF on the last block, painted walls, a palette
// and a source whose material has no cells when spec() runs.
fn room()->Result<g.Grid,String> {
    return g.grid(r.point(-1.375f64,-0.5f64,-1f64),r.point(2.7f64,1.4f64,1.8f64),0.25f64,Some(23.6f64));
}
fn layout(q:g.Grid)->Bool {
    return q.n==g.Size{x:13,y:8,z:10} && g.volume(q.n)==1040 &&
        g.chunks(q.n)==g.Size{x:2,y:1,z:2} &&
        g.population(q,"wall")==512 && g.population(q,"air")==528 &&
        g.population(q,"missing")==0 && g.cellAt(q,q.at)==Some(144) &&
        g.cellAt(q,r.point(-1.376f64,-0.5f64,-1f64))==Some(143) &&
        g.cellAt(q,r.point(-1.7f64,-0.5f64,-1f64))==None &&
        g.cellOf(q,g.mid(q,11f64,6f64,8f64))==r.point(11f64,6f64,8f64) &&
        q.temp.at_or(0,0f64)==23.600000381469727f64;
}
fn test_shell_and_cell_coordinates()->Bool {return room().fold(fn(q)=>layout(q),fn(e)=>false);}
fn surface(p:r.Point)->f64 {
    let d=r.sub(p,r.point(0.025f64,-0.23f64,-0.277f64));
    return sqrt(r.dot(d,d))-0.664f64;
}
fn shape(q:g.Grid)->Result<g.Grid,String> {
    return g.walls(q,fn(p)=>surface(p),None,fn(p)=>if p.x>0.2f64 {"stone"} else {"wood"});
}
fn solid()->Result<g.Grid,String> {
    let q=room()?;
    let shell=shape(q)?;
    return g.bakedBox(shell,r.point(-0.3f64,-1f64,-0.6f64),r.point(0.4f64,0.3f64,0.2f64),"wall");
}
fn painted()->Result<g.Grid,String> {
    let q=solid()?;
    let liquid=g.box(q,r.point(-0.7f64,-0.3f64,-1f64),r.point(0.85f64,-0.08f64,0.5f64),"lava")?;
    return g.ball(liquid,r.point(-0.75f64,0.1f64,0f64),0.54f64,"water");
}
fn signature(a:List<u32>)->u32 {
    var acc:u32=0;
    var j:u32=1;
    for v in a {acc=acc+v*j;j=j+1;}
    return acc;
}
fn heat(a:List<f64>)->f64 {
    var acc:f64=0f64;
    var j:f64=1f64;
    for v in a {acc=acc+v*j;j=j+1f64;}
    return acc;
}
fn correct(q:g.Grid)->Bool {
    return g.population(q,"air")==403 && g.population(q,"wall")==539 &&
        g.population(q,"wood")==31 && g.population(q,"stone")==21 &&
        g.population(q,"lava")==9 && g.population(q,"water")==37 &&
        signature(q.baked)==17045 && signature(q.material)==413041 &&
        heat(q.temp)==15929072.205429077f64;
}
fn test_baked_solid_and_liquids_do_not_overwrite_each_other()->Bool {
    return painted().fold(fn(q)=>correct(q),fn(e)=>false);
}
fn spring()->Result<g.Spec,String> {
    let a=painted()?;
    let b=g.emitter(a,g.source(a,"oil",r.point(1.01f64,0.8f64,0f64)))?;
    let c=g.heater(b,r.point(0.9f64,0.2f64,0f64),0.25f64,50f64);
    let d=g.sink(c,r.point(1.1f64,0f64,0f64));
    let config=g.Grid{..d,seed:379f64,tool:"ice",ramps:[g.Ramp{name:"wood",values:[0,2]}]};
    return g.spec(config,Some([1122867,3364215,16663467]),[],[]);
}
fn sourceDefaults(q:g.Grid)->Bool {
    return q.sources==[g.Source{material:"oil",at:r.point(1.01f64,0.8f64,0f64),radius:0.25f64,
        every:1,amount:1,temp:None,velocity:None}] &&
        q.sinks==[g.Sink{at:r.point(1.1f64,0f64,0f64),radius:0.5f64}] &&
        q.heaters==[g.Heater{at:r.point(0.9f64,0.2f64,0f64),radius:0.25f64,temp:50f64,rate:0.2f64}];
}
fn resolved(s:g.Spec)->Bool {
    return s.field.names==["air","wall","wood","stone","lava","water","oil","fire","smoke","steam",
        "ice","snow","acid","gravel","dust","ember","ash","basalt","blaze","fumes"] &&
        s.colors.at_or(2,[])==[3351057,11224062] && s.table.names==s.field.names &&
        s.field.seed==379f64 && s.field.tool=="ice" && sourceDefaults(s.field);
}
fn test_source_and_palette_follow_the_original_expansion_order()->Bool {
    return spring().fold(fn(s)=>resolved(s),fn(e)=>false);
}
fn unrecognised()->Result<g.Grid,String> {
    let q=room()?;
    return g.fill(q,fn(p)=>"bad");
}
fn test_invalid_geometry_and_materials_are_rejected_before_publication()->Bool {
    let bad=g.grid(r.zero(),r.point(999999f64,999999f64,500f64),0.1f64,None);
    return bad.fold(fn(q)=>false,fn(e)=>true) && unrecognised().fold(fn(q)=>false,fn(e)=>true);
}

fn fingerprint(s:st.State,m:u32,t:f64,color:u32,life:u32,stamp:u32,chunks:u32)->Bool {
    let delta=heat(s.cells.temp)-t;
    return signature(s.cells.material)==m && delta<0.00001f64 && delta > -0.00001f64 &&
        signature(s.cells.tone)==color && signature(s.cells.life)==life && signature(s.stamp)==stamp &&
        signature(s.cells.baked)==17045 && signature(s.chStamp)==chunks && length(s.cells.flying)==0;
}
fn first(s:g.Spec)->Bool {
    let live=st.create(s);
    let initial=st.snapshot(live);
    let step=st.snapshot(physics.step(st.restore(initial),physics.prepare(s)));
    return fingerprint(initial,413041,15929072.205429f64,68123035,0,0,0) &&
        fingerprint(step,394302,15776984.506062f64,68317168,0,21437,3) &&
        step.cells.steps==1 && step.awake==[8,8,8,8];
}
fn test_four_chunks_heat_move_and_wake_across_the_seam()->Bool {
    return spring().fold(fn(q)=>first(q),fn(e)=>false);
}
fn resumed(s:g.Spec)->Bool {
    let plan=physics.prepare(s);
    let three=st.snapshot(physics.advance(st.create(s),plan,3));
    let five=st.snapshot(physics.advance(st.restore(three),plan,2));
    return fingerprint(three,376737,15748188.067488f64,68219634,0,71836,18) &&
        fingerprint(five,378120,16099433.019651f64,68213450,317460,103100,47);
}
// The four-chunk, five-step trace exceeds the interpreter's per-test
// allowance. scripts/check.sh runs this same fixture with a larger budget.
fn resumed_fire_progression_keeps_the_temperature_and_life_draws()->Bool {
    return spring().fold(fn(q)=>resumed(q),fn(e)=>false);
}
