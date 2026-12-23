import {numberValue as num} from './numeric-values.mjs';

export const controls=['pressure','breath','damping','contact','room'];
const limits={gainDb:[-60,12],pitchCents:[-1200,1200],cutoffHz:[40,24000],amplitude:[0,1],
  roughness:[0,1],brightness:[0,1],...Object.fromEntries(controls.map(name=>[name,[0,1]]))};

export function expressionValidator(I){
  return function validate(raw){
    if(!raw||![Object.prototype,null].includes(Object.getPrototypeOf(raw))||!Object.keys(raw).length||
      !Object.keys(raw).every(key=>Object.hasOwn(limits,key)))throw new RangeError('Use named per-note expression curves');
    return Object.fromEntries(Object.entries(raw).map(([name,points])=>{
      if(!Array.isArray(points)||!points.length||points.length>32)throw new RangeError('Note curves need up to 32 points');
      let prior=-1;
      return [name,Array.from(points,row=>{
        if(!Array.isArray(row)||row.length!==2||!Number.isFinite(row[0])||!Number.isFinite(row[1])||
          !I.valid_point(row[0],row[1],prior,...limits[name]))throw new RangeError('Invalid note curve point on '+name);
        prior=row[0];
        return row.slice();
      })];
    }));
  };
}

export function installExpression(I,provide){
  function compile(raw,gate,rate,phrase,offset=0){
    if(!raw&&!phrase)return null;
    const note=raw??{},lanes=phrase?.lanes??{};
    const build=(points,span,kind=0)=>{
      if(!points)return points;
      if(!points.length)throw new TypeError("Cannot read properties of undefined (reading '0')");
      return I.curve(points.map(([t,x])=>({t,x})),+span,kind,+rate);
    };
    const reader=(curve,shift)=>curve&&(t=>num(I.sample(curve,t,shift,false)));
    const control=(name,kind=0)=>{
      const a=build(note[name],gate,kind),b=build(lanes[name],1,kind);
      return b?reader(b,offset):reader(a,0);
    };
    let pitch;
    if(lanes.pitchCents){
      const base=build(note.pitchCents??[[0,0]],gate),other=build(lanes.pitchCents,1);
      const times=[...new Set([0,...base.parts.map(p=>p.t),...I.shifted(lanes.pitchCents.map(p=>p[0]),offset)])].sort((a,b)=>a-b);
      pitch=I.performed(times,base,other,offset);
    }else pitch=build(note.pitchCents,gate,1);
    const db=reader(build(note.gainDb,gate),0),otherDb=reader(build(lanes.gainDb,1),offset);
    const amp=reader(build(note.amplitude,gate),0),otherAmp=reader(build(lanes.amplitude,1),offset);
    const roughness=control('roughness'),cut=control('cutoffHz',2);
    const motion=Object.fromEntries(controls.filter(k=>note[k]||lanes[k]).map(k=>[k,control(k)]));
    return {controls:motion,
      gain:(db||amp||otherDb||otherAmp)&&(t=>num(I.gain(amp?.(t)??1,otherAmp?.(t)??1,db?.(t)??0,otherDb?.(t)??0))),
      roughness,pitchTime:pitch&&(t=>num(I.sample(pitch,t,0,true))),pitchRatio:reader(pitch,0),
      pitchMax:num(pitch?.peak??1),filter:cut&&(t=>num(I.cutoff(cut(t),rate)))};
  }
  provide('KIT.procedural.musicNoteExpression.validate',expressionValidator(I));
  provide('KIT.procedural.musicNoteExpression.compile',compile);
}
