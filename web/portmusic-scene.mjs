const block=1024;
const stems=['timeline','spatial','music','tracks'];
const fields=(row,keys)=>row&&[Object.prototype,null].includes(Object.getPrototypeOf(row))&&
  Object.keys(row).every(k=>keys.includes(k));
const finite=(x,min,max)=>Number.isFinite(x)&&x>=min&&x<=max;
const token=x=>typeof x==='string'&&x.trim()&&x.length<=512;

export function installScene(I,provide,load,original){
  function createSceneAudio(definition,options={}){
    const host=()=>original('studio.createSceneAudio')(definition,options);
    if(!fields(definition,['format','version','sampleRate','gain','tracks','listener'])||
      definition.format!=='ink-studio/scene-audio'||definition.version!==1||typeof options?.resolveAsset!=='function'||
      options.runtime!==undefined)return host();
    const {kit=load('studio.load')(),resolveAsset,worldSoundPacks=[]}=options;
    const K=kit.KIT,T=K.procedural.takeTime;
    const {sampleRate=48000,gain=1,tracks=[]}=definition;
    if(!Number.isSafeInteger(sampleRate)||!finite(sampleRate,8000,192000)||!finite(gain,0,16)||
      !Array.isArray(tracks)||tracks.length>4096)throw new RangeError('Invalid scene soundtrack rate, gain, or track count');
    const rate=[BigInt(sampleRate),1n],sampleOf=p=>T.index(T.roundDown(T.mul(p,rate)));
    const clock=K.timeDomains.take({sampleRate});
    const bed=Array.from(tracks,row=>{
      if(!fields(row,['asset','time','duration','offset','rate','gain','loop','bus'])||!token(row.asset)||row.bus!==undefined||
        !finite(row.offset??0,0,1e9)||!finite(row.rate??1,.001,64)||!finite(row.gain??1,0,16)||
        row.loop!==undefined&&typeof row.loop!=='boolean')throw new TypeError('Invalid soundtrack placement');
      const start=T.read(row.time??0),length=row.duration===undefined?undefined:T.read(row.duration);
      if(T.seconds(start)<0||length&&!(T.seconds(length)>0))
        throw new RangeError('Soundtrack placements need nonnegative start times and positive durations');
      return {...row,stem:'tracks',first:sampleOf(start),end:length&&sampleOf(T.add(start,length))};
    });
    function asset(name){
      const audio=resolveAsset(name);
      if(!audio)throw new RangeError('Missing soundtrack asset '+name);
      return K.procedural.mediaGraph.audio(audio);
    }
    let extended;
    function fallback(){return extended??=host();}
    function render(sequence,settings={},source){
      if(!settings||settings.runtime!==undefined||settings.recordedThrough!==undefined||settings.trace||settings.ambisonic||
         source?.kind==='world')return source?fallback().capture(sequence,{source,...settings}):fallback().render(sequence,settings);
      const start=sampleOf(sequence.startPoint),end=sampleOf(sequence.endPoint),choice=source?.name??'mix';
      const cues=settings.timeline?.audioSchedule(clock)??[],voices=bed.slice();
      for(const c of cues){
        if(!(c.firstSample<end))break;
        if(voices.length>=16384)throw new RangeError('Scene soundtrack exceeds its voice budget');
        voices.push({stem:'timeline',asset:c.cue,first:c.firstSample,end:c.endSample,offset:c.offset,gain:c.gain,rate:c.rate});
      }
      const frames=I.frames(start,end);
      if(!frames)throw new RangeError('Scene soundtrack exceeds its WAV sample budget');
      const buses=Object.fromEntries(stems.map(k=>[k,new Float32Array(frames*2)]));
      const stats=Object.fromEntries(stems.map(k=>[k,{voices:0,peak:0}]));
      const assets=new Map();
      let work=0;
      for(const row of voices){
        if(!I.selected(row.first,row.end??-1,start,end,row.stem,choice))continue;
        if(!assets.has(row.asset))assets.set(row.asset,asset(row.asset));
        const {sampleRate:hz,channels,samples}=assets.get(row.asset);
        if(!samples.length)continue;
        const {offset=0,rate=1,gain:volume=1}=row;
        const p=I.placement({first:row.first,end:row.end??-1,offset:+offset,rate:+rate,gain:+volume,looped:!!row.loop},
          hz,channels,samples.length,sampleRate,start,end,gain);
        if(p.last<=p.first)continue;
        if((work+=p.work)>240e6)throw new RangeError('Scene soundtrack exceeds its mixing work budget');
        stats[row.stem].voices++;
        const bus=buses[row.stem];
        for(let at=p.first;at<p.last;at+=block){
          const n=Math.min(block,p.last-at),points=I.positions(p,at,n,channels);
          const data=new Float64Array(2*n*channels);
          let j=0;
          for(const {a,b} of points){
            for(let c=0;c<channels;c++)data[j++]=a<0?0:samples[a+c];
            for(let c=0;c<channels;c++)data[j++]=b<0?0:samples[b+c];
          }
          const i=2*(at-start);
          bus.set(I.mix(bus.subarray(i,i+n*2),data,points,channels,p.gain),i);
        }
      }
      const sum=new Float32Array(frames*2);
      let peak=0;
      for(let i=0;i<sum.length;i+=block){
        const slice=sum.subarray(i,i+block);
        for(const k of stems){
          if(!stats[k].voices)continue;
          const result=I.add(slice,buses[k].subarray(i,i+block),stats[k].peak);
          stats[k].peak=result.peak;
          slice.set(result.values);
        }
        peak=I.peak(slice,peak);
      }
      const headroom=I.headroom([peak,...stems.map(k=>stats[k].peak)]);
      const report={sampleRate,channels:2,firstSample:start,endSample:end,frames,headroom,peak,stems:stats};
      if(worldSoundPacks.length)report.worldSoundPacks=worldSoundPacks;
      function scaled(samples){
        if(headroom<1)for(let i=0;i<samples.length;i+=block)
          samples.set(I.scale(samples.subarray(i,i+block),headroom),i);
        return {samples,channels:2,sampleRate};
      }
      if(source)return {value:scaled(sum),report};
      const encode=load('studio.encodeWav');
      const waves=Object.fromEntries(Object.entries({...buses,mix:sum}).map(([k,v])=>[k,encode(scaled(v),{encoding:'pcm24'})]));
      return {waves,report};
    }
    return Object.freeze({sampleRate,soundFamilies:Object.freeze([]),asset,tempoMap:undefined,
      render:(sequence,settings)=>render(sequence,settings),
      prepareDelivery(){throw new TypeError('Scene delivery needs post routing to the named roles');},
      capture(sequence,{source,...settings}={}){
        if(!fields(source,['kind','name','by'])||!token(source.name)||
          !(source.kind==='stem'?['mix',...stems].includes(source.name)&&source.by===undefined:
          source.kind==='world'&&['emitter','cue'].includes(source.by)))
          throw new TypeError('Select a soundtrack stem, named world emitter, or world cue');
        return render(sequence,settings,source);
      }});
  }
  provide('studio.createSceneAudio',createSceneAudio,{partial:true});
}
