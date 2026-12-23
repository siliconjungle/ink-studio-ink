module StudioMusicSubtractive;
import "portmusic_oscillators.ink" as r;
import "portmusic_synth.ink" as synth;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn band(step:f64)->r.Shape_band_0 {return r.band(step);}
pub fn sines()->List<f64> {
    return buffer_fill(4096,0).freeze().map_indexed(fn(i)=>fn(x)=>m.sin(6.283185307179586f64*f64_from_u32(i)/4096f64));
}
pub fn table(count:u32,sine:List<f64>)->List<f64> {
    let taper=3.141592653589793f64/(f64_from_u32(count)+1f64);
    let weights=buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>r.weight(f64_from_u32(i+1),taper));
    return buffer_fill(4096,0).freeze().map_indexed(fn(i)=>fn(x)=>
        repeat_until(count,0f64,fn(acc)=>false,fn(k)=>fn(a)=>a+weights.at_or(k,0f64)*sine.at_or(((k+1)*i)&4095,0f64)));
}
record Index {i:u32,j:u32,blend:f64,}
pub fn index(turn:f64)->Index {
    let at=(turn-floor(turn))*4096f64;
    let i=n.uint32(floor(at));
    return Index{i:i&4095,j:(i+1)&4095,blend:at-floor(at)};
}
pub fn lookup(p:Index,a:f64,b:f64,c:f64,d:f64,band:r.Shape_band_0)->f64 {
    let rich=a+(b-a)*p.blend;
    if band.single {return rich;}
    let low=c+(d-c)*p.blend;
    return low+(rich-low)*band.smooth;
}

record Env {attack:f64,decay:f64,sustain:f64,release:f64,}
record Settings {osc:r.Shape_oscillator_0,lfo:r.Shape_oscillator_1,tone:r.Shape_oscillator_2,amp:Env,sweep:Env,bypass:Bool,}
record Note {frequency:f64,fromFrequency:f64,velocity:f64,bend:f64,vibrato:f64,glide:f64,brightness:f64,pitchMax:f64,}
record Player {settings:Settings,note:Note,rate:f64,config:r.Shape_oscillator_4,wave:Bool,}
pub fn prepare(s:Settings,note:Note,rate:f64)->Player {
    let source=r.Shape_oscillator_3{frequency:note.frequency,fromFrequency:note.fromFrequency,velocity:note.velocity};
    let reference=440f64*m.pow(2f64,(60f64-69f64)/12f64);
    let c=r.oscillator(s.osc,s.lfo,s.tone,rate,note.bend,note.glide,note.vibrato,note.brightness,source,note.pitchMax,reference);
    return Player{settings:s,note:note,rate:rate,config:c,wave:s.osc.saw!=0f64 || s.osc.pulse!=0f64};
}
pub fn initial()->synth.Filter {return synth.init_filter();}
pub fn duration(gate:f64,release:f64)->f64 {return gate+release;}
record Phase {turn:f64,pulse:f64,sawGain:f64,subGain:f64,readSaw:Bool,readPulse:Bool,}
pub fn phase(p:Player,t:f64,travel:f64)->Phase {
    let v=p.note;
    let turn=synth.phase(v.frequency,v.fromFrequency,v.bend,v.glide,v.vibrato,t,travel);
    let c=p.config;
    let l=p.settings.lfo;
    let g=r.guard(c.frequency,c.start,c.vibratoHz,v.glide,v.pitchMax,c.widthSpeed,p.rate,c.highGuard,t,
        r.Shape_guard_0{depth:l.depth,rate:l.rate,phase:l.phase});
    let read=p.wave && n.truthy(g.guard);
    return Phase{turn:turn,pulse:turn-p.settings.osc.pulseWidth-g.edge,sawGain:g.guard,subGain:g.subGuard,
        readSaw:read,readPulse:read && p.settings.osc.pulse!=0f64};
}
fn level(e:Env,t:f64,gate:f64)->f64 {return synth.level(e.attack,e.decay,e.sustain,e.release,t,gate);}
record Output {state:synth.Filter,value:f64,}
pub fn signal(p:Player,phase:Phase,center:f64,edge:f64,t:f64,gate:f64,state:synth.Filter)->Output {
    let s=p.settings;
    let c=p.config;
    let pulse=if phase.readPulse {s.osc.pulse*(edge-center)} else {0f64};
    let saw=if phase.readSaw {phase.sawGain*(s.osc.saw*center+pulse)} else {0f64};
    let sub=if s.osc.sub!=0f64 && n.truthy(phase.subGain) {s.osc.sub*phase.subGain*m.sin(3.141592653589793f64*phase.turn)} else {0f64};
    let raw=saw+sub;
    let cutoff=m.max(20f64,m.min(c.ceiling,m.pow(2f64,c.cutoffBase+c.amount*level(s.sweep,t,gate))));
    let next=if s.bypass {state} else {synth.tick(state,"lowpass",p.rate,raw,cutoff,s.tone.resonance)};
    let sample=if s.bypass {raw} else {next.delays.signal};
    return Output{state:next,value:r.limit(sample,c.gain,level(s.amp,t,gate))};
}

// Select the layer supplying each property. The four nested records have
// merge semantics, while an unknown object-valued property replaces its base.
pub fn merge(keys:List<String>,overrides:List<String>,nested:List<String>)->List<u32> {
    return keys.map(fn(k)=>if foldl(nested,false,fn(a)=>fn(b)=>b || a==k) {2} else {
        if foldl(overrides,false,fn(a)=>fn(b)=>b || a==k) {1} else {0}
    });
}
