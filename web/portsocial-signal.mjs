// Host argument checks and evidence records from puis-simulation-trace-measurements.
import {numberValue as num} from './numeric-values.mjs';

function slice(samples,start,end){
  return Array.from({length:end-start},(_,i)=>+samples[start+i]);
}
export function measurements(I,K){
  const spectrum=K.world.traceMeasurements.spectrum;
  const W=K.world,{check,own}=W.data,{fields}=W.boundarySignals;
  const finite=x=>typeof x==='number'&&I.finite(x);
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,+lo,+hi);
  const unavailable=(unit,reason,evidence)=>({status:'unavailable',value:null,unit,reason,evidence});
  const measured=(value,unit,evidence)=>finite(value)?{status:'ok',value,unit,evidence}:
    unavailable(unit,'measurement-overflow',evidence);
  const common=['kind','source','path','channel','trace','window'];

  function window(trace,options={}){
    check(fields(options,['from','to']),'Invalid native sample window');
    const {startSample,frames,sampleRate}=trace;
    const {from=startSample,to=startSample+frames}=options;
    check(integer(from,startSample,startSample+frames)&&integer(to,from,startSample+frames)&&to-from<=262144,
      'Measurement window must lie inside the trace and contain at most 262144 samples');
    return {from,to,sampleRate,...I.window(+startSample,from,to)};
  }

  function withChannel(trace,spec){
    const {channel=Object.keys(trace.channels).length===1?Object.keys(trace.channels)[0]:undefined}=spec;
    check(own(trace.channels,channel),'Select a known trace channel');
    const {samples,unit}=trace.channels[channel], range=window(trace,spec.window);
    return {...range,samples,unit,evidence:{channel,inputUnit:unit,sampleRate:range.sampleRate,
      firstSample:range.from,endSample:range.to}};
  }

  function arrival(trace,spec){
    check(fields(spec,[...common,'threshold','baseline','direction','holdSamples','referenceSample'])&&
      finite(spec.threshold)&&spec.threshold>0,'Arrival needs a positive threshold');
    const {threshold,baseline=0,direction='absolute',holdSamples=1,referenceSample=0}=spec;
    check(finite(baseline)&&['absolute','rising','falling'].includes(direction)&&integer(holdSamples,1,262144)&&
      integer(referenceSample,0,Number.MAX_SAFE_INTEGER),'Invalid arrival baseline, direction or sample reference');
    const range=withChannel(trace,spec), {samples,start,end,from,sampleRate}=range;
    const evidence={...range.evidence,threshold,baseline,direction,holdSamples,referenceSample};
    const hit=I.crossing(slice(samples,start,end),baseline,direction,threshold,holdSamples);
    if(hit===-2)return unavailable('s','measurement-overflow',evidence);
    if(hit>=0){
      const result=I.arrival(start,from,hit,holdSamples,referenceSample,+sampleRate);
      return measured(num(result.seconds),'s',{...evidence,sample:result.sample,
        amplitude:samples[result.crossing],confirmedAtSample:result.confirmedAtSample});
    }
    return unavailable('s','threshold-not-reached',evidence);
  }

  function centered({samples,start,end,count}){
    const signal=new Float64Array(count), input=slice(samples,start,end);
    const output=count===end-start?input:slice(samples,start,start+signal.length);
    const result=I.centered(input,output,+count);
    signal.set(result.signal.map(num));
    return {signal,scale:num(result.scale),rms:num(result.rms)};
  }

  function peakOffset(left,center,right){
    return num(I.peakOffset(+left,+center,+right));
  }

  function frequency(trace,spec){
    check(fields(spec,[...common,'band','minRms']),'Invalid frequency measurement options');
    const range=withChannel(trace,spec), {count,sampleRate}=range;
    const {band=[0,sampleRate/2],minRms=0}=spec;
    check(Array.isArray(band)&&band.length===2&&band.every(finite)&&band[0]>=0&&band[1]>band[0]&&
      band[1]<=sampleRate/2&&finite(minRms)&&minRms>=0&&count<=65536,
    'Frequency needs an increasing band within Nyquist and at most 65536 samples');
    const evidence={...range.evidence,band,minRms};
    if(count<16)return unavailable('Hz','frequency-window-too-short',evidence);
    const {signal,scale,rms}=centered(range);
    if(!scale)return unavailable('Hz','no-ac-signal',evidence);
    const {size:fftSize,width:binHz,lo,hi}=I.band(count,+sampleRate,+band[0],+band[1]);
    if(!finite(rms))return unavailable('Hz','measurement-overflow',evidence);
    Object.assign(evidence,{fftSize,binHz,rms});
    if(rms<=minRms)return unavailable('Hz','no-ac-signal',evidence);
    if(lo>hi)return unavailable('Hz','no-fft-bin-in-band',evidence);
    const bins=spectrum(signal,fftSize,true);
    const strongest=I.strongest(Array.from(bins),lo,hi), peak=bins[strongest];
    if(peak===0)return unavailable('Hz','no-spectral-peak',evidence);
    const offset=strongest>lo&&strongest<hi?peakOffset(bins[strongest-1],peak,bins[strongest+1]):0;
    return measured(num(I.frequency(strongest,offset,binHz)),'Hz',{...evidence,bin:strongest,binOffset:offset});
  }

  function decay(trace,spec){
    check(fields(spec,[...common,'blockSamples','minRms','baseline','output','minFit'])&&
      integer(spec.blockSamples,2,65536),'Decay needs an RMS block size');
    const range=withChannel(trace,spec), {samples,start,end,from,sampleRate}=range;
    const {blockSamples,minRms=0,baseline=0,output='rate',minFit=0}=spec;
    check(finite(minRms)&&minRms>=0&&finite(baseline)&&finite(minFit)&&minFit>=0&&minFit<=1&&['rate','t60'].includes(output),
      'Invalid decay floor, baseline or output');
    const unit=output==='rate'?'1/s':'s', evidence={...range.evidence,blockSamples,minRms,baseline,output,minFit};
    // Center the least-squares sums as blocks arrive, keeping the fit bounded.
    let fit={count:0,meanT:0,meanY:0,tt:0,yy:0,ty:0},first,last;
    for(let i=start;i+blockSamples<=end;i+=blockSamples){
      const rms=num(I.blockRms(slice(samples,i,i+blockSamples),baseline));
      if(!finite(rms))return unavailable(unit,'measurement-overflow',evidence);
      if(rms<=minRms)continue;
      const sample=from+i-start;
      first??={firstSample:sample,rms};
      last={firstSample:sample,rms};
      fit=I.observe(fit,i-start,blockSamples,+sampleRate,rms);
    }
    const {count,tt,yy}=fit;
    evidence.blocks=count;
    if(count<3||tt<=0||yy<=0)return unavailable(unit,'insufficient-decay-evidence',evidence);
    const result=I.decay(fit), rate=num(result.rate), rSquared=num(result.rSquared);
    Object.assign(evidence,{first,last,rate,rSquared});
    if(!(rate>0))return unavailable(unit,'envelope-does-not-decay',evidence);
    if(rSquared<minFit)return unavailable(unit,'decay-fit-below-minimum',evidence);
    return measured(output==='rate'?rate:num(result.t60),unit,evidence);
  }

  return {arrival,frequency,decay,window,withChannel,measured,centered,peakOffset};
}
