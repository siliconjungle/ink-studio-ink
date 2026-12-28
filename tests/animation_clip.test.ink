module Studio.AnimationClipTests;
import "../src/animation_clip.ink" as clip;
import "../src/animation_timing.ink" as timing;
import "../src/animation_presentation.ink" as presentation;
import "../src/geometry_math.ink" as m;
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn attack()->clip.Clip {
    return clip.Clip{..clip.action("attack",clip.defaults()),cues:[clip.Cue{at:0.05f64,id:"start"},clip.Cue{at:0.3f64,id:"impact"}]};
}
fn test_action_and_blend()->Bool {
    let a=attack();
    let b=clip.spin(0,2f64,0.09f64);
    let v=clip.sample(a,0.21f64);
    let w=clip.blend(v,clip.sample(b,0.4f64),0.4f64);
    return near(clip.get(v,0,"pos",[]).at_or(0,0f64),0.14726475122393115f64) &&
        near(clip.get(v,0,"rot",[]).at_or(2,0f64),-4.573615777230745f64) &&
        near(clip.get(w,0,"stretch",[]).at_or(0,0f64),0.9478958929178698f64) &&
        near(clip.get(w,0,"rot",[]).at_or(2,0f64),30.85583053366155f64) &&
        clip.get(clip.sample(b,-0.25f64),0,"rot",[])==[331f64,630f64,327f64];
}
fn test_cues()->Bool {
    let a=attack();
    return clip.passed(a,0f64,0.33f64)==["start","impact"] && clip.ghosts(a,0.21f64,0f64)==[0.186f64,0.2666f64];
}
fn followClip()->clip.Clip {
    let a=timing.Key{..timing.key(0f64,[0f64,0f64,0f64]),curve:"linear"};
    let b=timing.key(1f64,[0f64,0f64,90f64]);
    let tr=clip.Track{part:0,channel:"rot",keys:[a,b]};
    let f=clip.Follow{part:1,source:0,lagFrames:2f64,strength:0.5f64,limit:45f64,weight:1f64};
    let c=clip.Clip{..clip.clip("turn",1f64,true,[tr]),fps:20f64,follow:[f],events:[clip.Cue{at:0.2f64,id:"foot"}]};
    return clip.retime(c,[presentation.Interval{start:0.25f64,end:0.4f64,rate:0f64}]);
}
fn test_follow_retiming_and_events()->Bool {
    let c=followClip();
    let a=clip.sample(c,0.5f64);
    let b=clip.sampleAt(c,0.5f64,true,false);
    let more=[clip.Value{part:1,channel:"rot",v:[2f64,1f64,8f64]},clip.Value{part:1,channel:"stretch",v:[0.7f64]}];
    let v=clip.add(a,more,0.25f64);
    let window=clip.eventsBetween(c,0f64,2.3f64,1f64);
    return near(clip.get(a,0,"rot",[]).at_or(2,0f64),31.5f64) && clip.get(b,0,"rot",[])==[0f64,0f64,45f64] &&
        clip.get(v,1,"rot",[])==[0.5f64,0.25f64,-2.5f64] && clip.get(v,1,"stretch",[])==[0.925f64] &&
        clip.get(clip.sample(c,0.05f64),1,"rot",[])==[0f64,0f64,22.5f64] &&
        window.events.map(fn(e)=>e.cycle)==[0f64,1f64,2f64];
}

fn test_drivers_read_same_snapshot()->Bool {
    let base=followClip();
    let a=clip.layer([clip.Value{part:0,channel:"rot",v:[0f64,0f64,10f64]}]);
    let b=clip.Layer{..clip.layer([]),source:Some(clip.source(clip.action("attack",clip.Options{..clip.defaults(),part:1}),[1])),
        weight:[timing.key(0f64,[0.5f64])]};
    let driver=clip.Driver{part:0,channel:"rot",axis:2,from:0f64,to:80f64,absolute:false,linear:true};
    let turn=clip.Layer{..clip.layer([clip.Value{part:0,channel:"rot",v:[0f64,0f64,-8f64]}]),driver:Some(driver)};
    let stretch=clip.Layer{..clip.layer([clip.Value{part:0,channel:"stretch",v:[1.8f64]}]),driver:Some(driver)};
    let c=clip.Clip{..clip.clip("turn",1f64,false,base.tracks),layers:[a,b,turn,stretch]};
    let v=clip.sample(c,0.25f64);
    return clip.get(v,0,"rot",[])==[0f64,0f64,29.25f64] && clip.get(v,0,"stretch",[])==[1.325f64] &&
        near(clip.get(v,1,"pos",[]).at_or(0,0f64),0.06046795490537585f64);
}
fn test_blend_destination()->Bool {
    let a=clip.Value{part:0,channel:"rot",v:[0f64,170f64,0f64]};
    let b=clip.Value{..a,v:[0f64,-170f64,0f64]};
    let scale=clip.Value{part:0,channel:"scale",v:[3f64]};
    let hat=clip.Value{part:1,channel:"show",v:[1f64]};
    let out=clip.blendInto([a],[b,scale],0.5f64,[hat,clip.Value{..hat,part:0}]);
    return length(out)==3&&clip.get(out,1,"show",[])==[1f64]&&clip.get(out,0,"scale",[])==[2f64]&&clip.get(out,0,"rot",[])==[0f64,0f64,0f64];
}
fn test_legacy_event_order()->Bool {
    let cues=[clip.Cue{at:0.2f64,id:"left"},clip.Cue{at:0.9f64,id:"right"}];
    let v=clip.Clip{..clip.clip("step",1f64,true,[]),cues:cues,events:[clip.Cue{at:0.2f64,id:"mark"}]};
    let window=clip.eventsBetween(v,0.8f64,1.3f64,1f64);
    return window.events.map(fn(row)=>row.index)==[1,0,2]&&window.events.map(fn(row)=>row.time)==[0.9f64,1.2f64,1.2f64]&&
        window.events.map(fn(row)=>row.cycle)==[0f64,1f64,1f64];
}
