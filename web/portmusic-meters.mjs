import {numberValue as num} from './numeric-values.mjs';

const rounded=value=>Number(num(value).toFixed(6));
const chunk=4096;
function slice(samples,from,to){
  return Array.from(samples.subarray?samples.subarray(from,to):samples.slice(from,to));
}
export function installMeters(I,provide){
  let weights;
  function loudness({samples,sampleRate,channels}){
    if(!Number.isSafeInteger(channels)||channels<1)return null;
    const coeff=I.filters(+sampleRate),hops=[];
    const frames=samples.length/channels;
    const stride=Math.max(1,Math.floor(chunk/channels))*channels;
    let history=I.initial(channels);
    for(let at=0;at<samples.length;at+=stride){
      const block=slice(samples,at,at+stride);
      if(block.length%channels)block.push(...Array(channels-block.length%channels).fill(NaN));
      const result=I.process(block,coeff,history);
      history=result.history;
      hops.push(...result.hops);
    }
    const value=num(I.loudness(hops,history,frames));
    return value===-Infinity?null:value;
  }
  function meters(audio,oversample=false){
    const {samples,channels}=audio;
    let current={peak:0,power:0};
    for(let at=0;at<samples.length;at+=chunk)current=I.level(slice(samples,at,at+chunk),current);
    const result={peak:rounded(current.peak),rms:rounded(I.rms(num(current.power),samples.length))};
    if(!oversample)return result;
    if(!Number.isSafeInteger(channels)||channels<1)return {...result,truePeak:result.peak,lufs:null};
    weights??=[.25,.5,.75].map(phase=>I.taps(phase));
    let estimate=current.peak;
    const stop=Math.ceil(samples.length/channels)*channels;
    for(let at=-channels;at<stop;at+=chunk){
      const count=Math.min(chunk,stop-at);
      const from=at-7*channels;
      const block=slice(samples,Math.max(0,from),at+count+8*channels);
      // A partial final frame has missing channels inside the recording.
      // Their undefined samples convert to NaN before the zero padding.
      if(at+count+8*channels>=stop&&stop>samples.length)
        block.push(...Array(stop-samples.length).fill(NaN));
      if(from<0)block.unshift(...Array(-from).fill(0));
      estimate=I.true_peak(block,channels,count,weights,num(estimate));
    }
    const lufs=loudness(audio);
    return {...result,truePeak:rounded(estimate),lufs:lufs===null?null:rounded(lufs)};
  }
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction']){
    provide(base+'.loudness',loudness);
    provide(base+'.meters',meters);
  }
}
