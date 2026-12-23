import {numberValue as num} from './numeric-values.mjs';
import {observations} from './portworld-observations.mjs';
import {tracing} from './portworld-tracing.mjs';

const round=(value,digits=6)=>Number(value.toFixed(digits));
const chunk=4096;
export function installEvidence({ink,provide,load}){
  const I=ink('portworld_compare');
  function sample(time,rate){
    const [numerator,denominator]=load('KIT.procedural.takeTime.read')(time);
    const product=numerator*BigInt(rate);
    const result=num(I.sample_index(Number(product/denominator),product<0n,product%denominator!==0n));
    if(!I.valid_index(result))throw RangeError('Timecode index exceeds safe integer range');
    return result;
  }
  function audioEvidence({samples,sampleRate},time){
    const frames=samples.length/2;
    const {at,first,last,begin,stop}=I.window(frames,sample(time,sampleRate),Number(sampleRate));
    const stereo=(start,end)=>{
      const row=Array.from(samples.slice(start*2,Math.ceil(end)*2));
      if(row.length%2)row.push(NaN);
      return row;
    };
    let energy={peak:0,clipped:0,left:0,right:0};
    for(let i=first;i<last;i+=chunk)
      energy=I.energy(energy,i,at,stereo(i,Math.min(last,i+chunk)));
    const origin=at-Math.max(0,Math.floor(at-begin));
    let silence={pre:origin,post:at};
    if(at>=0)for(let i=origin;i<stop;i+=chunk)
      silence=I.silence(silence,i,at,energy.peak,stereo(i,Math.min(stop,i+chunk)));
    const jump=at>0&&at<frames?num(I.jump(samples[2*at],samples[2*at+1],samples[2*at-2],samples[2*at-1])):0;
    const db=(power,span)=>{
      const value=num(I.decibels(power,span));
      return value===-Infinity?null:round(value,3);
    };
    return {sample:at,firstSample:first,endSample:last,peak:round(num(energy.peak)),clippedFrames:energy.clipped,
      sampleJump:round(jump),beforeDbFS:db(energy.left,at-first),afterDbFS:db(energy.right,last-at),
      quietSeconds:round(num(I.duration(silence.pre,silence.post,Number(sampleRate))))};
  }
  function matched(waves,target,ceiling){
    const meters=load('KIT.procedural.musicProduction.meters');
    const levels=waves.map(audio=>{
      const {lufs,truePeak}=meters(audio,true);
      return {measured:lufs!==null,loudness:lufs??0,peak:truePeak};
    });
    const goal=num(I.aim(levels,+target,+ceiling));
    return waves.map((audio,i)=>{
      const level=levels[i],gain=num(I.amplification(level,goal,+ceiling));
      const samples=audio.samples.slice();
      for(let j=0;j<samples.length;j+=chunk){
        const values=I.scaled(Array.from(audio.samples.slice(j,j+chunk)),gain);
        for(let k=0;k<values.length;k++)samples[j+k]=num(values[k]);
      }
      return {value:{...audio,samples},playback:{lufs:level.measured?round(goal,3):null,gain:round(gain),
        truePeak:round(num(I.amplify(level.peak,gain)))}};
    });
  }
  const record=value=>value&&[Object.prototype,null].includes(Object.getPrototypeOf(value));
  const id=value=>typeof value==='string'&&I.part(value);
  const gain=value=>typeof value==='number'&&I.unit(value);
  const layerGains=value=>record(value)&&Object.keys(value).length<=64&&
    Object.entries(value).every(([key,v])=>id(key)&&gain(v));
  function layerFactors(value){
    if(!record(value)||Object.keys(value).length>64)return false;
    const sizes=[];
    for(const [part,group] of Object.entries(value)){
      if(!id(part)||!record(group))return false;
      sizes.push(Object.keys(group).length);
      if(!I.factors(sizes))return false;
      for(const [key,v] of Object.entries(group))if(!I.factor(key)||!gain(v))return false;
    }
    return true;
  }
  function mergeLayerFactors(first={},second={}){
    return Object.fromEntries(I.parts(Object.keys(first),Object.keys(second)).map(key=>[key,{
      ...(Object.hasOwn(first,key)&&first[key]),...(Object.hasOwn(second,key)&&second[key])
    }]));
  }
  const prefix='KIT.procedural.adaptiveRehearsalTrace.';
  let trace;
  for(const key of ['validate','captureScore','captureWorld'])provide(prefix+key,(...args)=>{
    trace??=tracing(load('KIT'),I,{num,record,id,layerGains,layerFactors});
    return trace[key](...args);
  },{partial:true});
  provide(prefix+'layerGains',layerGains);
  provide(prefix+'layerFactors',layerFactors);
  provide(prefix+'mergeLayerFactors',mergeLayerFactors,{partial:true});
  const analysis=observations(I,{audioEvidence,num});
  for(const [key,method] of Object.entries({sample,audioEvidence,matched,...analysis}))
    provide('KIT.procedural.adaptiveRehearsalEvidence.'+key,method,{partial:true});
}
