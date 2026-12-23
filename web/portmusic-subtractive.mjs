import {numberValue as num} from './numeric-values.mjs';

const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
export function installSubtractive(I,provide,load){
  const tables=new Map();
  let sine;
  function table(n){
    if(!tables.has(n))tables.set(n,I.table(n>>>0,sine??=I.sines()));
    return tables.get(n);
  }
  function sawBand(step){
    const band=I.band(+step);
    const rich=table(num(band.harmonics)),low=band.single?null:table(num(band.thinner));
    return turn=>{
      const p=I.index(+turn);
      return num(I.lookup(p,rich[p.i],rich[p.j],low?.[p.i]??0,low?.[p.j]??0,band));
    };
  }
  function settings(raw){
    const fields=load('KIT.procedural.musicInstruments.fields');
    const options=load('KIT.procedural.musicInstruments.options');
    const envelope=load('KIT.procedural.musicInstruments.envelope');
    const {type,env,pwm={},filter={},...oscillators}=raw;
    const amp=envelope(env);
    const osc=options(oscillators,{saw:[.65,0,1],pulse:[.45,0,1],sub:[.20,0,1],pulseWidth:[.44,.02,.98],color:[.5,0,1]});
    const lfo=options(pwm,{depth:[0,0,.46],rate:[.55,.01,30],phase:[0,0,1]});
    check(osc.pulseWidth-lfo.depth>=.02-1e-9&&osc.pulseWidth+lfo.depth<=.98+1e-9,
      'Pulse-width modulation must stay within 2% to 98% duty');
    check(fields(filter,['bypass','cutoff','resonance','keyTrack','envAmount','velocity','env'])&&
      (filter.bypass===undefined||typeof filter.bypass==='boolean')&&
      (filter.env===undefined||fields(filter.env,['attack','decay','sustain','release'])),
      'Invalid subtractive filter or filter envelope');
    const {bypass=false,env:shape,...controls}=filter;
    const tone=options(controls,{cutoff:[1250,20,24000],resonance:[.88,.5,12],keyTrack:[.55,0,2],
      envAmount:[31,-84,84],velocity:[7,0,48]});
    const sweep=envelope({attack:.016,decay:.31,sustain:.24,release:.25,...shape});
    return {osc,lfo,amp,tone,sweep,bypass};
  }
  function compile(raw){
    const patch=settings(raw);
    return {prepare(note,rate,gate){
      const {bend=0,glide=0,vibrato=0,brightness=patch.osc.color}=note.play;
      const p=I.prepare(patch,{frequency:+note.frequency,fromFrequency:+(note.fromFrequency||0),
        velocity:+note.velocity,bend:+bend,glide:+glide,vibrato:+vibrato,brightness:+brightness,
        pitchMax:+(note.expression?.pitchMax??1)},+rate);
      const saw=p.wave?sawBand(num(p.config.step)):null;
      let state=I.initial();
      const length=()=>num(I.duration(+gate,patch.amp.release));
      return {duration:length(),extendGate(next){gate=next;return length();},signal(t){
        const phase=I.phase(p,+t,+(note.expression?.pitchTime?.(t)??t));
        const tick=I.signal(p,phase,phase.readSaw?saw(num(phase.turn)):0,
          phase.readPulse?saw(num(phase.pulse)):0,+t,+gate,state);
        state=tick.state;
        return num(tick.value);
      }};
    }};
  }
  function merge(base,changes,shape){
    const a={...base},b={...changes},out={...a,...b};
    const keys=Object.keys(out);
    const plan=I.merge(keys,Object.keys(b),Object.keys(shape).filter(k=>changes[k]));
    keys.forEach((k,i)=>{
      const source=plan[i];
      const value=source===2?merge(base?.[k],changes[k],shape[k]):(source?b:a)[k];
      Object.defineProperty(out,k,{value});
    });
    return out;
  }
  function articulate(base,override){
    return merge(base,override,{env:{},pwm:{},filter:{env:{}}});
  }
  for(const [key,fn] of Object.entries({compile,sawBand,articulate}))
    provide('KIT.procedural.musicSubtractive.'+key,fn,{partial:key==='articulate'});
}
