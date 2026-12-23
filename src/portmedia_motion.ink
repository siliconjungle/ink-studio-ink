module StudioMediaMotion;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
fn rounded(x:f64)->f64 {return core.decimal(x,1e8f64);}
record Pitch {sample:f64,midi:f64,}
record Feature {track:List<Pitch>,start:f64,end:f64,}
fn close(a:Pitch,b:Pitch,rate:f64)->Bool {return m.abs(a.midi-b.midi)<4f64 && m.abs(a.sample-b.sample)<=rate*0.053f64;}
pub fn stable(track:List<Pitch>,rate:f64)->List<u32> {
    var selected:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in track {
        if (i>0 && close(row,track.at_or(i-1,row),rate)) || (i+1<length(track) && close(row,track.at_or(i+1,row),rate)) {
            selected=selected.push(i);
        }
        i=i+1;
    }
    return selected.freeze();
}
pub fn motion(values:List<f64>,strength:f64)->List<f64> {
    return values.map(fn(x)=>rounded(m.max(-48f64,m.min(48f64,x*strength))));
}
pub fn attack(samples:f64,rate:f64)->List<f64> {
    let time=samples/rate;
    return [time-m.min(time*0.5f64,0.014f64),time];
}
record Fade {at:f64,body:f64,tail:f64,}
record Handoff {rows:List<Fade>,center:f64,level:f64,amount:f64,tail:f64,sustain:f64,}
pub fn handoff(first:f64,last:f64,tail:f64,phase:f64,width:f64,wire:Bool,db:f64,duration:f64)->Handoff {
    let center=if phase>0f64 {phase} else {m.max(0.48f64,m.min(0.79f64,(tail-first)/(last-first)))};
    let gain=if db<0f64 {db} else {if wire {-23f64} else {-16f64}};
    var out:Buffer<Fade>=Buffer.empty();
    out=out.push(Fade{at:0f64,body:1f64,tail:0f64});
    for index in core.indices(9) {
        let i=f64_from_u32(index);
        out=out.push(Fade{at:rounded(center-width*0.5f64+width*i/8f64),body:rounded(m.sin(1.5707963267948966f64*(8f64-i)/8f64)),tail:rounded(m.sin(1.5707963267948966f64*i/8f64))});
    }
    out=out.push(Fade{at:1f64,body:0f64,tail:1f64});
    return Handoff{rows:out.freeze(),center:rounded(center),level:gain,amount:core.gain(gain),tail:m.max(0.61f64,duration),sustain:if wire {0.43f64} else {0.65f64}};
}
pub fn span(profile:Feature)->f64 {
    let count=length(profile.track);
    if count<3 {return -1f64;}
    let trim=core.idx(floor(f64_from_u32(count)*0.08f64));
    let keys=profile.track.map(fn(row)=>f64_bits(row.midi)).sort();
    return rounded((f64_from_bits(keys.at_or(count-1-trim,0))-f64_from_bits(keys.at_or(trim,0)))*100f64);
}
fn progress(profile:Feature,fraction:f64)->f64 {
    let size=profile.end-profile.start;
    let at=profile.start+size*fraction;
    var best:f64=size*0.09f64;
    var midi:f64=-1f64;
    for point in profile.track {
        let distance=m.abs(point.sample-at);
        if distance<best {best=distance; midi=point.midi;}
    }
    return midi;
}
pub fn error_cents(a:Feature,b:Feature)->f64 {
    var count:f64=0f64;
    var sum:f64=0f64;
    var first:f64=0f64;
    var second:f64=0f64;
    for i in core.indices(13) {
        let fraction=f64_from_u32(i+1)/14f64;
        let x=progress(a,fraction);
        let y=progress(b,fraction);
        if x>=0f64 && y>=0f64 {
            if count==0f64 {first=x; second=y;}
            let d=x-first-(y-second);
            sum=sum+d*d;
            count=count+1f64;
        }
    }
    return if count<4f64 {-1f64} else {rounded(100f64*sqrt(sum/count))};
}
