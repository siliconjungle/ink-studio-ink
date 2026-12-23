module StudioLensPacing;
import "rig.ink" as r;
import "js_math.ink" as m;

record Window {elapsed:f64,frames:f64,late:f64,missed:f64,drift:f64,}
record Screen {fast:f64,fastSince:f64,high:Bool,lastFast:f64,}
record Quality {level:u32,warm:f64,steady:f64,retry:f64,lastRaise:f64,}
record State {last:f64,playing:Bool,screen:Screen,quality:Quality,window:Window,}
fn empty()->Window {return Window {elapsed:0f64,frames:0f64,late:0f64,missed:0f64,drift:0f64};}
pub fn initial()->State {
    let past= -f64_from_bits(9218868437227405312);
    let screen=Screen {fast:0f64,fastSince:past,high:false,lastFast:past};
    let quality=Quality {level:0,warm:860f64,steady:0f64,retry:0f64,lastRaise:past};
    return State {last:0f64,playing:false,screen:screen,quality:quality,window:empty()};
}
fn refresh(s:Screen,now:f64,dt:f64,period:f64)->Screen {
    if dt<period+0.31f64 {
        let restart= !s.high && now-s.fastSince>440f64;
        let fast=if s.high {s.fast} else {if restart {1f64} else {s.fast+1f64}};
        return Screen {fast:fast,fastSince:if restart {now} else {s.fastSince},high:s.high || fast>=9f64,lastFast:now};
    }
    let reset=s.high && now-s.lastFast>440f64;
    let fast=if !s.high && dt<1.5f64*period {r.max(0f64,s.fast-1f64)} else {s.fast};
    return Screen {fast:if reset {0f64} else {fast},fastSince:s.fastSince,high:s.high && !reset,lastFast:s.lastFast};
}
fn add(w:Window,dt:f64,high:Bool,period:f64)->Window {
    let late=if high {period+0.38f64} else {21f64};
    return Window {elapsed:w.elapsed+dt,frames:w.frames+1f64,
        late:w.late+(if dt>late {1f64} else {0f64}),missed:w.missed+(if dt>=1.5f64*period {1f64} else {0f64}),
        drift:w.drift+(m.min(2f64*period,dt)-period)};
}
fn keep(q:Quality,warm:f64,steady:f64)->Quality {
    return Quality {level:q.level,warm:warm,steady:steady,retry:q.retry,lastRaise:q.lastRaise};
}
fn adjust(q:Quality,w:Window,high:Bool,now:f64,since:f64,slow:f64,count:u32)->Quality {
    let ms=w.elapsed/w.frames;
    let overloaded=if high {since<80f64 && slow>=3f64 && slow*21f64>=w.frames} else {ms>20.8f64 && slow*5f64>=w.frames};
    if overloaded && q.level+1<count {
        return Quality {level:q.level+1,warm:if high {230f64} else {450f64},steady:0f64,
            retry:if now-q.lastRaise<5000f64 {now+30000f64} else {q.retry},lastRaise:q.lastRaise};
    }
    if q.level>0 && ms<(if high {8.52f64} else {17.55f64}) && slow*(if high {40f64} else {18f64})<w.frames && now>=q.retry {
        let steady=q.steady+w.elapsed;
        if steady>=7500f64 {return Quality {level:q.level-1,warm:450f64,steady:0f64,retry:q.retry,lastRaise:now};}
        return keep(q,q.warm,steady);
    }
    return keep(q,q.warm,0f64);
}
pub fn sample(state:State,now:f64,playing:Bool,count:u32)->State {
    let dt=if state.playing {now-state.last} else {0f64};
    let q=state.quality;
    let s=state.screen;
    if !playing || dt<=0f64 || dt>200f64 {
        let reset=Screen {fast:0f64,fastSince:s.fastSince,high:s.high,lastFast:s.lastFast};
        return State {last:now,playing:playing,screen:reset,quality:keep(q,q.warm,0f64),window:empty()};
    }
    let period=1000f64/120f64;
    let screen=refresh(s,now,dt,period);
    let prior=if screen.high!=s.high {empty()} else {state.window};
    if q.warm>0f64 {return State {last:now,playing:true,screen:screen,quality:keep(q,q.warm-dt,q.steady),window:prior};}
    let w=add(prior,dt,screen.high,period);
    let since=now-screen.lastFast;
    let slow=if screen.high && w.drift<2f64*period {w.missed} else {w.late};
    let burst=screen.high && w.elapsed>=290f64 && slow>=6f64 && slow*5f64>=w.frames && since<60f64;
    if !burst && (w.elapsed<(if screen.high {580f64} else {1250f64}) || w.frames<10f64) {
        return State {last:now,playing:true,screen:screen,quality:q,window:w};
    }
    return State {last:now,playing:true,screen:screen,quality:adjust(q,w,screen.high,now,since,slow,count),window:empty()};
}
record Mask {kind:String,field:String,space:String,interpolation:String,}
pub fn mask()->Mask {return Mask {kind:"query",field:"spatial-grade",space:"world",interpolation:"linear"};}
