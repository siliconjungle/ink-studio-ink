module StudioMediaRecipe;
import "portmedia_patches.ink" as patch;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn idx(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn num(i:u32)->f64 {return f64_from_u32(i);}
fn indices(count:u32)->List<u32> {return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>i);}
fn sat(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn salt(units:List<f64>)->f64 {
    var hash:f64=2166136261f64;
    for x in units {hash=m.imul(n.bit_xor(hash,x),16777619f64);}
    return n.unsigned_right(hash,0f64);
}
record Timing {family:String,rate:f64,reference:f64,positions:List<f64>,gate:f64,}
record Hit {startSample:f64,frames:f64,attackFrames:List<f64>,fits:Bool,}
fn span(v:patch.Layer,frames:f64)->f64 {return n.round(frames*v.stop)-n.round(frames*v.start);}
fn hit(t:Timing,voices:List<patch.Layer>,duration:f64,scale:f64,ranges:Bool,i:u32)->Hit {
    let at=t.positions.at_or(i,0f64);
    let next=t.positions.at_or(i+1,1f64);
    let ref=patch.window(at,next,t.gate,n.round(t.rate*t.reference));
    let current=patch.window(at,next,t.gate,n.round(t.rate*duration));
    let frames=if ranges {current.minimum} else {current.frames};
    let cap=t.rate*(if t.family=="impact" {0.0018f64} else {0.006f64});
    var attacks:Buffer<f64>=Buffer.empty();
    var fits:Bool=true;
    for v in voices {
        let count=if ranges {floor(frames*v.stop-frames*v.start)} else {span(v,frames)};
        let attack=m.max(1f64,m.min(span(v,ref.frames)*0.085f64,cap)*scale);
        attacks=attacks.push(attack);
        fits=fits && attack<count-1f64;
    }
    return Hit{startSample:current.start,frames:frames,attackFrames:attacks.freeze(),fits:fits};
}
fn hits(t:Timing,duration:f64,scale:f64,ranges:Bool)->List<Hit> {
    let voices=patch.layers(t.family);
    return indices(length(t.positions)).map(fn(i)=>hit(t,voices,duration,scale,ranges,i));
}
pub fn fits(t:Timing,duration:f64,scale:f64,ranges:Bool)->Bool {
    var ok:Bool=true;
    for h in hits(t,duration,scale,ranges) {ok=ok && h.fits;}
    return ok;
}

// Ordered controls match the pinned mutation schema. A default range that
// cannot accommodate the longest attack is narrowed in three stages.
record Bounds {lo:f64,hi:f64,}
record Control {value:f64,pinned:Bool,custom:Bool,lo:f64,hi:f64,}
fn control(c:Control,limit:patch.Limit,authored:Bool)->Bounds {
    if c.pinned || (authored && !c.custom) {return Bounds{lo:c.value,hi:c.value};}
    if c.custom {return Bounds{lo:c.lo,hi:c.hi};}
    return Bounds{lo:m.max(limit.lo,c.value-limit.spread),hi:m.min(limit.hi,c.value+limit.spread)};
}
record Variation {bounds:List<Bounds>,valid:Bool,values:List<List<f64>>,}
fn draw(b:Bounds,key:List<f64>)->f64 {
    let random=(patch.noise(0f64,salt(key))+1f64)*0.5f64;
    return b.lo+(b.hi-b.lo)*random;
}
fn delta(t:Timing,duration:Bounds,attack:Bounds)->Bool {
    return fits(t,duration.lo,attack.hi,duration.lo!=duration.hi);
}
pub fn mutate(t:Timing,base:List<Control>,duration:f64,attack:f64,authored:Bool,keys:List<List<List<f64>>>)->Variation {
    let limits=patch.limits(duration);
    let empty=Bounds{lo:0f64,hi:0f64};
    let raw=base.map_indexed(fn(i)=>fn(x)=>control(x,limits.at_or(i,patch.Limit{lo:0f64,hi:0f64,spread:0f64}),authored));
    var d:Bounds=raw.at_or(6,empty);
    var a:Bounds=raw.at_or(2,empty);
    if !authored && !delta(t,d,a) {
        d=Bounds{lo:duration,hi:d.hi};
        if !delta(t,d,a) {a=Bounds{lo:a.lo,hi:attack};}
        if !delta(t,d,a) {d=Bounds{lo:duration,hi:duration};}
    }
    let duration_range=d;
    let attack_range=a;
    let bounds=raw.map_indexed(fn(i)=>fn(x)=>if i==6 {duration_range} else {if i==2 {attack_range} else {x}});
    let variants=keys.map(fn(row)=>bounds.map_indexed(fn(i)=>fn(b)=>draw(b,row.at_or(i,[]))));
    return Variation{bounds:bounds,valid:delta(t,d,a),values:variants};
}

record Shape {pitchSemitones:f64,sweep:f64,attack:f64,brightness:f64,noise:f64,decay:f64,}
record Step {at:f64,semitones:f64,}
record Motion {enabled:Bool,start:f64,stop:f64,curve:f64,steps:List<Step>,width:f64,}
record Synth {motion:Motion,color:String,level:f64,filter:String,fromHz:f64,toHz:f64,punch:f64,decayMs:f64,}
record Osc {tuning:f64,weights:List<f64>,pole:f64,}
fn max_ratio(p:Motion)->f64 {
    var largest:f64= -m.infinity();
    for step in p.steps {largest=m.max(largest,step.semitones);}
    return m.pow(2f64,(m.max(p.start,p.stop)+largest)/12f64);
}
fn ratio(p:Motion,u:f64)->f64 {
    var offset:f64=0f64;
    for step in p.steps {if step.at<=u {offset=step.semitones;}}
    let sweep=p.start+(p.stop-p.start)*m.pow(u,p.curve);
    return m.pow(2f64,(sweep+offset)/12f64);
}
fn oscillator(v:patch.Layer,rate:f64,key:f64,s:Shape,p:Motion)->Osc {
    if v.base==0f64 {
        return Osc{tuning:0f64,weights:[],pole:1f64-m.exp(-6.283185307179586f64*m.min(v.filter,0.42f64*rate)/rate)};
    }
    let tuning=m.pow(2f64,patch.noise(0f64,key)*0.075f64+s.pitchSemitones/12f64);
    let end=if s.sweep==1f64 {v.end} else {v.base*m.pow(v.end/v.base,s.sweep)};
    let peak=m.max(v.base,end);
    let top=m.min(peak*tuning*max_ratio(p),0.44f64*rate);
    let gains=if p.width==0f64 {v.partials.map_indexed(fn(i)=>fn(x)=>x*m.pow(s.brightness,num(i)))}
        else {indices(24).map(fn(i)=>patch.pulse(p.width,s.brightness,num(i)))};
    let weights=gains.map_indexed(fn(i)=>fn(x)=>if (if p.enabled {num(i+1)*top} else {num(i+1)*peak*tuning})<0.45f64*rate {x} else {0f64});
    return Osc{tuning:tuning,weights:weights,pole:0f64};
}
fn wave(weights:List<f64>,phase:f64,width:f64)->f64 {
    var value:f64=0f64;
    var harmonic:f64=1f64;
    for w in weights {
        if w!=0f64 {
            let x=if width==0f64 {m.sin(6.283185307179586f64*phase*harmonic)}
                else {m.cos(6.283185307179586f64*(phase-width/2f64)*harmonic)};
            value=value+w*x;
        }
        harmonic=harmonic+1f64;
    }
    return value;
}
fn envelope(v:patch.Layer,u:f64,decay:f64)->f64 {
    if !v.swell {return m.pow(1f64-u,v.decay*decay);}
    return (0.25f64+0.75f64*u)*m.pow(sat((1f64-u)*12f64),decay)*
        (0.72f64+0.28f64*m.cos(6.283185307179586f64*(2f64*u+7f64*(u*u))));
}
record LayerPlan {v:patch.Layer,rate:f64,key:f64,shape:Shape,motion:Motion,osc:Osc,gain:f64,attack:f64,start:u32,count:u32,}
record LayerState {samples:Buffer<f64>,prior:f64,}
fn layer_step(p:LayerPlan,i:u32,state:LayerState)->LayerState {
    let u=num(i)/m.max(1f64,num(p.count)-1f64);
    var value:f64=0f64;
    var prior:f64=state.prior;
    if p.v.base>0f64 {
        let hz=patch.hz(p.v.base,p.v.end,u,p.v.motion,p.shape.sweep,p.osc.tuning);
        let freq=if p.motion.enabled {m.min(0.44f64*p.rate,hz*ratio(p.motion,u))} else {hz};
        let cycle=prior+freq/p.rate;
        prior=cycle-floor(cycle);
        value=wave(p.osc.weights,prior,p.motion.width);
    } else {
        prior=prior+(patch.noise(num(i),p.key)-prior)*p.osc.pole;
        value=prior;
    }
    let x=p.gain*value*envelope(p.v,u,p.shape.decay)*sat(num(i)/p.attack);
    let out=m.fround(state.samples.at_or(p.start+i,0f64)+x);
    return LayerState{samples:state.samples.set(p.start+i,out),prior:prior};
}
fn layers(t:Timing,h:Hit,s:Shape,motion:Motion,keys:List<f64>)->List<f64> {
    var data:Buffer<f64>=buffer_fill(idx(h.frames),0f64);
    var i:u32=0;
    for v in patch.layers(t.family) {
        let key=keys.at_or(i,0f64);
        let gain=v.gain*(1f64+patch.noise(1f64,key)*0.11f64)*(if v.base==0f64 {s.noise} else {1f64});
        let p=LayerPlan{v:v,rate:t.rate,key:key,shape:s,motion:motion,osc:oscillator(v,t.rate,key,s,motion),
            gain:gain,attack:h.attackFrames.at_or(i,1f64),start:idx(n.round(h.frames*v.start)),count:idx(span(v,h.frames))};
        let state=repeat_until(p.count,LayerState{samples:data,prior:0f64},fn(x)=>false,fn(j)=>fn(x)=>layer_step(p,j,x));
        data=state.samples;
        i=i+1;
    }
    return data.freeze();
}


fn pole(hz:f64,rate:f64)->f64 {return 1f64-m.exp(-6.283185307179586f64*m.min(hz,0.49f64*rate)/rate);}
record Band {weight:f64,gain:f64,prior:f64,}
fn band(hz:f64,rate:f64)->Band {
    let weight=pole(hz,rate);
    return Band{weight:weight,gain:sqrt((2f64-weight)/weight),prior:0f64};
}
fn excite(b:Band,x:f64)->Band {
    return Band{weight:b.weight,gain:b.gain,prior:b.prior+(x-b.prior)*b.weight};
}
fn noise_bed(data:List<f64>,rate:f64,h:Hit,s:Shape,synth:Synth,key:f64)->List<f64> {
    if synth.level==0f64 {return data;}
    let frequencies:List<f64>=if synth.color=="pink" {[75f64,420f64,2200f64,11000f64]} else {[145f64]};
    var bands:List<Band>=frequencies.map(fn(hz)=>band(hz,rate));
    var output:Buffer<f64>=Buffer.empty();
    var i:f64=0f64;
    for sample in data {
        let white=patch.noise(i,key);
        var value:f64=white;
        if synth.color!="white" {
            bands=bands.map(fn(b)=>excite(b,white));
            value=foldl(bands,0f64,fn(b)=>fn(sum)=>sum+b.prior*b.gain)/num(length(bands));
        }
        let shaped=synth.level*s.noise*value*m.pow(1f64-i/(h.frames-1f64),1.4f64*s.decay);
        output=output.push(m.fround(sample+shaped*sat(i/h.attackFrames.at_or(0,1f64))));
        i=i+1f64;
    }
    return output.freeze();
}
fn finish(data:List<f64>,s:Synth,rate:f64)->List<f64> {
    if s.filter=="" && s.punch==0f64 {return data;}
    let last=num(length(data))-1f64;
    let release=m.max(1f64,m.min(0.002f64*rate,last*0.1f64));
    let duration=s.decayMs*rate/1000f64;
    var result:Buffer<f64>=Buffer.empty();
    var low:f64=0f64;
    var i:f64=0f64;
    for sample in data {
        var x:f64=sample;
        if s.filter!="" {
            let hz=s.fromHz*m.pow(s.toHz/s.fromHz,i/last);
            low=low+(x-low)*pole(hz,rate);
            x=m.fround((if s.filter=="lowpass" {low} else {x-low})*sat((last-i)/release));
        }
        if s.punch!=0f64 && i<ceil(duration) {
            let u=1f64-i/duration;
            x=m.fround(x*(1f64+s.punch*(u*u)));
        }
        result=result.push(x);
        i=i+1f64;
    }
    return result.freeze();
}
fn sequence(t:Timing,s:Shape,synth:Synth,plan:List<Hit>,count:u32,keys:List<f64>)->List<f64> {
    var result:Buffer<f64>=buffer_fill(count,0f64);
    for h in plan {
        let voices=layers(t,h,s,synth.motion,keys);
        let mixed=noise_bed(voices,t.rate,h,s,synth,keys.at_or(4,0f64));
        let samples=finish(mixed,synth,t.rate);
        var i:u32=idx(h.startSample);
        for x in samples {result=result.set(i,x);i=i+1;}
    }
    return result.freeze();
}
fn peak(data:List<f64>)->f64 {
    var maximum:f64=0f64;
    for x in data {maximum=m.max(maximum,m.abs(x));}
    return maximum;
}
fn normalized(data:List<f64>,target:f64)->List<f64> {
    let maximum=peak(data);
    let factor=if maximum>0f64 {target/maximum} else {1f64};
    return data.map(fn(x)=>m.fround(x*factor));
}
// The one-shot mixer graph has a single centered mono source with a
// constant capture clock. Fold its equal output channels into one buffer.
record Retro {rateHz:f64,bits:f64,interpolation:String,wet:f64,}
record Sample {point:f64,value:f64,}
fn capture(data:List<f64>,point:f64,scale:f64)->Sample {
    let i=idx(floor(point));
    let x=data.at_or(i,0f64);
    let y=x+(data.at_or(i+1,0f64)-x)*(point-floor(point));
    let value=if scale==0f64 {y} else {m.min(scale-1f64,m.max(-scale,n.round(y*scale)))/scale};
    return Sample{point:point,value:value};
}
record Playback {past:Sample,current:Sample,forward:Sample,future:Sample,}
fn shift(data:List<f64>,p:Playback,step:f64,scale:f64)->Playback {
    return Playback{past:p.current,current:p.forward,forward:p.future,future:capture(data,p.future.point+step,scale)};
}
fn interpolate(p:Playback,frame:f64,kind:String)->f64 {
    let u=m.max(0f64,(frame-p.current.point)/(p.forward.point-p.current.point));
    if kind=="hold" || u==0f64 {return p.current.value;}
    if kind=="linear" {return p.current.value+(p.forward.value-p.current.value)*u;}
    return patch.cubic(p.past.value,p.current.value,p.forward.value,p.future.value,u);
}
fn sampler(data:List<f64>,r:Retro,rate:f64)->List<f64> {
    let scale=if r.bits==0f64 {0f64} else {m.pow(2f64,r.bits-1f64)};
    let step=rate/r.rateHz;
    var p:Playback=Playback{past:Sample{point: -1f64,value:0f64},current:capture(data,0f64,scale),
        forward:capture(data,step,scale),future:capture(data,step+step,scale)};
    var i:f64=0f64;
    var out:Buffer<f64>=Buffer.empty();
    for dry in data {
        if i>=p.forward.point-1e-10f64 {p=shift(data,p,step,scale);}
        let x=interpolate(p,i,r.interpolation);
        out=out.push(if r.wet==1f64 {x} else {dry+(x-dry)*r.wet});
        i=i+1f64;
    }
    return out.freeze();
}
record Print {samples:List<f64>,headroom:f64,latencySamples:f64,}
fn retro(data:List<f64>,r:Retro,rate:f64)->Print {
    if r.wet==0f64 {return Print{samples:data,headroom:1f64,latencySamples:0f64};}
    let processed=sampler(data,r,rate);
    let headroom=1f64/m.max(1f64,peak(processed));
    let step=ceil(rate/r.rateHz);
    let latency=if r.rateHz==rate || r.interpolation=="hold" {0f64}
        else {if r.interpolation=="linear" {step+1f64} else {2f64*step+1f64}};
    return Print{samples:processed.map(fn(x)=>m.fround(x*headroom)),headroom:headroom,latencySamples:latency};
}
record Render {frames:f64,seconds:f64,peak:f64,rms:f64,hits:List<Hit>,output:Print,}
pub fn render(t:Timing,duration:f64,target:f64,s:Shape,synth:Synth,r:Retro,seeds:List<List<f64>>)->Render {
    let count=n.round(t.rate*duration);
    let plan=hits(t,duration,s.attack,false);
    let data=sequence(t,s,synth,plan,idx(count),seeds.map(fn(units)=>salt(units)));
    let result=retro(normalized(data,target),r,t.rate);
    let energy=foldl(result.samples,0f64,fn(x)=>fn(sum)=>sum+x*x);
    return Render{frames:count,seconds:count/t.rate,peak:if r.wet>0f64 {peak(result.samples)} else {m.fround(target)},
        rms:sqrt(energy/count),hits:plan,output:result};
}


record RenderSettings {sampleRate:f64,duration:f64,peak:f64,encoding:String,}
record Header {format:String,version:f64,id:String,family:String,seed:f64,render:RenderSettings,}
// The adapter rejects malformed explicit values, leaving zero and the empty
// string available for absent settings. These are outside the accepted domain.
pub fn header(family:String,key:String,seed:f64,rate:f64,duration:f64,peak:f64,encoding:String)->Header {
    let render=RenderSettings{sampleRate:if rate==0f64 {48000f64} else {rate},
        duration:if duration==0f64 {patch.duration(family)} else {duration},
        peak:if peak==0f64 {0.75f64} else {peak},encoding:if encoding=="" {"pcm24"} else {encoding}};
    return Header{format:"ink-studio/sound-recipe",version:1f64,id:if key=="" {family} else {key},
        family:family,seed:seed,render:render};
}
fn digit(i:u32)->String {
    return string_slice("0123456789",i,i+1).fold(fn(s)=>s,fn(unit)=>"");
}
pub fn variant_id(name:String,index:u32)->String {
    let prefix=if string_byte_len(name)>44 {string_slice(name,0,44).fold(fn(s)=>s,fn(unit)=>name)} else {name};
    let tens=idx(floor(num(index+1)/10f64));
    let digits=string_concat(digit(tens),digit(index+1-tens*10));
    return string_concat(prefix,string_concat("-v",digits));
}
