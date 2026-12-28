module Studio.AnimationGaitTests;
import "../src/animation_gait.ink" as gait;
import "../src/animation_matching.ink" as mm;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;
import "../src/animation_skeleton.ink" as rig;

// Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83 examples/motion-matching/scene.js
fn options()->gait.Options {
    let feet=[gait.Home{x:-0.225f64,z:0.018f64,group:0},gait.Home{x:0.225f64,z:0.018f64,group:1}];
    return gait.Options{feet:feet,time:0.29f64,reach:0.235f64,lift:0.245f64,lead:0.59f64};
}
fn near(a:r.Point,b:r.Point)->Bool {return r.magnitude(r.sub(a,b))<1e-10f64;}
fn tick(a:gait.Plan,s:gait.State,z:f64,dt:f64,right:Bool)->gait.State {
    let base=gait.body(r.point(0f64,1f64,z),0f64,0f64,1.8f64);
    let b=if right {gait.intent(base,mm.V{x:1.8f64,z:0f64},None)} else {base};
    return gait.steer(a,s,b,dt,fn(v)=>0f64).fold(fn(q)=>q,fn(e)=>gait.reset());
}
fn redirect(a:gait.Plan)->Bool {
    let start=tick(a,gait.reset(),0f64,0f64,false);
    let out=tick(a,start,0.32f64,0.09f64,false);
    let turned=tick(a,out,0.4f64,0f64,true);
    let over=tick(a,turned,0.4f64,0.09f64,true);
    let down=tick(a,over,0.4f64,0.22f64,true);
    return a.index.size==3456 && length(out.events)==1 && length(turned.events)==0 &&
        near(turned.velocity,r.point(0f64,2.1947712436782556f64,5.092371150928699f64)) &&
        out.selection.fold(fn(q)=>q.match.phase==0f64 && q.match.foot==0 && m.abs(q.match.score-1.061845051306473f64)<1e-10f64,fn(unit)=>false) &&
        turned.selection.fold(fn(q)=>q.reason=="steer" && m.abs(q.match.score-0.8814787411578f64)<1e-10f64,fn(unit)=>false) &&
        near(over.feet.at_or(0,gait.blank()).p,r.point(0.10052235215386865f64,0.2771708017039904f64,0.608780818620833f64)) &&
        down.steps==1 && down.active==0 && length(down.events.filter(fn(e)=>e.planted))==1 &&
        near(down.feet.at_or(0,gait.blank()).p,r.point(0.5404846611496031f64,0f64,0.7250594415725863f64));
}
fn test_retarget_preserves_velocity_and_emits_one_landing()->Bool {
    return gait.bind(options(),gait.settings()).fold(fn(a)=>redirect(a),fn(e)=>false);
}
fn test_aliases_and_invalid_speeds_are_rejected()->Bool {
    let c=gait.settings();
    let angles=gait.Settings{..c,headings:[0f64,-180f64,180f64]};
    let speeds=gait.Settings{..c,speeds:[0f64,0.5f64,0.5f64]};
    return gait.bind(options(),angles).fold(fn(a)=>false,fn(e)=>true) &&
        gait.bind(options(),speeds).fold(fn(a)=>false,fn(e)=>true);
}
// demos/labscenes.js beetle, four hips rotating about the slab.
fn foot(x:f64,z:f64,id:u32)->gait.Home {return gait.Home{x:x*2.3f64,z:z*1.5f64,group:id};}
fn beetle(t:f64)->gait.Body {
    let a=t*0.2f64;
    let p=r.point(m.cos(a)*5.1f64,0.95f64+0.03f64*m.sin(t*9f64),-m.sin(a)*5.1f64);
    return gait.body(p,a+r.pi(),-m.sin(a)*1.02f64,-m.cos(a)*1.02f64);
}
fn walk()->gait.Options {
    return gait.Options{feet:[foot(0.42f64,0.5f64,0),foot(-0.42f64,0.5f64,1),foot(0.42f64,-0.5f64,1),foot(-0.42f64,-0.5f64,0)],
        time:0.16f64,reach:0.34f64,lift:0.3f64,lead:0.6f64};
}
fn stride(n:u32)->gait.State {
    return repeat_until(n,gait.reset(),fn(s)=>false,fn(i)=>fn(s)=>
        gait.update(s,walk(),beetle(f64_from_u32(i+1)*0.05f64),0.05f64,fn(p)=>0.5f64));
}
fn test_beetle_diagonal_support_order_and_lift()->Bool {
    let up=stride(7);
    let down=stride(10);
    let other=stride(11);
    return up.events.map(fn(e)=>e.foot.index)==[1,3] && length(down.events.filter(fn(e)=>e.planted))==2 &&
        other.events.map(fn(e)=>e.foot.index)==[0,2] && other.steps==4 && m.abs(other.height-0.5f64)<1e-10f64 &&
        near(other.feet.at_or(0,gait.blank()).p,r.point(4.096541460011469f64,0.7494408836907636f64,-0.9461245763074889f64));
}
fn beetlePose(s:rig.Skeleton)->Bool {
    let b=beetle(0.5f64);
    let axes=m.rot(r.identity().y,b.yaw);
    let hip=r.add(b.p,r.apply(axes,r.point(0.42f64,-0.1f64,0.5f64)));
    let pole=r.apply(axes,r.point(0.5f64,1f64,0f64));
    let end=stride(10).feet.at_or(0,gait.blank()).p;
    let leg=rig.leg(2,1,r.point(5.52f64,0.85f64,0.5f64),r.point(5.97f64,1.27f64,0.5f64),
        r.point(6.27f64,0.52f64,0.5f64),hip,end,0.62f64,0.72f64,pole);
    let base=rig.stage([6.27,0.52,0.5,0.7,2.0,1.0,3.0,55.0,4.0,2.0,6.0,77.0,8.0,9.0,10.0,11.0],[]);
    let expected:List<f32>=[4.1246590614,0.4127013385,-0.7823198438,0.7,2.8858537674,1.7513539791,3.3204612732,
        55.0,3.1587677002,1.0104681253,5.9553785324,77.0,8.0,9.0,10.0,11.0];
    return near(leg.knee,r.point(4.1396978223971415f64,1.2160949410350113f64,-0.8649791999819678f64)) &&
        rig.apply(rig.setMany(s,[leg.upper,leg.lower]),base,base,[],[]).fold(fn(a)=>a.stage.data==expected,fn(e)=>false);
}
fn test_beetle_foot_to_leg_to_live_splat()->Bool {
    return rig.bind(1,[rig.range("leg0b",0,1),rig.range("leg0a",0,0)]).fold(fn(s)=>beetlePose(s),fn(e)=>false);
}

// A high measured foot could make a swing sample cheaper. The JS index
// restricts phase zero to starts, even on steps over uneven terrain.
fn planted(a:gait.Plan)->Bool {
    let z=mm.V{x:0f64,z:0f64};
    let query=mm.Query{phase:0f64,velocity:z,goal:z,heading:0f64,eligible:[0],
        feet:[r.point(-0.225f64,0.9f64,0.018f64),r.point(0.225f64,0f64,0.018f64)]};
    let result=mm.search(a.rig,a.index,query);
    return result.phase==0f64 && m.abs(result.score-5.500226346763241f64)<1e-11f64;
}
fn test_first_step_excludes_swing_entries()->Bool {
    return gait.bind(options(),gait.settings()).fold(fn(a)=>planted(a),fn(e)=>false);
}
fn bank(v:mm.V)->f64 {return if v.z<0.1f64 {0f64} else {0.37f64};}
fn highStep(s:gait.State,z:f64,dt:f64)->gait.State {
    let o=gait.Options{..options(),lead:0f64,feet:options().feet.map(fn(h)=>gait.Home{..h,group:0})};
    return gait.update(s,o,gait.body(r.point(0f64,0f64,z),0f64,0f64,1f64),dt,fn(v)=>bank(v));
}
fn test_zero_lead_on_a_raised_bank_and_single_group_exclusion()->Bool {
    let start=highStep(gait.reset(),0f64,0f64);
    let half=highStep(start,0.3f64,0.145f64);
    let down=highStep(half,0.3f64,0.145f64);
    let restart=highStep(down,0.3f64,0f64);
    let sole=half.feet.at_or(0,gait.blank());
    return near(sole.p,r.point(-0.225f64,0.43f64,0.313f64)) && m.abs(half.height-0.0925f64)<1e-12f64 &&
        half.steps==1 && down.steps==1 && restart.steps==2 && restart.events.map(fn(e)=>e.foot.index)==[0];
}
