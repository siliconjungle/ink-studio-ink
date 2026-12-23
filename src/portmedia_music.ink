module StudioMediaMusic;
import "js_math.ink" as m;
import "portmedia_raised.ink" as raised;

fn wrap(n:f64)->f64 {return n-12f64*floor(n/12f64);}
fn index(n:f64)->u32 {return u32_from_f64(n).fold(fn(v)=>v,fn(unit)=>0);}
fn indices(n:u32)->List<u32> {
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
pub fn midi(semitone:f64,octave:f64)->f64 {return (octave+1f64)*12f64+semitone;}
record Route {distance:f64,steps:f64,path:List<u32>,}
pub fn fifths(a:f64,b:f64)->Route {
    let start=wrap(a*7f64);
    let clockwise=wrap(wrap(b*7f64)-start);
    let steps=if clockwise>6f64 {clockwise-12f64} else {clockwise};
    let distance=m.abs(steps);
    let path=indices(index(distance)+1).map(fn(i)=>index(wrap((start+f64_from_u32(i)*m.sign(steps))*7f64)));
    return Route{distance:distance,steps:steps,path:path};
}
pub fn valid_mode(steps:List<f64>)->Bool {
    var prev:f64= -1f64;
    var valid:Bool=length(steps)>0 && length(steps)<=12 && steps.at_or(0,1f64)==0f64;
    for step in steps {
        valid=valid && step>prev && step<12f64 && floor(step)==step;
        prev=step;
    }
    return valid;
}
pub fn scale(base:f64,steps:List<f64>)->List<f64> {
    return steps.map(fn(step)=>base+step);
}
fn degree_at(base:f64,steps:List<f64>,slot:f64)->f64 {
    let n=f64_from_u32(length(steps));
    let octave=floor(slot/n);
    return base+steps.at_or(index(slot-octave*n),0f64)+12f64*octave;
}
record Chord {root:f64,notes:List<f64>,intervals:List<f64>,}
pub fn chord(base:f64,steps:List<f64>,degree:f64,size:u32,inversion:u32)->Chord {
    let notes=indices(size).map(fn(i)=>degree_at(base,steps,degree-1f64+2f64*f64_from_u32(i)));
    let root=notes.at_or(0,0f64);
    var rotated:Buffer<f64>=Buffer.empty();
    var last:f64=0f64;
    for i in indices(size) {
        let slot=i+inversion;
        let note=notes.at_or(if slot<size {slot} else {slot-size},0f64);
        let lift=m.max(1f64,floor((last-note)/12f64)+1f64)*12f64;
        last=if slot<size {note} else {note+lift};
        rotated=rotated.push(last);
    }
    return Chord{root:root,notes:rotated.freeze(),intervals:notes.map(fn(n)=>n-root)};
}
fn pick(value:f64,lower:f64,upper:f64,rounding:String)->f64 {
    if rounding=="ceil" {return upper;}
    return if rounding=="floor" || value-lower<=upper-value {lower} else {upper};
}
pub fn map_scale(value:f64,steps:List<f64>,rounding:String)->f64 {
    let t=m.min(12f64,m.max(0f64,value*12f64));
    if t==12f64 {return 1f64;}
    var low:f64=0f64;
    var high:f64=12f64;
    for v in steps {
        if v<=t {low=v;}
        if v>=t {high=m.min(high,v);}
    }
    return pick(t,low,high,rounding)/12f64;
}
pub fn quantize(value:f64,base:f64,steps:List<f64>,rounding:String)->f64 {
    let octave=floor((value-base)/12f64);
    var low:f64= -1f64;
    var high:f64=128f64;
    for step in steps {
        for j in 0..3 {
            let note=base+step+12f64*(octave+f64_from_u32(j)-1f64);
            if note>=0f64 && note<=value {low=m.max(low,note);}
            if note<=127f64 && note>=value {high=m.min(high,note);}
        }
    }
    if low<0f64 {return high;}
    if high>127f64 {return low;}
    return pick(value,low,high,rounding);
}
record Interval {ratio:f64,numerator:f64,denominator:f64,cents:f64,aligned:Bool,period:f64,partialBeat:f64,}
pub fn interval(a:f64,b:f64,maxTerm:u32)->Interval {
    let lower=m.min(a,b);
    let upper=m.max(a,b);
    let ratio=upper/lower;
    var error:f64=m.infinity();
    var numerator:f64=1f64;
    var denominator:f64=1f64;
    var cents:f64=0f64;
    for i in indices(maxTerm) {
        let d=f64_from_u32(i+1);
        let term=raised.candidate(ratio,d,f64_from_u32(maxTerm));
        if term.magnitude<error-1e-10f64 {
            numerator=term.n;
            denominator=d;
            cents=term.difference;
            error=term.magnitude;
        }
    }
    return Interval{ratio:ratio,numerator:numerator,denominator:denominator,cents:cents,aligned:error<1e-7f64,
        period:denominator/lower,partialBeat:m.abs(upper*denominator-lower*numerator)};
}
record Partial {hz:f64,amp:f64,}
record Sum {energy:f64,weighted:f64,}
fn between(a:List<Partial>,b:List<Partial>,peak:f64,start:Sum)->Sum {
    var energy:f64=start.energy;
    var weighted:f64=start.weighted;
    for x in a {
        for y in b {
            let pair=raised.pair(x.hz,x.amp,y.hz,y.amp,peak);
            energy=energy+pair.weight;
            weighted=weighted+pair.weighted;
        }
    }
    return Sum{energy:energy,weighted:weighted};
}
pub fn roughness(spectra:List<List<Partial>>)->f64 {
    let peak=raised.peak();
    var sum:Sum=Sum{energy:0f64,weighted:0f64};
    let rows=indices(length(spectra));
    for i in rows {
        for j in rows {
            if j>i {sum=between(spectra.at_or(i,[]),spectra.at_or(j,[]),peak,sum);}
        }
    }
    return if sum.energy==0f64 {0f64} else {m.min(1f64,sum.weighted/sum.energy)};
}
