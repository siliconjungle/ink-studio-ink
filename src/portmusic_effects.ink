module StudioMusicEffects;
import "js_math.ink" as m;
import "js_number.ink" as number;

fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
record Tap {samples:u32,gain:f64,cross:Bool,}
record Room {taps:List<Tap>,smooth:f64,size:u32,}
record State {index:u32,history:u32,left:f64,right:f64,}
record Pair {left:f64,right:f64,}
record Read {a:u32,b:u32,gain:f64,}
fn tap(t:f64,i:u32,rate:f64,decay:f64,gain:f64)->Tap {
    let weight=if rem_or(i,3,0)==1 {-0.31f64} else {0.28f64};
    return Tap{samples:index(m.max(1f64,number.round(t*rate))),
        gain:gain*m.exp(-3f64*t/decay)*weight,cross:rem_or(i,2,0)==0};
}
pub fn room(size:f64,decay:f64,gain:f64,damping:f64,rate:f64)->Room {
    let times=[0.019f64,0.029f64,0.043f64,0.057f64,0.073f64,0.097f64,0.117f64,0.149f64,
        0.183f64,0.211f64,0.254f64,0.287f64,0.331f64,0.383f64,0.449f64];
    let taps=times.map_indexed(fn(i)=>fn(t)=>tap(t*size,i,rate,decay,gain));
    var longest:u32=0;
    for row in taps {if row.samples>longest {longest=row.samples;}}
    return Room{taps:taps,smooth:0.06f64+0.39f64*(1f64-damping),size:longest+1};
}
fn address(t:Tap,i:u32,size:u32)->Read {
    let at=2*rem_or(i+size-t.samples,size,0);
    return Read{a:if t.cross {at+1} else {at},b:if t.cross {at} else {at+1},gain:t.gain};
}
// Return only active stereo addresses. The caller owns the Float32 ring.
pub fn reads(config:Room,s:State,cut:Bool)->List<Read> {
    if cut {return [];}
    let active=config.taps.filter(fn(t)=>t.samples<=s.history);
    return active.map(fn(t)=>address(t,s.index,config.size));
}
record Return {left:f64,right:f64,gain:f64,}
pub fn room_step(config:Room,s:State,cut:Bool,values:List<Return>)->State {
    let left=if cut {0f64} else {s.left};
    let right=if cut {0f64} else {s.right};
    var l:f64=0f64;
    var r:f64=0f64;
    for v in values {l=l+v.left*v.gain;r=r+v.right*v.gain;}
    let history=if cut {0} else {if s.history>=config.size {config.size} else {s.history+1}};
    return State{index:rem_or(s.index+1,config.size,0),history:history,
        left:left+(l-left)*config.smooth,right:right+(r-right)*config.smooth};
}

record Echo {rate:f64,frames:f64,pole:f64,delay:f64,wow:f64,flutter:f64,}
record EchoState {write:f64,l:f64,r:f64,}
record Position {a:f64,b:f64,t:f64,}
record Stereo {l:Position,r:Position,}
record Update {state:EchoState,left:f64,right:f64,}
fn tau()->f64 {return 6.283185307179586f64;}
pub fn echo(rate:f64,delay:f64,damping:f64,wow:f64,flutter:f64)->Echo {
    let frames=4f64-floor(number.negate(rate*(delay+0.01f64)));
    let pole=1f64-m.exp(-6.283185307179586f64*(1250f64+7100f64*(1f64-damping))/rate);
    return Echo{rate:rate,frames:frames,pole:pole,delay:rate*delay,wow:rate*0.004f64*wow,flutter:rate*0.0008f64*flutter};
}
fn position(write:f64,frames:f64,age:f64)->Position {
    let at=write+frames-age;
    let i=floor(at);
    return Position{a:number.remainder(i,frames),b:number.remainder(i+1f64,frames),t:at-i};
}
pub fn locations(e:Echo,write:f64,frame:f64,width:f64)->Stereo {
    let time=frame/e.rate;
    let drift=e.wow*m.sin(tau()*time*0.48f64)+e.flutter*m.sin(tau()*time*5.8f64);
    return Stereo{l:position(write,e.frames,e.delay+drift),
        r:position(write,e.frames,e.delay+drift*0.81f64+width*e.rate*0.003f64)};
}
record Input {a:f64,b:f64,t:f64,signal:f64,}
fn wet(input:Input,old:f64,pole:f64)->f64 {
    let x=input.a+(input.b-input.a)*input.t;
    return old+(x-old)*pole;
}
pub fn echo_step(e:Echo,s:EchoState,left:Input,right:Input,send:f64,width:f64,feedback:f64)->Update {
    let l=wet(left,s.l,e.pole);
    let r=wet(right,s.r,e.pole);
    let cross=width*0.45f64;
    let state=EchoState{write:number.remainder(s.write+1f64,e.frames),l:l,r:r};
    return Update{state:state,left:m.tanh(left.signal*send+(l+(r-l)*cross)*feedback),
        right:m.tanh(right.signal*send+(r+(l-r)*cross)*feedback)};
}

// Forward-only cue cursors also determine pre-roll and filter resets.
record Window {start:f64,end:f64,}
record Cursor {slot:u32,active:Bool,warm:Bool,}
pub fn cursor(start:f64,end:f64,slot:u32,t:f64,mixer:Bool)->Cursor {
    let advance=if mixer {end<=t+1e-9f64} else {t>=end-1e-8f64};
    let active=if mixer {start<=t+1e-9f64} else {t>=start-1e-8f64};
    return Cursor{slot:if advance {slot+1} else {slot},active:active,warm:!(t<start-0.35f64)};
}
record Coeff {a1:f64,a2:f64,a3:f64,m1:f64,}
pub fn tune(rate:f64,hz:f64,q:f64,gain:f64)->Coeff {
    let g=m.tan(3.141592653589793f64*m.min(rate*0.48f64,hz)/rate);
    let a=m.pow(10f64,gain/2f64/20f64);
    let k=1f64/q/a;
    let a1=1f64/(1f64+g*(g+k));
    let a2=g*a1;
    return Coeff{a1:a1,a2:a2,a3:g*a2,m1:k*(a*a-1f64)};
}
record Band {one:f64,two:f64,out:f64,}
pub fn band(x:f64,one:f64,two:f64,c:Coeff,wet:f64,fade:Bool)->Band {
    let v3=x-two;
    let v1=c.a1*one+c.a2*v3;
    let v2=two+c.a2*one+c.a3*v3;
    let output=x+c.m1*v1+0f64*v2;
    return Band{one:2f64*v1-one,two:2f64*v2-two,out:if fade {x+(output-x)*wet} else {output}};
}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn fade(t:f64,a:f64,b:f64,span:f64)->f64 {return clamp(m.min(t-a,b-t)/span);}

record Bounds {lo:u32,hi:u32,}
fn locate(rows:List<Window>,beat:f64,b:Bounds)->Bounds {
    let mid=wrapping_shr(b.lo+b.hi,1);
    let row=rows.at_or(mid,Window{start:0f64,end:0f64});
    return if row.start<=beat+1e-9f64 {Bounds{lo:mid+1,hi:b.hi}} else {Bounds{lo:b.lo,hi:mid}};
}
record Gesture {slot:u32,phase:f64,}
pub fn gesture(rows:List<Window>,beat:f64)->Gesture {
    let i=repeat_until(32,Bounds{lo:0,hi:length(rows)},fn(b)=>b.lo>=b.hi,
        fn(k)=>fn(b)=>locate(rows,beat,b)).lo;
    if i==0 {return Gesture{slot:0,phase:0f64};}
    let row=rows.at_or(i-1,Window{start:0f64,end:0f64});
    return Gesture{slot:if beat<row.end-1e-9f64 {i} else {0},phase:clamp((beat-row.start)/(row.end-row.start))};
}
pub fn step(times:List<f64>,x:f64)->u32 {
    let start:u32=1;
    let stop=repeat_until(length(times),start,fn(i)=>i>=length(times) || !(times.at_or(i,0f64)<=x),fn(k)=>fn(i)=>i+1);
    return stop-1;
}
record Knot {t:f64,value:f64,}
fn target(points:List<Knot>,x:f64)->f64 {
    let i=step(points.map(fn(k)=>k.t),x);
    let a=points.at_or(i,Knot{t:0f64,value:0f64});
    let b=points.at_or(i+1,a);
    return if i+1>=length(points) || x<=a.t {a.value} else {a.value+(b.value-a.value)*(x-a.t)/(b.t-a.t)};
}
pub fn perform(points:List<Knot>,x:f64,amount:f64,base:f64,delay:Bool)->f64 {
    let value=target(points,x);
    if delay {return m.max(-0.125f64,m.min(0.125f64,base+value*amount));}
    return base+(value-base)*amount;
}
pub fn smoothing(rate:f64)->f64 {return 1f64-m.exp(-1f64/(rate*0.007f64));}
record Lane {base:f64,old:f64,points:List<Knot>,}
fn smooth(lane:Lane,time:f64,amount:f64,k:f64)->f64 {
    let x=if length(lane.points)==0 {lane.base} else {perform(lane.points,time,amount,lane.base,false)};
    return lane.old+(x-lane.old)*k;
}
pub fn automate(lanes:List<Lane>,time:f64,amount:f64,k:f64)->List<f64> {
    return lanes.map(fn(lane)=>smooth(lane,time,amount,k));
}
