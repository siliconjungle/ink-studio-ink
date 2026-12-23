import {numberValue} from './numeric-values.mjs';

const round=x=>x===null?null:Number(numberValue(x).toFixed(5));
const slice=(data,a,b)=>Array.prototype.slice.call(data,a,b);
const block=16384;
export function installMonitor({I,register,op,audio,plain,range,int,fail}){
  const fields=(v,keys)=>plain(v)&&Object.keys(v).every(k=>keys.includes(k));
  const db=x=>x===0?null:numberValue(I.decibels(x));
  const level=x=>round(db(x));
  const relative=(n,d)=>d>0?level(n/d):null;
  function pcm(input){
    const source=audio(input);
    if(source.channels>2||!int(source.sampleRate,8000,96000))fail('Monitoring needs mono or stereo PCM at 8000 to 96000 Hz');
    return source;
  }

  let kernels;
  function truePeak({samples,channels},prior=0){
    if(!samples.length)return prior;
    kernels??=I.phases();
    // Include the reconstruction tails outside the source. Each output
    // interval starts 15 frames before its center and ends 16 frames after.
    const frames=samples.length/channels,step=Math.floor(block/channels);
    for(let center=-16;center<frames+16;center+=step){
      const n=Math.min(step,frames+16-center);
      const data=new Array((n+31)*channels).fill(0);
      const start=(center-15)*channels,end=Math.min(samples.length,start+data.length);
      for(let j=Math.max(0,start);j<end;j++)data[j-start]=samples[j];
      prior=I.reconstructed(data,channels,n*channels,kernels,prior);
    }
    return numberValue(prior);
  }
  function peaks(input){
    const {samples,channels,sampleRate}=input??{};
    if(!(Array.isArray(samples)||ArrayBuffer.isView(samples))||!int(samples.length,1,32e6)||
        !int(channels,1,64)||samples.length%channels||!int(sampleRate,1,768000))
      fail('Peak measurement needs bounded interleaved PCM');
    const message='Peak measurement needs finite float-range samples';
    let state={maximum:0,overs:0,valid:true};
    for(let i=0;i<samples.length;i+=block){
      const data=slice(samples,i,i+block);
      for(const x of data){
        if(typeof x!=='number'){Math.abs(x);fail(message);}
      }
      state=I.sample_peak(data,state);
      if(!state.valid)fail(message);
    }
    return {oversample:8,samplePeakDbFS:db(state.maximum),truePeakDbTP:db(truePeak(input,state.maximum)),sampleOvers:state.overs};
  }
  function levels({samples,channels}){
    let power={left:0,right:0,product:0,mono:0,peak:0};
    for(let i=0;i<samples.length;i+=block){
      const data=slice(samples,i,i+block);
      power=I.powers(data,channels,data.length/channels,power);
    }
    const row=I.stereo(power,samples.length/channels);
    return {peak:numberValue(row.peak),rms:numberValue(row.rms),folded:numberValue(row.folded),
      correlation:numberValue(power.left)&&numberValue(power.right)?numberValue(row.correlation):null};
  }
  function loudness({sampleRate,channels,samples}){
    const hop=Math.max(1,Math.round(sampleRate/10)),stride=hop*channels,energies=[];
    let state=I.start_hop(),tail=0;
    for(let i=0;i<samples.length;i+=stride){
      const data=slice(samples,i,i+stride);
      state=I.hop_energy(data,channels===2,sampleRate,state);
      if(data.length===stride)energies.push(state.energy);
      else tail=state.energy;
    }
    const value=numberValue(I.loudness(energies,tail,samples.length/channels,hop));
    return Number.isNaN(value)?null:round(value);
  }
  function measure({samples,channels,sampleRate},settings={}){
    if(!fields(settings,['firstSample','endSample']))fail('Invalid mixer meter window');
    const total=samples.length/channels,{firstSample=0,endSample=total}=settings;
    if(!int(firstSample,0,total)||!int(endSample,firstSample,total))fail('Mixer meter window is outside the source');
    const segment={channels,sampleRate,samples:firstSample===0&&endSample===total?samples:samples.slice(firstSample*channels,endSample*channels)};
    const stats=levels(segment);
    return {sampleRate,channels,firstSample,endSample,frames:endSample-firstSample,
      samplePeakDbFS:level(stats.peak),truePeakDbTP:level(truePeak(segment,stats.peak)),rmsDbFS:level(stats.rms),
      crestDb:relative(stats.peak,stats.rms),integratedLufs:loudness(segment),correlation:round(stats.correlation),
      monoLossDb:relative(stats.folded,stats.rms),monoSilent:stats.folded===0,oversample:8};
  }
  const meter=(input,settings)=>measure(pcm(input),settings);
  function adjust(source,factor,divide=false,length=source.samples.length){
    const samples=new Float64Array(length);
    for(let i=0;i<source.samples.length;i+=block){
      const data=slice(source.samples,i,i+block);
      samples.set(I.adjust(data,factor,divide).map(numberValue),i);
    }
    return {...source,samples};
  }
  function preview(input,settings={},focus){
    const source=pcm(input);
    if(!fields(settings,['mode','lowHz','highHz']))fail('Invalid mixer monitor settings');
    const {mode='stereo',lowHz=260,highHz=Math.min(4600,.45*source.sampleRate)}=settings;
    const small=mode==='small-speaker';
    if(!['stereo','mono','small-speaker'].includes(mode)||(small?
      !range(lowHz,80,1200)||!range(highHz,Math.max(1500,lowHz*2),source.sampleRate*.48):
      settings.lowHz!==undefined||settings.highHz!==undefined))fail('Invalid monitoring mode or speaker bandwidth');
    function audition({sampleRate,channels,samples}){
      if(mode==='stereo')return {sampleRate,channels,samples:Float64Array.from(samples)};
      const out=new Float64Array(samples.length/channels);
      let hi={a:0,b:0},lo={a:0,b:0};
      for(let i=0;i<samples.length;i+=block){
        const data=slice(samples,i,i+block);
        const mono=channels===1?data:I.extract(data,channels,data.length/channels,channels);
        if(!small)out.set(mono,i/channels);
        else{
          const stage=I.speaker(mono,sampleRate,lowHz,highHz,hi,lo);
          hi=stage.high;
          lo=stage.low;
          out.set(stage.data,i/channels);
        }
      }
      return {sampleRate,channels:1,samples:out};
    }
    const rendered=audition(source),stats=levels(source),heard=levels(rendered),trim=I.trim(1,heard.peak);
    const value=trim<1?adjust(rendered,trim):rendered;
    const report={mode,outputGainDb:level(trim),source:meter(source),monitor:meter(value),...(small&&{bandwidth:{lowHz,highHz}})};
    if(focus!==undefined){
      const stem=pcm(focus);
      if(stem.sampleRate!==source.sampleRate||stem.samples.length/stem.channels!==source.samples.length/source.channels)
        fail('Focus audio must match mix duration and sample rate');
      const original=levels(stem),monitored=levels(audition(stem));
      report.focus={originalRmsDbFS:level(original.rms),monitorRmsDbFS:level(monitored.rms*trim),
        changeDb:relative(monitored.rms*trim,original.rms),originalRelativeDb:relative(original.rms,stats.rms),
        monitorRelativeDb:relative(monitored.rms,heard.rms)};
    }
    return {value,report};
  }
  function prepare(takes,settings){
    if(!fields(settings,['targetLufs','ceilingDbTP']))fail('Invalid audition settings');
    const {targetLufs=-18,ceilingDbTP=-1}=settings;
    if(!range(targetLufs,-36,-9)||!range(ceilingDbTP,-12,-.1))fail('Invalid audition loudness target or ceiling');
    const source=takes.map(t=>pcm(t.value)),{sampleRate,channels}=source[0];
    if(!source.every(t=>t.sampleRate===sampleRate&&t.channels===channels))fail('Audition prints must share a sample format');
    const length=Math.max(...source.map(t=>t.samples.length));
    const tapes=source.map((s,i)=>adjust(s,Number(takes[i].report?.headroom??1),true,length));
    const meters=tapes.map(t=>measure(t));
    const matching=['integratedLufs','rmsDbFS'].find(k=>meters.every(m=>m[k]!==null))??null;
    const target=matching==='rmsDbFS'?meters[0].rmsDbFS:targetLufs;
    const floor=matching?numberValue(I.match_floor(target,ceilingDbTP,meters.map(m=>m[matching]),meters.map(m=>m.truePeakDbTP))):null;
    const gains=meters.map(m=>m.truePeakDbTP===null?0:numberValue(I.gain_db(!!matching,floor??0,m[matching]??0,ceilingDbTP,m.truePeakDbTP)));
    const report={sampleRate,frames:length/channels,matching,ceilingDbTP};
    return {report,tapes,meters,gains,floor,ceilingDbTP};
  }
  function matchingLevels(key,floor){
    return {matchingLufs:key==='integratedLufs'?round(floor):null,matchingRmsDbFS:key==='rmsDbFS'?round(floor):null};
  }
  function match(takes,settings={}){
    if(!Array.isArray(takes)||!int(takes.length,1,9))fail('Match one to nine audition prints');
    const {report,tapes,meters,gains,floor}=prepare(takes,settings);
    const audio=tapes.map((t,i)=>adjust(t,I.gain(gains[i])));
    return {audio,report:{...report,...matchingLevels(report.matching,floor),
      takes:audio.map((t,i)=>({before:meters[i],gainDb:round(gains[i]),playback:measure(t)}))}};
  }
  function subtract(a,b){
    const samples=new Float64Array(a.samples.length);
    for(let i=0;i<samples.length;i+=block){
      samples.set(I.subtract(slice(a.samples,i,i+block),slice(b.samples,i,i+block)).map(numberValue),i);
    }
    return {...a,samples};
  }
  function compare(dry,wet,settings={}){
    const {report,tapes,meters,gains,floor,ceilingDbTP}=prepare([dry,wet],settings);
    const peakTrim=t=>numberValue(I.trim(I.gain(ceilingDbTP),truePeak(t,levels(t).peak)));
    let [bypass,value]=tapes.map((t,i)=>adjust(t,I.gain(gains[i])));
    let difference=subtract(value,bypass);
    const trim=peakTrim(difference);
    if(trim<1){
      bypass=adjust(bypass,trim);
      value=adjust(value,trim);
      difference=subtract(value,bypass);
    }
    const raw=subtract(tapes[1],tapes[0]),effectTrim=peakTrim(raw),effect=adjust(raw,effectTrim);
    const {sampleRate,frames,matching}=report;
    return {bypass,value,difference,effect,report:{sampleRate,frames,matching,...matchingLevels(matching,floor+level(trim)),ceilingDbTP,
      takes:Object.fromEntries(['bypass','rack'].map((k,i)=>[k,{before:meters[i],gainDb:round(gains[i]+level(trim))}])),
      difference:{polarity:'processed-minus-bypass',sharedGainDb:level(trim)},
      effect:{polarity:'processed-minus-bypass',gainDb:level(effectTrim)}}};
  }
  for(const [name,fn] of Object.entries({meter,peaks,preview,match,compare}))register('mixerMonitor.'+name,fn,false);
  op('audio.meterMix',({source,options})=>({value:meter(source,options)}));
  op('audio.monitorMix',({source,options,references})=>{
    if(Object.keys(references).some(k=>k!=='focus'))fail('Unknown monitor reference');
    return preview(source,options,references.focus);
  });
}
