module StudioMusicPolyphony;
import "portmusic_oscillators.ink" as osc;
import "portmusic_cycle.ink" as cycle;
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
fn clamp(x:f64)->f64 {return if x<=0f64 {0f64} else {if x>1f64 {1f64} else {x}};}
fn limit(x:f64)->f64 {return if x<(-1f64) {-1f64} else {if x>1f64 {1f64} else {x}};}
fn cut(width:f64)->f64 {return clamp((0.5f64-width)*12f64);}
fn wave(v:Voice,p:f64,w:f64)->f64 {
    if v.shape=="saw" {return synth.saw(p,v.duty)-osc.blep(p,w);}
    if v.shape=="pulse" {
        let q=p-v.duty;
        return synth.pulse(p,v.duty)+(osc.blep(p,w)-osc.blep(q-floor(q),w));
    }
    if v.shape=="triangle" {
        if w<=0.08f64 {return synth.triangle(p,v.duty);}
        let blend=clamp((w-0.08f64)*7f64);
        return synth.triangle(p,v.duty)*(1f64-blend)-m.cos(p*6.283185307179586f64)*blend;
    }
    return if v.shape=="sine" {cycle.cycle(p)} else {number.divide(0f64,0f64)};
}
fn tone(v:Voice,p:f64,w:f64)->f64 {
    let gain=cut(w);
    if !number.truthy(gain) {return 0f64;}
    var value:f64=limit(wave(v,p,w))*gain;
    for h in v.harmonics {
        value=value+cycle.cycle(p*h.order)*h.level*cut(h.order*w);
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
        let muted=f.frequency<=0f64 || f.level<=0f64;
        let sample=if muted {0f64} else {if v.kind=="tone" {tone(v,f.phase,f.frequency/rate)} else {
            percussion(v.kind,f.time-f.onset,number.uint32(first+f64_from_u32(i)),key)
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
fn percussion(kind:String,time:f64,index:u32,key:u32)->f64 {
    return osc.strike(kind,time,noise(index,key),noise(index-1,key));
}
fn track_peak(x:f64,y:f64)->f64 {
    let a=if x<0f64 {-x} else {x};
    return if a>y || is_nan(a) {a} else {y};
}
pub fn peak(samples:List<f64>,prior:f64)->f64 {
    return foldl(samples,prior,fn(x)=>fn(y)=>track_peak(x,y));
}

// Each column holds one voice in callback order. Read the columns by frame
// so the intermediate Float32 mix stays in two registers across voices.
record Column {voice:Voice,frames:List<f64>,}
record Channel {voice:Voice,frames:List<f64>,left:f64,right:f64,}
fn channel(col:Column,headroom:f64)->Channel {
    let g=osc.stereo(headroom,col.voice.gain,col.voice.pan);
    return Channel{voice:col.voice,frames:col.frames,left:g.left,right:g.right};
}
fn signal(c:Channel,at:u32,rate:f64,hz:f64,level:f64)->f64 {
    let fade=c.frames.at_or(at+3,0f64)*c.frames.at_or(at+4,0f64);
    return tone(c.voice,c.frames.at_or(at+2,0f64),hz/rate)*fade*level;
}
fn single(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
record Output {samples:List<f64>,peak:f64,}
pub fn batch(columns:List<Column>,count:u32,rate:f64,headroom:f64)->Output {
    let bank=columns.map(fn(c)=>channel(c,headroom));
    var samples:Buffer<f64>=Buffer.empty();
    var maximum:f64=0f64;
    var at:u32=0;
    for frame in buffer_fill(count,0).freeze() {
        var left:f64=0f64;
        var right:f64=0f64;
        for c in bank {
            let hz=c.frames.at_or(at,0f64);
            let level=c.frames.at_or(at+1,0f64);
            if !(hz<=0f64 || level<=0f64) {
                let sound=signal(c,at,rate,hz,level);
                left=single(left+sound*c.left);
                right=single(right+sound*c.right);
            }
        }
        samples=samples.push(left).push(right);
        maximum=track_peak(right,track_peak(left,maximum));
        at=at+5;
    }
    return Output{samples:samples.freeze(),peak:maximum};
}
