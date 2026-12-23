import {numberValue as num} from './numeric-values.mjs';

export function installSynth(I,provide){
  function waveform(type,phase,duty){
    const p=+phase;
    if(type==='sine'||type==='saw'||type==='triangle'||type==='pulse')
      return num(I[type](p,type==='pulse'?+duty:0));
  }
  function level(env,age,gate){
    return num(I.level(+env.attack,+env.decay,+env.sustain,+env.release,+age,+gate));
  }
  function phase(note,time){
    const {bend=0,glide=0,vibrato=0}=note.play;
    const frequency=note.frequency,from=glide?note.fromFrequency:0;
    const travel=note.expression?.pitchTime?.(time)??time;
    return num(I.phase(+frequency,+(from||0),+bend,+glide,+vibrato,+time,+travel));
  }
  function zoneFor(zones,midi,velocity,articulation){
    const packed=zones.map(row=>({low:+row.low,high:+row.high,minVelocity:+row.velocity[0],maxVelocity:+row.velocity[1],
      specific:articulation!==undefined&&row.articulation===articulation,fallback:row.articulation===undefined}));
    const slot=I.zone_for(packed,+midi,+velocity);
    return slot?zones[slot-1]:undefined;
  }
  function duration(travel,span){
    if(!travel||span===0)return span;
    let state=I.duration_start(+span);
    for(let i=0;i<38;i++)state=I.duration_step(state,+travel(num(state.mid)),+span);
    return num(state.mid);
  }
  function filterState(rate,mode,resonance){
    const kind=mode==='bandpass'||mode==='highpass'?mode:'lowpass';
    let state=I.init_filter();
    return (input,hertz,q=resonance)=>{
      state=I.tick(state,kind,+rate,+input,+hertz,+q);
      return num(state.delays.signal);
    };
  }
  provide('KIT.music.score.waveform',waveform);
  provide('KIT.procedural.musicScore.waveform',waveform);
  provide('KIT.procedural.musicInstruments.level',level);
  provide('KIT.procedural.musicInstruments.phase',phase);
  provide('KIT.procedural.musicInstruments.zoneFor',zoneFor);
  provide('KIT.procedural.musicSubtractive.filterState',filterState);
  provide('KIT.procedural.musicNoteExpression.duration',duration);
}
