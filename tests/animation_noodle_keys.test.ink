module Test.AnimationNoodleKeys;
import "../src/animation_noodle_keys.ink" as k;
import "../src/animation_noodle.ink" as n;
import "../src/rig.ink" as r;

// ki-deform.js (ee23e527e767bd90a47edc8a817c6774dbfd7a83), with
// kh-animate easing and out-of-order playback on the same three controls.
fn sample(time:f64)->Result<k.Clip,String> {
    let c=k.create(r.zero(),r.point(0f64,2f64,0f64),None,3,16,true,k.empty())?;
    let b=k.Values{points:[r.identity().x,r.point(2f64,1f64,0.4f64),r.point(0.5f64,2f64,1f64)],
        widths:[1.5f64,1.2f64,0.4f64],twists:[10f64,30f64,90f64],turn:10f64,stretch:1.2f64,thickness:1.4f64};
    let keys=[k.Key{time:0f64,value:c.pose,ease:"in-quad"},k.Key{time:1f64,value:b,ease:"step"},
        k.Key{time:2f64,value:c.pose,ease:""}];
    let v=k.noodleAt(c,keys,time,k.Playback{duration:0f64,looping:true,lag:0.3f64,spring:0.65f64})?;
    return k.setPose(c,v);
}
fn near(a:f64,b:f64)->Bool {return a-b<1e-11f64 && b-a<1e-11f64;}
fn check(c:k.Clip,twist:f64,span:f64,point:r.Point)->Bool {
    return near(c.pose.twists.at_or(2,0f64),twist) && near(c.curve.path.span,span) &&
        r.magnitude(r.sub(n.point(c.curve,r.point(0.1f64,1.45f64,-0.3f64)),point))<1e-11f64;
}
fn test_spring()->Bool {
    return sample(0.78f64).fold(fn(c)=>check(c,29.462737499999996f64,2.373266901480379f64,
        r.point(0.5720544503307229f64,1.7218823584023186f64,-0.02386087499680123f64)),fn(e)=>false);
}
fn test_reverse_wrap_and_step()->Bool {
    return sample(-0.1f64).fold(fn(c)=>check(c,90f64,3.4435967272770815f64,
        r.point(1.2587057055451507f64,1.8340227705881469f64,0.6623174546720627f64)),fn(e)=>false) &&
        sample(1.03f64).fold(fn(c)=>check(c,62.391487499999975f64,3.1345223973779857f64,
        r.point(1.0171962958771519f64,1.8400780048021368f64,0.3958022070510555f64)),fn(e)=>false);
}
fn edit(c:k.Clip)->Bool {
    let patch=k.Patch{..k.empty(),turn:Some(0f64),stretch:Some(0f64)};
    return k.set(c,patch).fold(fn(v)=>v.curve.path==c.curve.path && v.pose.turn==0f64 && v.pose.stretch==0f64 &&
        v.pose.points==c.pose.points && v.pose.twists==c.pose.twists,fn(e)=>false);
}
fn test_partial_controls()->Bool {return sample(0.78f64).fold(fn(c)=>edit(c),fn(e)=>false);}
