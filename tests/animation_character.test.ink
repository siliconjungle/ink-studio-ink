module StudioAnimationCharacterTests;
import "../src/animation_character.ink" as a;
import "../src/animation_pose.ink" as p;
import "../src/animation_clip.ink" as c;
import "../src/geometry_math.ink" as m;
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn eyes()->Result<Bool,String> {
    let start=a.actor(a.Definition{..a.defaults(),automatic:false},[])?;
    let focused=a.set(start,"focused")?;
    let first=a.step(focused,0.1f64,[]);
    let next=a.step(a.trigger(first),0.06f64,[]);
    return Ok(close(first.current.open,0.7344538005266368f64)&&close(first.current.tilt,-0.055904463047023845f64)&&
        close(next.current.blink,0.944606413994169f64)&&close(next.current.open,0.03743003576262726f64)&&
        close(next.current.gaze.at_or(0,0f64),0.01748129346489024f64)&&a.set(next,"unknown")==Err("Unknown or duplicate facial expression"));
}
fn test_face()->Bool {return eyes()==Ok(true);}
fn test_talk()->Bool {
    let spans=[a.Pair{x:0f64,y:1f64}];
    return close(a.talk(0.1f64,spans,0f64),0.6922257822102214f64)&&a.talk(1f64,spans,5.5f64)==0f64;
}
fn test_pulse()->Bool {
    let field=a.Field{..a.field([0f64,0f64],8f64,2f64),pulse:true,radial:true,speed:4f64};
    let at=[2f64,0f64];
    let late=a.response([field],at,0.7f64,0.1f64,0.8f64);
    return a.force([a.Field{..field,enabled:false}],at,0.5f64)==[0f64,0f64]&&a.force([field],at,0.49f64)==[0f64,0f64]&&a.force([field],at,0.5f64)==[1.125f64,0f64]&&close(late.at_or(0,0f64),0.4649953223531079f64);
}
fn test_driver()->Bool {
    let driver=c.Driver{part:0,channel:"rot",axis:2,absolute:true,from:0f64,to:60f64,linear:false};
    let leg=c.Value{part:0,channel:"rot",v:[0f64,0f64,-15f64]};
    let layer=c.Layer{..c.layer([]),start:0.1f64,stop:Some(0.9f64),fade:0.2f64};
    return c.influence(c.Layer{..layer,enabled:false},0.2f64,1f64)==0f64&&c.influence(layer,0.2f64,1f64)==0.5f64&&
        c.driver(driver,[leg])==0.15625f64&&p.influence(0.1f64,0.9f64,1f64,0.2f64,0.2f64,0.6f64)==0.3f64;
}
fn test_face_control()->Bool {
    let eye=a.Eye{open:0.5f64,tilt:0.1f64,gaze:[0.3f64,0f64]};
    let face=a.Face{open:0.4f64,expressionOpen:0.8f64,blink:0.5f64,tilt:0.1f64,gaze:[0.1f64,0f64]};
    let none=a.Override{change:false,value:0f64};
    let cue=a.Event{start:0f64,end:1f64,release:0.4f64,open:a.Override{change:true,value:0.9f64},tilt:none,blink:none,gaze:[]};
    let high=a.Control{part:1,idRank:0,priority:2f64,event:cue,clipOpen:false,clipTilt:false,clipGaze:false};
    let rows=[high,a.lockFace(1,1,0.5f64,1f64)];
    let mixed=a.faceControl(eye,face,rows,1,0.8f64);
    return close(mixed.open,0.7f64)&&mixed.tilt==0.1f64&&mixed.gaze==[0f64,0f64]&&
        a.faceControl(eye,face,rows,1,1f64).open==0.5f64&&a.faceControl(eye,face,rows,2,0.8f64).open==0.2f64;
}
