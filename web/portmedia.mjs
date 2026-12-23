import {fitABI} from './portmedia-fit-abi.mjs';
import {installBuilder} from './portmedia-builder.mjs';
import {installWorkshop} from './portmedia-workshop.mjs';
import {installProduction} from './portmedia-production.mjs';
import {installEvolution} from './portmedia-evolution.mjs';
import {installBallots} from './portmedia-ballot.mjs';
import {installPost} from './portmedia-post.mjs';
import {installEditorial} from './portmedia-editorial.mjs';
import {installMix} from './portmedia-mix.mjs';
import {installJam} from './portmedia-jam.mjs';
import {installTimbre} from './portmedia-timbre.mjs';
import {installEvaluation} from './portmedia-evaluation.mjs';
import {installRhythm} from './portmedia-rhythm.mjs';
import {installSession} from './portmedia-session.mjs';
import {installSamples} from './portmedia-samples.mjs';
import {installRecipe} from './portmedia-recipe.mjs';
import {installSpectral} from './portmedia-spectral.mjs';
import {installBank} from './portmedia-bank.mjs';
import {installLive} from './portmedia-live.mjs';
import {installMonitor} from './portmedia-monitor.mjs';
import {installMusic} from './portmedia-music.mjs';
import {mediaTimecode} from './portmedia-time.mjs';
import {installStems} from './portmedia-stems.mjs';
import {operations} from './portmedia-operations.mjs';
import {eventAPI} from './portmedia-events.mjs';
import {numberValue} from './numeric-values.mjs';

const base='KIT.procedural.mediaGraph.';
const int=(x,a,b)=>Number.isSafeInteger(x)&&x>=a&&x<=b;
const range=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const id=x=>typeof x==='string'&&/^[a-z][\w.:-]{0,95}$/i.test(x)&&!['__proto__','constructor','prototype'].includes(x);
const fail=message=>{throw new RangeError(message);};

function mediaTime(time,take,options){
  const local=['time','frame','fps','origin'].some(k=>Object.hasOwn(options,k));
  return {time,...(!local&&take!==undefined&&{take}),...options};
}

export function install({ink,provide,original,load}){
  const I=ink('portmedia_core'),T=mediaTimecode(I,original);
  const plain=v=>v!==null&&typeof v==='object'&&!Array.isArray(v)&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
  // Frame identity and timeline immutability are observable outside mediaGraph.
  const partial=new Set(['clock','audioWindow','analyze','fft','series','inputReplay','stemControls','editMusicalEvents',
    'operations.audio%2EstemControls.instantiate','operations.input%2Ereplay.instantiate']);
  const register=(name,fn,dependent=partial.has(name))=>provide(base+name,fn,{partial:dependent});
  const op=(name,fn,target)=>register('operations.'+name.replaceAll('.','%2E')+'.run',fn,partial.has(target));

  function clock(time,{fps=24,origin=0,frame,take}={}){
    if(take!==undefined){
      T.requireFrame(take);
      return {frame:take.frame,fps:take.fps,start:take.start,end:take.end};
    }
    const rational=typeof fps!=='number',p=rational?fps?.numerator:fps,q=rational?fps?.denominator:1;
    if(![time,origin,p,q].every(Number.isFinite)||!I.valid_clock(time,origin,p,q,rational))fail('Invalid media frame rate or clock');
    if(frame!=null&&!int(frame,-1e9,1e9))fail('Invalid media frame index');
    const result=I.clock(time,origin,p,q,frame??0,frame==null);
    if(!int(result.frame,-1e9,1e9))fail('Invalid media frame index');
    return result;
  }
  function audio(source){
    const {sampleRate,channels,samples}=source??{};
    const message='Expected bounded interleaved normalized audio';
    if(!Number.isSafeInteger(sampleRate)||!Number.isSafeInteger(channels)||
        !(Array.isArray(samples)||ArrayBuffer.isView(samples)&&typeof samples.length==='number')||
        !I.valid_audio(sampleRate,channels,samples.length)||samples.length%channels)fail(message);
    for(let start=0;start<samples.length;start+=65536){
      const end=Math.min(samples.length,start+65536),block=new Array(end-start);
      for(let i=start;i<end;i++){
        const x=samples[i];
        if(typeof x!=='number')fail(message);
        block[i-start]=x;
      }
      if(!I.normalized(block))fail(message);
    }
    return {sampleRate,channels,samples};
  }
  function layout({channels},selection){
    if(selection==='all')return Array.from({length:channels},(_,i)=>i);
    if(selection==='mix'||int(selection,0,channels-1))return [selection];
    fail('Choose all channels, a mix, or a zero-based channel index');
  }

  function span({sampleRate,channels,samples},time,options){
    const {origin=0,offset=0,take}=options;
    const timing=take===undefined?null:T.requireFrame(take),exact=timing&&T.read(offset);
    if(!range(timing?T.seconds(exact):offset,-1e9,1e9))fail('Audio offset must be finite seconds');
    const frame=clock(time,options),fps=options.fps??24;
    const [p,q]=typeof fps==='number'?[fps,1]:[fps.numerator,fps.denominator];
    function boundary(n){
      const start=(origin-offset)*sampleRate,product=n*q*sampleRate;
      const integral=Number.isSafeInteger(start)&&Number.isSafeInteger(p);
      let index;
      if(integral&&!Number.isSafeInteger(product)){
        // Preserve the exact quotient for large negative rational positions.
        const units=BigInt(n)*BigInt(q)*BigInt(sampleRate),d=BigInt(p);
        index=Number(BigInt(start)+units/d-BigInt(units<0n&&units%d!==0n));
      }else index=I.boundary(start,product,p,integral);
      if(!Number.isSafeInteger(index))fail('Audio clip is outside the sample coordinate range');
      return index;
    }
    const at=t=>T.index(T.roundDown(T.mul(T.sub(t,exact),[BigInt(sampleRate),1n])));
    const first=timing?at(timing.start):boundary(frame.frame);
    const end=timing?at(timing.end):boundary(frame.frame+1);
    return {...frame,...I.span(first,end,samples.length/channels),sampleRate};
  }

  // Stream interleaved chunks across the ABI. Carry the unrounded sums
  // through every chunk so very slow clocks retain the original reduction order.
  function chunks({samples,channels},first,count,visit){
    const stop=Math.min(samples.length/channels,first+count);
    const step=Math.floor(65536/channels);
    for(let i=Math.max(0,first);i<stop;i+=step){
      const end=Math.min(i+step,stop);
      visit(Array.prototype.slice.call(samples,i*channels,end*channels),end-i,i-first);
    }
  }
  function windowData(source,first,count,take){
    const stride=source.channels,out=new Float64Array(count*take.length);
    chunks(source,first,count,(data,length,offset)=>{
      out.set(take.length===stride&&take[0]===0?data:
        I.extract(data,stride,length,take[0]==='mix'?stride:take[0]),offset*take.length);
    });
    return out;
  }
  function audioWindow(input,options={}){
    const source=audio(input),take=layout(source,options.channel??'all');
    const report=span(source,options.time??0,options),{padding='zero'}=options;
    if(!['zero','trim'].includes(padding))fail('Audio padding needs zero or trim');
    const first=padding==='trim'?Math.max(0,report.firstSample):report.firstSample;
    const count=padding==='trim'?report.available:report.sampleCount;
    if(count*take.length>2400000)fail('Audio window exceeds the sample budget');
    return {value:{sampleRate:source.sampleRate,channels:take.length,samples:windowData(source,first,count,take)},report};
  }
  function features(source,info,take){
    const stride=source.channels,energy=take.map(()=>({sum:0,power:0,peak:0}));
    chunks(source,info.firstSample,info.sampleCount,(data,length)=>{
      take.forEach((c,i)=>{energy[i]=I.accumulate(data,stride,length,c==='mix'?stride:c,energy[i]);});
    });
    const rows=energy.map(e=>I.stats(e,info.sampleCount));
    const channels=rows.map(({rms,peak,mean},i)=>({channel:take[i],rms,peak,mean}));
    return {value:{...info,channels},...I.level(rows,info.sampleCount*take.length)};
  }
  function analyze(input,options={}){
    const source=audio(input);
    return features(source,span(source,options.time??0,options),layout(source,options.channel??'all'));
  }

  function setup(rate,{size,window='hann',bands={}},count,channels){
    const n=size??I.fft_size(count);
    if(!int(n,16,65536)||(n&(n-1))||!Object.hasOwn({rect:1,hann:1,hamming:1,blackman:1},window)||
        n*channels>1048576||!plain(bands)||Object.keys(bands).length>64)fail('Invalid FFT size, window or band count');
    const rows=Object.entries(bands).map(([name,spec])=>{
      if(!id(name)||!Array.isArray(spec)||spec.length!==2||!range(spec[0],0,384000)||
          !range(spec[1],0,768000)||spec[1]<=spec[0])fail('FFT bands need increasing frequency ranges');
      return [name,...I.limits(spec[0],spec[1],rate,n)];
    });
    return {n,window,rows,plan:I.plan(n,String(window))};
  }
  function measure(source,info,take,{n,window,rows,plan}){
    const width=n/2+1,binHz=source.sampleRate/n,windowFirstSample=I.center(info.firstSample,info.sampleCount,n);
    const data=new Float64Array(width*take.length);
    const channels=take.map((channel,i)=>{
      const bins=I.spectrum(Array.from(windowData(source,windowFirstSample,n,[channel])),plan,false);
      data.set(bins,i*width);
      const bands=Object.fromEntries(rows.map(([name,a,b])=>[name,I.band(bins.slice(a,b))]));
      return {channel,dominantHz:I.dominant(bins,binHz),bands};
    });
    const bands=Object.fromEntries(rows.map(([name])=>[name,I.band(channels.map(c=>c.bands[name]))]));
    return {value:{...info,fftSize:n,windowFirstSample,binHz,window,channels},
      spectrum:{width,height:take.length,channels:1,data},bands};
  }
  function fft(input,options={}){
    const source=audio(input),info=span(source,options.time??0,options),take=layout(source,options.channel??'all');
    return measure(source,info,take,setup(source.sampleRate,options,info.sampleCount,take.length));
  }
  function series(input,{first=0,count,fft:spectral,...options}={}){
    const source=audio(input),{fps}=clock(0,options),take=layout(source,options.channel??'all');
    const duration=source.samples.length/(source.channels*source.sampleRate);
    // JS adds the offset before coercing the result to a number. Exact
    // timecode objects are valid for take spans but cannot infer a count.
    count??=I.frames(+(duration+(options.offset??0)),+(options.origin??0),fps,+first);
    if(!int(first,-1e8,1e8)||!int(count,0,14400)||spectral!==undefined&&!plain(spectral))fail('Invalid audio analysis range');
    const samples=Math.ceil(source.sampleRate/fps);
    const plan=spectral&&setup(source.sampleRate,spectral,samples,take.length);
    if(count*take.length*(samples+(plan?plan.n*Math.log2(plan.n):0))>120e6)fail('Audio series exceeds the transform budget');
    return Array.from({length:count},(_,i)=>{
      const info=span(source,0,{...options,frame:first+i});
      const {value,rms,peak}=features(source,info,take),scan=plan&&measure(source,info,take,plan);
      return {...value,rms,peak,...(scan&&{bands:scan.bands,spectral:scan.value.channels})};
    });
  }
  function pcmReader({samples,channels},first,end,step){
    const f=I.filter(step===1?1:step>1?Number(step):0);
    function read(pos,out){
      const base=Math.floor(pos);
      if(f.cutoff===1&&base===pos){
        out[0]=samples[base*channels]??0;
        out[1]=channels===1?out[0]:samples[base*2+1]??0;
        return;
      }
      const start=Math.max(first,base-f.radius+1),stop=Math.min(end,base+f.radius+1);
      const left=[],right=[];
      for(let i=start;i<stop;i++){
        left.push(samples[i*channels]??NaN);
        if(channels===2)right.push(samples[i*2+1]??NaN);
      }
      const pair=I.resample(left,right,start,pos,f);
      out[0]=numberValue(pair[0]);
      out[1]=channels===1?out[0]:numberValue(pair[1]);
    }
    return {read,cost:f.cost};
  }

  const events=eventAPI({I,T,clock,plain,id,fail,original});
  function yinPitchLag(signal,first,width,min,max,threshold,diff){
    diff[0]=1;
    const count=Math.max(0,Math.floor(max+1)),length=Math.max(0,Math.ceil(width));
    const data=Array.from({length:length+count},(_,i)=>Number(signal[first+i]));
    const errors=I.differences(data,length,count);
    for(let i=1;i<=count;i++)diff[i]=errors[i];
    if(min>max)return null;
    const values=Array.from({length:count+1},(_,i)=>Number(diff[i]));
    const result=I.pitch(values,min,max,threshold);
    return numberValue(result.period)?result:null;
  }
  function transientSettings(source,settings={}){
    const {sampleRate}=source;
    const {size=I.transient_size(sampleRate),hop=size/4,minGap=.075,minStrength=.035,sensitivity=2.5,
      channel='all',name='Hit'}=settings;
    if(!int(size,16,8192)||(size&(size-1))||!int(hop,1,size/2)||!range(minGap,0,10)||
        !range(minStrength,.000001,100)||!range(sensitivity,0,20)||typeof name!=='string'||!name.trim()||
        name.length>120||/[\u0000-\u001f]/.test(name))fail('Invalid transient detection settings');
    const take=layout(source,channel),frames=source.samples.length/source.channels;
    const count=frames?Math.ceil(frames/hop)+1:0;
    if(count>600000||count*take.length*size*Math.log2(size)>1.8e9)fail('Transient scan exceeds its transform budget');
    return {size,hop,count,minGap,minStrength,sensitivity,take,name};
  }
  function detectTransients(input,settings={}){
    const source=audio(input),{sampleRate}=source;
    const {size,hop,count,minGap,minStrength,sensitivity,take,name}=transientSettings(source,settings);
    const frames=source.samples.length/source.channels;
    const {plan}=setup(sampleRate,{size},size,take.length),prior=take.map(()=>[]);
    const strength=new Array(count).fill(0),strongest=new Uint8Array(count);
    for(let j=0;j<count;j++){
      for(let c=0;c<take.length;c++){
        const data=windowData(source,j*hop-size/2,size,[take[c]]);
        const row=I.flux(I.spectrum(Array.from(data),plan,true),prior[c]);
        prior[c]=row.levels;
        if(row.strength>strength[j]){
          strength[j]=row.strength;
          strongest[j]=c;
        }
      }
    }
    const candidates=I.attacks(strength,Math.max(4,Math.round(.24*sampleRate/hop)),minStrength,sensitivity);
    const hits=[],step=Math.max(1,Math.round(sampleRate*.0015));
    for(const j of candidates){
      const channel=take[strongest[j]],center=j*hop,first=Math.max(0,center-2*hop);
      const end=Math.min(frames,center+size/2+1),start=first-size/2-1;
      const data=windowData(source,start,end-start,[channel]);
      const sample=I.onset(Array.from(data),size/2,end-first,step,Math.max(0,Math.min(frames-1,center)),center+size/2>frames,first);
      if(sample>=0)hits.push({sample,sampleRate,strength:strength[j],channel});
    }
    hits.sort((a,b)=>a.sample-b.sample||b.strength-a.strength);
    const selected=[],gap=Math.max(1,Math.ceil(minGap*sampleRate));
    for(const hit of hits){
      const last=selected.at(-1);
      const code=last?I.select_hit(hit.sample-last.sample,gap,last.strength,hit.strength):1;
      if(code===1)selected.push(hit);
      if(code===2)selected[selected.length-1]=hit;
    }
    const value=events.makeMusicalEvents(selected.map(detected=>({id:'hit-'+detected.sample,name,
      timecode:{numerator:detected.sample,denominator:sampleRate},detected})));
    return {value,events:value.events,report:{sampleRate,size,hop,frames:count,count:value.events.length}};
  }

  const api={audio,clock,audioWindow,analyze,fft,series,detectTransients,...events};
  for(const [name,fn] of Object.entries(api))register(name,fn);
  register('pcmReader',pcmReader,false);
  register('yinPitchLag',yinPitchLag,false);
  operations(op,api,mediaTime);
  const normalize=installRecipe({kernels:()=>ink('portmedia_recipe'),register,op,plain,int,range});
  const bank=installBank({I,register,op,plain,int,range,audio,transientSettings});
  const instrumentSession=installSession({kernels:()=>ink('portmedia_session'),register,plain,int,range,audio,id:bank.takeId});
  installSpectral({instrumentSession,kernels:()=>ink('portmedia_spectral'),bank,register,op,plain,int,range,audio,T});
  installLive({I,T,events,register,plain,id,range,int,fail});
  installMonitor({I,register,op,audio,plain,range,int,fail});
  const {midi,stepsFor}=installMusic(op,()=>ink('portmedia_music'));
  installJam({kernels:()=>ink('portmedia_jam'),load:load??original,T,plain,int,range,id:bank.takeId,register});
  const ballot=installBallots({kernels:()=>ink('portmedia_ballot'),plain,id:bank.takeId,int,range,register,audio});
  installPost({kernels:()=>ink('portmedia_post'),load:load??original,T,plain,id:bank.takeId,int,range,register,audio});
  installEditorial({kernels:()=>ink('portmedia_editorial'),load:load??original,plain,id:bank.takeId,int,range,register});
  const {local,validate}=installTimbre({I,bank,plain,int,range,register,kernels:()=>ink('portmedia_projection'),load:load??original});
  function fit(source,settings={}){
    const service=key=>(load??original)('KIT.procedural.'+key);
    const P={musicInstruments:service('musicInstruments'),musicHarmony:service('musicHarmony')};
    const S={instrumentAudio:bank.input,analyzeInstrumentBank:bank.analyze};
    return fitABI({K:ink('portmedia_fit'),P,S})(source,settings);
  }
  register('instrumentFit.fit',fit,true);
  register('operations.audio%2EfitInstrument.run',({source,options})=>fit(source,options),true);
  installBuilder({kernels:()=>ink('portmedia_builder'),session:instrumentSession,register,load:load??original,audio});
  installWorkshop({ink,register,load:load??original,validate,bank,range,int});
  installProduction({ink,register,load:load??original,plain,id:bank.takeId,range,T});
  installEvolution({kernels:()=>ink('portmedia_evolution'),load:load??original,validate,plain,id:bank.takeId,int,range,register});
  const mix=installMix({kernels:()=>ink('portmedia_mix'),load:load??original,T,plain,int,range,id:bank.takeId,register,audio,bank,validate});
  installEvaluation({ink,load:load??original,register,local:{...local,...mix,...ballot}});
  installRhythm({kernels:()=>ink('portmedia_rhythm'),load,original,register,plain,id:bank.takeId,int,range,T,midi,stepsFor,bank,events,audio});
  installSamples({kernels:()=>ink('portmedia_samples'),bank,register,plain,int,audio,original,midi,normalize});
  installStems({I,T,register,mediaTime,plain,range,int,fail,audio,layout,setup,windowData,events});
  op('input.editRecording',({source,edits})=>{
    const value=events.editRecording(source,edits);
    return {value,events:value.events};
  });
  register('operations.input%2Ereplay.instantiate',()=>{
    let prior,replay;
    return ({source,options},{time,take})=>{
      if(source!==prior){
        replay=events.inputReplay(source);
        prior=source;
      }
      return replay.sample(mediaTime(time,take,options));
    };
  });
}
