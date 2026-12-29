module Studio.MediaGraphClock;
import "portmedia_core.ink" as kernel;
import "animation_timecode.ink" as tc;
import "animation_clock.ink" as time;
import "media_graph_time.ink" as portable;

// par-audio-clock and par-audio.mediaTime. Absence matters: even a local
// origin of zero suppresses the inherited take, while channel selection
// and audio offset leave the take's exact boundaries in force.
record Rate {numerator:f64,denominator:Option<f64>,}
record Take {frame:u32,picture:tc.Ratio,}
record Context {time:f64,take:Option<Take>,}
record Options {
    time:Option<f64>,frame:Option<f64>,fps:Option<Rate>,origin:Option<f64>,take:Option<Take>,
}
record Frame {frame:f64,fps:f64,start:f64,end:f64,}
record Position {seconds:f64,exact:Option<tc.Ratio>,}

pub fn defaults()->Options {return Options{time:None,frame:None,fps:None,origin:None,take:None};}
pub fn rate(hz:f64)->Rate {return Rate{numerator:hz,denominator:None};}
pub fn ratio(p:f64,q:f64)->Rate {return Rate{numerator:p,denominator:Some(q)};}
pub fn at(index:f64,fps:Rate)->Options {return Options{..defaults(),frame:Some(index),fps:Some(fps)};}
pub fn seconds(value:f64)->Position {return Position{seconds:value,exact:None};}
pub fn timestamp(value:tc.Ratio)->Position {return Position{seconds:portable.seconds(value),exact:Some(value)};}
pub fn mediaTime(settings:Options,context:Context)->Options {
    let local=settings.time!=None || settings.frame!=None || settings.fps!=None || settings.origin!=None;
    let instant=if settings.time!=None {settings.time} else {Some(context.time)};
    let inherited=if local || settings.take!=None {settings.take} else {context.take};
    return Options{..settings,time:instant,take:inherited};
}
pub fn id(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>96 || s=="constructor" || s=="prototype" {return false;}
    var i:u32=0;
    var valid:Bool=true;
    while i<n && valid limit 96 {
        let c=string_byte_at(s,i).fold(fn(x)=>x,fn(u)=>0);
        valid=(c>=65 && c<=90) || (c>=97 && c<=122) ||
            (i>0 && ((c>=48 && c<=57) || c==95 || c==46 || c==58 || c==45));
        i=i+1;
    }
    return valid;
}
fn magnitude(n:tc.Integer)->Bool {
    let count=length(n.digits);
    if count==0 {return !n.negative;}
    return count<=32 && n.digits.at_or(count-1,0)!=0 && foldl(n.digits,true,fn(d)=>fn(ok)=>ok && d<10000);
}
pub fn validFraction(x:tc.Ratio)->Bool {
    return !x.d.negative && length(x.d.digits)>0 && magnitude(x.d) && magnitude(x.n);
}
pub fn validPosition(x:Position)->Bool {
    return x.seconds>=-1e9f64 && x.seconds<=1e9f64 &&
        x.exact.fold(fn(t)=>validFraction(t) && portable.seconds(t)==x.seconds,fn(u)=>true);
}
pub fn point(x:Position)->tc.Ratio {
    return x.exact.fold(fn(p)=>p,fn(u)=>portable.number(x.seconds));
}
pub fn takeBoundary(t:Take,end:Bool)->tc.Ratio {
    return tc.div(time.read(f64_from_u32(t.frame)+choose(end,1f64,0f64)),t.picture);
}
fn takeClock(t:Take)->Result<Frame,String> {
    if t.frame>1000000000 || !validFraction(t.picture) {return Err("Expected a valid take frame");}
    let hz=portable.seconds(t.picture);
    if hz<0.001f64 || hz>1000f64 {return Err("Invalid take frame rate");}
    let a=portable.seconds(takeBoundary(t,false));
    let b=portable.seconds(takeBoundary(t,true));
    if b>1e9f64 {return Err("Take exceeds its time budget");}
    return Ok(Frame{frame:f64_from_u32(t.frame),fps:hz,start:a,end:b});
}
pub fn fps(options:Options)->Rate {return options.fps.fold(fn(v)=>v,fn(u)=>rate(24f64));}
pub fn origin(options:Options)->f64 {return options.origin.fold(fn(v)=>v,fn(u)=>0f64);}
pub fn now(options:Options)->f64 {return options.time.fold(fn(v)=>v,fn(u)=>0f64);}
pub fn clock(settings:Options)->Result<Frame,String> {
    if settings.take!=None {return settings.take.fold(fn(t)=>takeClock(t),fn(u)=>Err("Expected a valid take frame"));}
    let r=fps(settings);
    let p=r.numerator;
    let q=r.denominator.fold(fn(v)=>v,fn(u)=>1f64);
    let atTime=now(settings);
    let start=origin(settings);
    if !kernel.valid_clock(atTime,start,p,q,r.denominator!=None) {return Err("Invalid media frame rate or clock");}
    let index=settings.frame.fold(fn(v)=>v,fn(u)=>0f64);
    let bounds=kernel.clock(atTime,start,p,q,index,settings.frame==None);
    if !(bounds.frame>=-1e9f64 && bounds.frame<=1e9f64 && floor(bounds.frame)==bounds.frame) {
        return Err("Invalid media frame index");
    }
    return Ok(Frame{frame:bounds.frame,fps:bounds.fps,start:bounds.start,end:bounds.end});
}
// The ordinary fast path is exact while the product fits a safe integer.
// Above that limit the original multiplies and floors signed integers.
fn boundary(r:Rate,base:f64,frame:f64,hz:f64)->f64 {
    let p=r.numerator;
    let q=r.denominator.fold(fn(v)=>v,fn(u)=>1f64);
    let product=frame*q*hz;
    let integral=tc.safe_index(base) && tc.safe_index(p);
    if integral && !tc.safe_index(product) {
        let exact=tc.mul(tc.mul(time.read(frame),time.read(q)),time.read(hz));
        return base+time.scalar(tc.round_down(tc.div(exact,time.read(p))));
    }
    return kernel.boundary(base,product,p,integral);
}
fn takeIndex(t:Take,end:Bool,offset:tc.Ratio,hz:tc.Ratio)->f64 {
    return time.scalar(tc.round_down(tc.mul(tc.sub(takeBoundary(t,end),offset),hz)));
}
record Span {timing:Frame,firstSample:f64,endSample:f64,sampleCount:f64,available:f64,sampleRate:u32,}
pub fn span(settings:Options,offset:Position,sampleRate:u32,total:u32)->Result<Span,String> {
    if !validPosition(offset) || (settings.take==None && offset.exact!=None) {return Err("Audio offset must be finite seconds");}
    let frame=clock(settings)?;
    let hz=f64_from_u32(sampleRate);
    let base=(origin(settings)-offset.seconds)*hz;
    let first=settings.take.fold(fn(t)=>takeIndex(t,false,point(offset),time.read(hz)),
        fn(u)=>boundary(fps(settings),base,frame.frame,hz));
    let end=settings.take.fold(fn(t)=>takeIndex(t,true,point(offset),time.read(hz)),
        fn(u)=>boundary(fps(settings),base,frame.frame+1f64,hz));
    if !tc.safe_index(first) || !tc.safe_index(end) {return Err("Audio clip is outside the sample coordinate range");}
    let bounds=kernel.span(first,end,f64_from_u32(total));
    return Ok(Span{timing:frame,firstSample:first,endSample:end,sampleCount:bounds.sampleCount,
        available:bounds.available,sampleRate:sampleRate});
}
