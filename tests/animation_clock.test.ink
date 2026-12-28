module Studio.AnimationClockTests;
import "../src/animation_clock.ink" as c;
import "../src/animation_layers.ink" as mixer;
import "../src/animation_timecode.ink" as tc;
import "../src/portgraph_timeline.ink" as g;
// p04-take-timecode + par-animate-clock compileClock, ee23e527.
fn reverseClock()->Result<c.Clock,String> {
    let s=c.Spec{phase:c.read(-0.2f64),cues:[c.cue(2f64,Some(1f64),None,true),
        c.cue(0.9f64,Some(0f64),None,false),c.cue(1.1f64,None,Some(0.3f64),false)]};
    return c.compileClock(s,c.read(2f64),c.read(4f64),c.read(0.5f64),c.read(1f64),"pingpong",true);
}
fn check(a:c.Clock)->Bool {
    let points=[0f64,0.9f64,1f64,1.1f64,2f64,2.3f64].map(fn(t)=>c.sample(a,c.read(t)));
    return points.map(fn(x)=>c.seconds(x.value))==[3.8f64,3.8f64,3.8f64,3.7f64,2f64,2.3f64] &&
        points.map(fn(x)=>x.direction)==[1f64,-1f64,-1f64,-1f64,1f64,1f64] &&
        points.map(fn(x)=>x.active)==[false,true,true,true,true,true] && points.map(fn(x)=>x.cut)==[0,0,0,2,3,3];
}
fn test_seek_pingpong()->Bool {return reverseClock().fold(fn(a)=>check(a),fn(e)=>false);}
fn test_exact_fit()->Bool {
    let a=mixer.Interval{first:0.1f64,last:0.3f64,start:0f64,stop:3f64,auto:true,speed:1f64,loop:true};
    let s=c.Spec{phase:c.read(0f64),cues:[]};
    let q=c.cue(0.1f64,Some(0f64),None,false);
    let duplicate=c.Spec{..s,cues:[q,q]};
    return c.fit(s,a).fold(fn(clock)=>tc.compare(c.sample(clock,c.read(3f64)).value,c.read(0.1f64))==0f64,fn(e)=>false) &&
        c.fit(duplicate,a).fold(fn(clock)=>false,fn(e)=>true);
}
fn test_exact_fraction_cuts()->Bool {
    let third=tc.div(c.read(1f64),c.read(3f64));
    let pause=c.cue(0f64,Some(0f64),None,true);
    let cue=setTime(pause,third);
    let spec=c.Spec{phase:c.read(0f64),cues:[cue]};
    let clock=c.compileClock(spec,c.read(0f64),c.read(1f64),c.read(0f64),c.read(2f64),"hold",false);
    return clock.fold(fn(a)=>c.sample(a,c.read(0.33f64)).cut==0 && c.sample(a,third).cut==1 &&
        tc.compare(c.sample(a,c.read(2f64)).value,third)==0f64,fn(e)=>false);
}
fn setTime(a:g.Cue,t:tc.Ratio)->g.Cue {return g.Cue{..a,at:t};}
