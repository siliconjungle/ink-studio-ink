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
    const matches=row=>I.matches(midi,velocity,row.low,row.high,row.velocity[0],row.velocity[1]);
    const find=key=>zones.find(row=>row.articulation===key&&matches(row));
    return (articulation===undefined?undefined:find(articulation))??find(undefined);
  }
  function duration(travel,span){
    if(!travel||span===0)return span;
    let lo=0,hi=span*2;
    for(let i=0;i<38;i++){
      const middle=num(I.midpoint(lo,hi));
      if(travel(middle)<span)lo=middle;
      else hi=middle;
    }
    return num(I.midpoint(lo,hi));
  }
  function filterState(rate,mode,resonance){
    const kind=mode==='bandpass'||mode==='highpass'?mode:'lowpass';
    let z1=0,z2=0,lastHz,lastQ,coeff=[NaN,NaN,NaN,NaN];
    return (input,hertz,q=resonance)=>{
      if(hertz!==lastHz||q!==lastQ){
        lastHz=hertz;
        lastQ=q;
        coeff=I.coefficients(+rate,+hertz,+q).map(num);
      }
      const state=I.filter_step(kind,+input,z1,z2,...coeff);
      z1=num(state[0]);
      z2=num(state[1]);
      return num(state[2]);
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
