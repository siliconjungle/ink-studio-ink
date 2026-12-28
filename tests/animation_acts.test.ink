module Studio.AnimationActsTests;

import "../src/animation_acts.ink" as a;
import "../src/geometry_math.ink" as m;

// kj-acts.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-11f64;}
fn pose(kind:String,at:f64)->String {
    return a.poseAt(a.sequence(kind),at).fold(fn(name)=>name,fn(e)=>"");
}
fn test_pose_sequences()->Bool {
    let keys=[a.hold(0.1f64,"a"),a.hold(0.1f64,"b"),a.hold(0.5f64,"c"),a.hold(0.2f64,"d")];
    return a.poseAt(keys,0.25f64)==Ok("b") && a.poseAt(keys,-1f64)==Ok("a") &&
        a.poseAt([],0f64).fold(fn(name)=>false,fn(e)=>true) &&
        pose("attack",0.27f64)=="reach" && pose("attack",0.43f64)=="attack" &&
        pose("windup",0.43f64)=="windup" && pose("hurt",0.43f64)=="hurt" &&
        pose("defeat",0.43f64)=="recoil" && pose("dodge",0.43f64)=="windup" &&
        pose("victory",0.43f64)=="victory" && pose("defeat",3f64)=="defeat";
}
fn chop()->Result<Bool,String> {
    let c=a.clock("chop",0.37f64)?;
    let effort=a.advance(c,0.05f64);
    let impact=a.advance(effort.clock,1f64);
    let held=a.advance(impact.clock,0.02f64);
    let resume=a.advance(held.clock,0.05f64);
    let done=a.advance(resume.clock,2f64);
    let again=a.advance(done.clock,1f64);
    return Ok(effort.events==["effort"] && near(a.phase(effort.clock),0.39f64) &&
        impact.events==["contact"] && near(impact.clock.state.time,1.2875f64) &&
        held.events==[] && near(a.phase(held.clock),0.515f64) && near(held.clock.state.hold,0.025f64) &&
        resume.events==[] && near(a.phase(resume.clock),0.525f64) &&
        done.events==["finish"] && again.events==[] && again.clock==done.clock && a.phase(again.clock)==1f64);
}
fn test_clock_stop_and_resume()->Bool {return chop().fold(fn(ok)=>ok,fn(e)=>false);}
fn preset(kind:String,duration:f64,contact:f64)->Bool {
    return a.clock(kind,0f64).fold(fn(c)=>c.duration==duration && a.advance(c,-1f64).clock==c &&
        a.advance(c,9f64).events==["effort","contact"] && near(a.phase(a.advance(c,9f64).clock),contact),fn(e)=>false);
}
fn test_clock_catalog()->Bool {
    return preset("",3.4f64,0.515f64) && preset("shoot",2.4f64,0.58f64) && preset("till",2.4f64,0.52f64) &&
        preset("harvest",2.6f64,0.55f64) && preset("fight",1.7f64,0.515f64) && preset("mine",2.7f64,0.515f64) &&
        a.clock("unknown",0f64).fold(fn(c)=>false,fn(e)=>e=="unknown action unknown") &&
        a.clock("work",0.515f64).fold(fn(c)=>a.advance(c,5f64).events==["finish"],fn(e)=>false);
}
fn test_tool_and_stride()->Bool {
    let mine=a.swingFollow(0.59f64,"mine");
    let left=a.gait(-1.8f64,0f64);
    let right=a.gait(-1.8f64,1f64);
    return near(mine.headY,4.039673615841603f64) && near(mine.headX,-1.5537206214775399f64) &&
        near(mine.angle,-0.013983485593297857f64) && a.swingFollow(0.552f64,"mine").headY==0f64 &&
        near(a.swingFollow(0.6f64,"").headY,4.555271855842977f64) &&
        near(a.swingFollow(0.6f64,"fight").headY,2.5053995207136377f64) &&
        near(a.swingFollow(0.6f64,"chop").headY,3.7353229217912407f64) &&
        near(a.swingFollow(0.59f64,"delay").headY,0.08357945412086078f64) &&
        near(a.swingFollow(0.59f64,"decay").headY,167.15890824172158f64) &&
        a.swingFollow(0.6f64,"till").headY==0f64 && left.planted && !right.planted &&
        near(left.stride,-0.7625753658378156f64) && near(right.lift,0.009944091453291006f64);
}
