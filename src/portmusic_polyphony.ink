module StudioMusicPolyphony;
import "portmusic_oscillators.ink" as osc;
import "portmusic_synth.ink" as synth;
import "portmusic_clock.ink" as clock;
import "js_math.ink" as m;
import "js_number.ink" as number;

pub fn valid_ratio(n:f64,d:f64)->Bool {return clock.valid_ratio(n,d);}
record Harmonic {order:f64,level:f64,}
record Voice {gain:f64,pan:f64,harmonics:List<Harmonic>,kind:String,shape:String,duty:f64,}
record Plan {count:f64,stop:f64,headroom:f64,allowed:Bool,}
pub fn plan(voices:List<Voice>,first:f64,last:f64,end:f64,rate:f64,gain:f64,stems:Bool)->Plan {
    let count=last-first;
    var work:f64=0f64;
    var total:f64=0f64;
    for v in voices {
        work=work+1f64+f64_from_u32(length(v.harmonics));
        let partials=foldl(v.harmonics,0f64,fn(h)=>fn(s)=>s+h.level);
        total=total+v.gain*(1f64+partials);
    }
    let channels=if stems {f64_from_u32(length(voices))+1f64} else {1f64};
    return Plan{count:count,stop:m.min(last,number.negate(floor(number.negate(end*rate)))),headroom:gain/m.max(1f64,total),
        allowed:first>=0f64 && count>=1f64 && count*2f64*channels<=32000000f64 && count*work<=100000000f64};
}
pub fn salt(units:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(units,seed,fn(c)=>fn(s)=>(s^c)*16777619);
}
fn noise(i:u32,key:u32)->f64 {
    let x=i^key;
    let y=(x^wrapping_shr(x,16))*569420461;
    let z=(y^wrapping_shr(y,15))*1935289751;
    return f64_from_u32(z^wrapping_shr(z,15))/2147483648f64-1f64;
}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn cut(width:f64)->f64 {return clamp((0.5f64-width)*12f64);}
fn wave(v:Voice,p:f64,w:f64)->f64 {
    if v.shape=="saw" {return synth.saw(p,v.duty)-osc.blep(p,w);}
    if v.shape=="pulse" {
        let q=p-v.duty;
        return synth.pulse(p,v.duty)+(osc.blep(p,w)-osc.blep(q-floor(q),w));
    }
    if v.shape=="triangle" {
        let blend=clamp((w-0.08f64)*7f64);
        return synth.triangle(p,v.duty)*(1f64-blend)-m.cos(p*6.283185307179586f64)*blend;
    }
    return if v.shape=="sine" {synth.sine(p,v.duty)} else {number.divide(0f64,0f64)};
}
fn tone(v:Voice,p:f64,w:f64)->f64 {
    let gain=cut(w);
    if !number.truthy(gain) {return 0f64;}
    var value:f64=m.max(-1f64,m.min(1f64,wave(v,p,w)))*gain;
    for h in v.harmonics {
        value=value+synth.sine(p*h.order,0f64)*h.level*cut(h.order*w);
    }
    return value;
}
record Frame {time:f64,onset:f64,phase:f64,frequency:f64,fade:f64,hit:f64,level:f64,}
record Mix {dry:List<f64>,wet:List<f64>,}
pub fn times(first:f64,n:u32,rate:f64)->List<f64> {
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(x)=>(first+f64_from_u32(i))/rate);
}
pub fn mix(v:Voice,key:u32,first:f64,rate:f64,headroom:f64,frames:List<Frame>,prior:List<f64>)->Mix {
    let g=osc.stereo(headroom,v.gain,v.pan);
    var dry:Buffer<f64>=Buffer.empty();
    var wet:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for f in frames {
        let index=number.uint32(first+f64_from_u32(i));
        let muted=f.frequency<=0f64 || f.level<=0f64;
        let sample=if muted {0f64} else {if v.kind=="tone" {tone(v,f.phase,f.frequency/rate)} else {
            osc.strike(v.kind,f.time-f.onset,noise(index,key),noise(index-1,key))
        }};
        let sound=sample*(f.fade*f.hit)*f.level;
        let l=if muted {0f64} else {sound*g.left};
        let r=if muted {0f64} else {sound*g.right};
        dry=dry.push(l).push(r);
        wet=wet.push(prior.at_or(i*2,0f64)+l).push(prior.at_or(i*2+1,0f64)+r);
        i=i+1;
    }
    return Mix{dry:dry.freeze(),wet:wet.freeze()};
}
pub fn peak(samples:List<f64>,prior:f64)->f64 {
    return foldl(samples,prior,fn(x)=>fn(y)=>m.max(m.abs(x),y));
}
