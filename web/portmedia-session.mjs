import {copyJSON} from './portmedia-catalog.mjs';
import {numberValue} from './numeric-values.mjs';

const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const mark=x=>x===undefined?-1:x===null?-2:x;
const cellId=(key,dynamic,art)=>'key-'+key+'.'+dynamic+'.'+art;
const recording=({sampleRate,channels,samples})=>({rate:sampleRate,frames:samples.length/channels,channels,samples:Array.from(samples)});

export function installSession({kernels,register,plain,int,range,audio,id}){
  const fields=(row,names)=>plain(row)&&Object.keys(row).every(k=>names.includes(k));
  function clock(session,assets,incomplete=false){
    check(fields(session,['format','version','id','sampleRate','perspectives','analyze','range','registers','dynamics','articulations','takes'])&&
      session.format==='ink-studio/instrument-session'&&session.version===1&&id(session.id)&&int(session.sampleRate,8000,96000)&&
      plain(session.perspectives)&&int(Object.keys(session.perspectives).length,1,8)&&plain(assets)&&int(Object.keys(assets).length,1,32),
      'Expected a version 1 instrument recording session');
    const {sampleRate:rate,perspectives,registers,dynamics,articulations,takes}=session;
    const names=Object.keys(perspectives),perspective=session.analyze??names[0];
    check(Object.hasOwn(perspectives,perspective),'Unknown analysis perspective');
    const inputs=[],table=new Map();
    let samples=0;
    const mics=names.map(name=>{
      const row=perspectives[name];
      check(id(name)&&fields(row,['asset','offsetSamples','polarity'])&&id(row.asset)&&Object.hasOwn(assets,row.asset)&&
        (row.polarity===undefined||row.polarity===1||row.polarity===-1)&&int(row.offsetSamples??0,-rate*10,rate*10),
        'Invalid recording perspective or sync offset');
      const pcm=audio(assets[row.asset]);
      if(!table.has(row.asset)){
        samples+=pcm.samples.length;
        table.set(row.asset,inputs.length);
        inputs.push(pcm);
      }
      check(pcm.channels<=2&&pcm.sampleRate===rate&&samples<=32e6,'Perspectives need one shared sample rate and a bounded PCM bank');
      return {explicit:row.polarity!==undefined,asset:table.get(row.asset),offset:row.offsetSamples??0,polarity:row.polarity??1,channel:0,retain:0};
    });
    check(Array.isArray(registers)&&int(registers.length,1,12)&&
      Array.from(registers).every((key,i)=>int(key,0,127)&&(!i||key>registers[i-1]))&&
      Array.isArray(dynamics)&&int(dynamics.length,1,8)&&
      Array.from(dynamics).every((row,i)=>fields(row,['id','velocity'])&&id(row.id)&&range(row.velocity,.02,1)&&
        (!i||row.velocity>dynamics[i-1].velocity))&&new Set(dynamics.map(x=>x.id)).size===dynamics.length&&
      Array.isArray(articulations)&&int(articulations.length,1,8)&&Array.from(articulations).every(x=>id(x)&&x!=='key-up')&&
      new Set(articulations).size===articulations.length&&registers.length*dynamics.length*articulations.length<=96,
      'Choose ordered register and dynamics anchors and up to 96 labeled coverage cells');
    const keys=session.range??[registers[0],registers.at(-1)];
    check(Array.isArray(keys)&&keys.length===2&&int(keys[0],0,registers[0])&&int(keys[1],registers.at(-1),127),
      'Key range must include the recorded registers');
    check(Array.isArray(takes)&&int(takes.length,1,128),'Choose one to 128 addressed gestures');
    const ids=new Set(),levels=dynamics.map(x=>x.id);
    const gestures=Array.from(takes,t=>{
      check(fields(t,['id','key','dynamic','articulation','fromSample','toSample','onsetSample','attackEndSample',
        'releaseSample','releaseEndSample','loop'])&&id(t.id)&&!ids.has(t.id)&&registers.includes(t.key)&&
        levels.includes(t.dynamic)&&articulations.includes(t.articulation)&&int(t.fromSample,0,32e6)&&
        int(t.toSample,t.fromSample+Math.ceil(rate*.02),t.fromSample+rate*6),
        'Take needs a unique ID, known coverage cell and 20 ms to six seconds on the common clock');
      const {fromSample:first,toSample:end,onsetSample:onset,attackEndSample:attack,releaseSample:release,
        releaseEndSample:stop,loop}=t;
      check((onset===undefined||int(onset,first,end-2))&&(attack===undefined||int(attack,(onset??first)+1,end))&&
        (release===undefined||release===null||int(release,attack===undefined?(onset??first)+2:attack+1,end-1))&&
        (stop===undefined||int(release,first+1,end-1)&&int(stop,release+1,end))&&
        (loop===undefined||loop===null||Array.isArray(loop)&&loop.length===2&&int(loop[0],attack??(onset??first)+1,end-1)&&
          int(loop[1],loop[0]+Math.ceil(rate*.015),release??end)),'Take markers must be ordered within '+t.id);
      ids.add(t.id);
      return {first,end,onset:mark(onset),attack:mark(attack),release:mark(release),stop:mark(stop),
        loopStart:mark(loop?loop[0]:loop),loopEnd:mark(loop?loop[1]:loop),key:t.key,dynamic:levels.indexOf(t.dynamic),
        art:articulations.indexOf(t.articulation)};
    });
    const s={rate,mics,reference:names.indexOf(String(perspective)),takes:gestures,registers,velocities:dynamics.map(x=>x.velocity),
      arts:articulations.length,low:keys[0],high:keys[1],assets:inputs.map(({sampleRate,channels,samples})=>({
        rate:sampleRate,channels,frames:samples.length/channels,samples:[]}))};
    const I=kernels(),bad=I.coverage(s,incomplete);
    check(bad!==129,'Session analysis exceeds 190 seconds of gesture material');
    if(bad)throw new RangeError('Perspective does not cover the shared take range for '+takes[bad-1].id);
    // Validate the shared clock with lengths alone. Marshal each distinct
    // PCM buffer only once, immediately before the consuming kernel.
    function attach(indices){
      for(const i of new Set(indices.map(i=>s.mics[i].asset)))s.assets[i].samples=Array.from(inputs[i].samples);
      return s;
    }
    return {I,s,names,perspective,attach};
  }
  function analyze(session,assets){
    const {I,s,names,perspective,attach}=clock(session,assets);
    const {notes,cells}=I.analyze(attach([s.reference]));
    const takes=notes.map(({events:e,loopFit:l},i)=>({...session.takes[i],onsetSample:e.onset,attackEndSample:e.attack,
      releaseSample:e.release<0?null:e.release,...(e.stop>=0&&{releaseEndSample:e.stop}),loop:l.first<0?null:[l.first,l.end]}));
    const report=notes.map(({events,loopFit,offsets,root,...levels},i)=>{
      const {id,key,dynamic,articulation}=session.takes[i];
      return {id,cell:cellId(key,dynamic,articulation),
        offsets:Object.fromEntries(names.map((name,j)=>[name,{asset:session.perspectives[name].asset,...offsets[j]}])),
        release:events.kind,loopError:loopFit.score<0?null:loopFit.score,root:root.hz?root:null,...levels};
    });
    const coverage=cells.map(({key,dynamic,art,takes,...ranges})=>{
      const d=session.dynamics[dynamic].id,articulation=session.articulations[art];
      return {id:cellId(key,d,articulation),articulation,key,dynamic:d,...ranges,takes:takes.map(i=>session.takes[i].id)};
    });
    return {value:copyJSON(plain,{...session,takes}),report:{sampleRate:s.rate,analysisPerspective:perspective,takes:report,cells:coverage}};
  }
  function auditionTakes(session,assets,options={}){
    const {I,s,names,perspective,attach}=clock(session,assets);
    check(fields(options,['takes','sampleRate','gapSeconds'])&&Array.isArray(options.takes)&&int(options.takes.length,1,24),
      'Choose addressed takes and optional perspectives to hear');
    const rows=Array.from(options.takes,row=>{
      const take=session.takes.findIndex(t=>t.id===row?.take),mic=row?.perspective??perspective;
      check(fields(row,['take','perspective'])&&take>=0&&Object.hasOwn(session.perspectives,mic),'Unknown take or perspective');
      return {take,mic:names.indexOf(String(mic))};
    });
    const {sampleRate=s.rate}=options,gap=options.gapSeconds??.22;
    check(int(sampleRate,8000,96000)&&range(gap,0,2),'Invalid gesture audition levels or clock');
    const reel=I.audition(attach(rows.map(x=>x.mic)),rows,sampleRate,gap);
    check(reel.valid,'Gesture audition exceeds the playback budget');
    const clips=reel.levels.map((x,i)=>({id:'source-'+(i+1),...x}));
    const sources=reel.sources.map((x,i)=>{
      const name=options.takes[i].perspective??perspective;
      return {id:clips[i].id,take:options.takes[i].take,perspective:name,asset:session.perspectives[name].asset,...x};
    });
    return {value:{sampleRate,channels:2,samples:Float64Array.from(reel.samples)},report:{sampleRate,targetRmsDb:-23,peakDb:-3,
      gapSamples:reel.gap,sharedGain:reel.gain,clips,sources}};
  }

  function align(session,assets,options={}){
    const {I,s,names,perspective,attach}=clock(session,assets,true);
    const {reference=perspective,maxShiftMs=80,windowMs=24,minCorrelation=.3,correctPolarity=true,
      retainDelaySamples={},channels={},syncSamples}=options??{};
    const limit=Math.round(s.rate*.05);
    check(fields(options,['reference','maxShiftMs','windowMs','minCorrelation','correctPolarity','retainDelaySamples',
      'channels','syncSamples'])&&names.length>=2&&Object.hasOwn(session.perspectives,reference)&&
      range(maxShiftMs,1,250)&&range(windowMs,8,40)&&range(minCorrelation,.15,.95)&&typeof correctPolarity==='boolean'&&
      plain(retainDelaySamples)&&Object.entries(retainDelaySamples).every(([k,v])=>k!==reference&&names.includes(k)&&
        int(v,-limit,limit))&&plain(channels)&&Object.entries(channels).every(([k,c])=>names.includes(k)&&
        int(c,0,s.assets[s.mics[names.indexOf(k)].asset].channels-1))&&
      (syncSamples===undefined||Array.isArray(syncSamples)&&int(syncSamples.length,1,16)&&
        Array.from(syncSamples).every((x,i)=>int(x,0,32e6)&&(!i||x>syncSamples[i-1]))),
      'Choose a reference mic, bounded alignment settings and optional ordered slate samples');
    s.reference=names.indexOf(String(reference));
    s.mics=s.mics.map((x,i)=>({...x,channel:channels[names[i]]??0,retain:retainDelaySamples[names[i]]??0}));
    const {rows,searchSamples,toleranceSamples}=I.align(attach(names.map((_,i)=>i)),syncSamples??[],maxShiftMs,windowMs,minCorrelation,correctPolarity);
    const value=copyJSON(plain,session);
    const perspectives=Object.fromEntries(rows.map(({update,writePolarity,evidence,measuredOffsetSamples,...row},i)=>{
      const key=names[i],out=value.perspectives[key];
      if(update)out.offsetSamples=row.offsetSamples;
      if(writePolarity)out.polarity=row.polarity;
      const items=evidence.map(({id,status,...fields})=>({id:syncSamples?'slate-'+(id+1):session.takes[id].id,status,
        ...(status!=='quiet-reference'&&fields)}));
      return [key,{...row,measuredOffsetSamples:row.votes?measuredOffsetSamples:null,evidence:items}];
    }));
    return {value,report:{reference,sampleRate:s.rate,method:syncSamples?'slate':'take-attacks',searchSamples,
      toleranceSamples,perspectives}};
  }
  function prepareImpulseResponse(impulse,pcm,rate){
    check([1,2].includes(pcm.channels)&&pcm.samples.length>0,'Room response needs a nonempty mono or stereo impulse: '+impulse);
    const frames=pcm.samples.length/pcm.channels;
    check(int(frames,1,Number.MAX_SAFE_INTEGER)&&range(pcm.sampleRate/rate,1/128,16),
      'Invalid impulse slice, predelay or resampling ratio');
    const I=kernels(),plan=I.prepare(frames,Number(pcm.sampleRate),Number(rate));
    check(plan.valid,'Convolution impulse exceeds eight seconds or its PCM budget');
    const {channels,samples}=pcm;
    function block(input,output){
      const source=recording({sampleRate:pcm.sampleRate,channels,samples});
      const result=I.convolve(plan,source,Array.from(input,Number),Array.from(output,Number),output instanceof Float32Array);
      for(let i=0;i<result.length;i++)output[i]=numberValue(result[i]);
      return {impulse,impulseFrames:plan.frames,predelayFrames:0,fftSize:plan.size,partitions:plan.partitions};
    }
    return {tail:plan.tail,cost:plan.cost,block};
  }
  const api={analyze,align,auditionTakes};
  for(const [key,fn] of Object.entries(api))register('instrumentSession.'+key,fn,false);
  register('prepareImpulseResponse',prepareImpulseResponse,false);
  return {...api,validate:clock};
}
