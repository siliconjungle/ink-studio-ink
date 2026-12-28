module Studio.AnimationActionClipTests;

import "../src/animation_clip.ink" as c;
import "../src/animation_acts.ink" as a;
import "../src/animation_timing.ink" as t;
import "../src/animation_presentation.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// Pinned KIT.acts.clip and KIT.anim.clip.sample, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-11f64;}
fn body()->c.Options {return c.Options{..c.defaults(),unit:0.0125f64,gain:0.68f64,dur:0.73f64};}
fn test_player_clip()->Bool {
    // Same part/unit/gain/dur path as physics/character.js play().
    let v=c.sample(c.action("attack",body()),0.24f64);
    let pos=c.get(v,0,"pos",[]);
    let flip=c.Options{..c.defaults(),direction:-1f64,keep:false,along:r.point(0f64,0f64,1f64)};
    let w=c.sample(c.action("attack",flip),0.186f64);
    return near(pos.at_or(0,0f64),0.3390423409903507f64) && near(pos.at_or(1,0f64),0.021869240282957336f64) &&
        near(c.get(v,0,"stretch",[]).at_or(0,0f64),0.9366515904476171f64) &&
        near(c.get(v,0,"rot",[]).at_or(2,0f64),-4.749539222636587f64) &&
        c.get(w,0,"scale",[])==[1.12f64,0.91f64,1.12f64] && c.get(w,0,"stretch",[])==[] &&
        near(c.get(w,0,"pos",[]).at_or(2,0f64),-0.15555555555555556f64) &&
        near(c.get(w,0,"rot",[]).at_or(0,0f64),-5f64);
}
fn authored()->c.Clip {
    let pos=c.Track{part:0,channel:"pos",keys:[t.key(0f64,[0f64,1f64,2f64]),t.key(0.4f64,[4f64,3f64,2f64])]};
    let rot=c.Track{part:1,channel:"rot",keys:[t.key(0f64,[1f64,2f64,3f64])]};
    let still=p.Interval{start:0.08f64,end:0.18f64,rate:0f64};
    let slow=p.Interval{start:0.15f64,end:0.29f64,rate:0.5f64};
    let options=c.Extras{..c.extras(),more:[pos,rot],cues:[c.Cue{at:0.14f64,id:"blade"}],
        intervals:[still,slow],parents:[c.Parent{part:1,parent:0}],
        tools:[c.preset(1,None,"subtle"),c.preset(2,None,"loose")]};
    return c.actionWith("attack",body(),options);
}
fn test_override_parent_and_time()->Bool {
    let clip=authored();
    let hit=c.play(clip,0.24f64,0.4f64);
    let prior=c.play(clip,0f64,0.24f64);
    return length(clip.tracks)==4 && length(clip.follow)==1 && !clip.loop &&
        near(prior.time,0.11f64) && prior.passed==[] && near(hit.time,0.245f64) && hit.passed==["blade"] &&
        near(c.get(prior.values,1,"rot",[]).at_or(2,0f64),3.766548010517306f64) &&
        near(c.get(hit.values,1,"rot",[]).at_or(2,0f64),3.485669206687061f64) &&
        near(c.get(hit.values,0,"pos",[]).at_or(0,0f64),2.6636093749999996f64) &&
        c.get(c.sampleAt(clip,0.4f64,false,true),0,"pos",[])==[4f64,3f64,2f64];
}
fn test_grouped_impact()->Bool {
    let clip=authored();
    return a.clock("fight",0f64).fold(fn(clock)=>stopped(clock,clip),fn(e)=>false);
}
fn stopped(clock:a.Clock,clip:c.Clip)->Bool {
    let contact=a.advance(clock,1f64);
    let frozen=a.advance(contact.clock,0.03f64);
    let age=a.phase(contact.clock)*clip.duration;
    let held=a.phase(frozen.clock)*clip.duration;
    return contact.events==["effort","contact"] && frozen.events==[] && c.sample(clip,age)==c.sample(clip,held) &&
        a.poseAt(a.sequence("attack"),a.phase(frozen.clock))==Ok("attack");
}
fn test_existing_pose()->Bool {
    let tool=c.preset(1,Some(0),"natural");
    let clip=c.actionWith("hurt",c.defaults(),c.Extras{..c.extras(),tools:[tool]});
    let prior=[c.Value{part:0,channel:"pos",v:[8f64,8f64,8f64]},c.Value{part:0,channel:"open",v:[0.5f64]},
        c.Value{part:1,channel:"rot",v:[1f64,2f64,3f64]}];
    let mixed=c.sampleInto(clip,0.14f64,prior,false,false);
    let plain=c.sampleInto(clip,0.14f64,prior,false,true);
    return c.get(mixed,0,"open",[])==[0.5f64] && c.get(plain,1,"rot",[])==[1f64,2f64,3f64] &&
        near(c.get(mixed,0,"pos",[]).at_or(0,0f64),-0.12665235149165363f64) &&
        near(c.get(mixed,1,"rot",[]).at_or(2,0f64),-1.509846397862936f64);
}
