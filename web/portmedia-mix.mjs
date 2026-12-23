import {installAudition} from './portmedia-audition.mjs';
const check=(v,msg)=>{if(!v)throw new RangeError(msg);};
const base='KIT.procedural.mediaGraph.';
const services=['atmosphere.reference','atmosphere.render','atmosphere.audition','sampleInstrument.build'];
const operations=['music.renderAtmosphere','music.auditionAtmosphere','audio.buildSampleInstrument',
  'music.prioritizeListeningQuestions','music.renderTransitions'];
export const mixPaths=[...services,...operations.map(x=>'operations.'+x.replace('.','%2E')+'.run')];
export function installMix({kernels,load,T,register,id,range,int,plain,audio,bank,validate}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const media=key=>load(base+key);
  const music=key=>load('KIT.procedural.'+key);
  const kinds=['bed','call','gesture'];
  function reference(score,performance){
    const {samples,sampleRate,channels}=audio(score);
    check(plain(performance),'Atmosphere reference needs a performed event table or report');
    const map=performance.arrangement?.score?.tempoMap;
    const plan=kernels().reference(samples.length,channels,plain(performance.events),!!map);
    return {sampleRate,frames:plan.frames,events:[performance,performance.events][plan.events],...(plan.map&&{map})};
  }
  function dryScore(score,clock){
    const pcm=audio(score);
    check(pcm.sampleRate===clock.sampleRate&&kernels().valid_dry(pcm.samples.length,pcm.channels,clock.frames),
      'Atmosphere plan needs the original score clock and length');
    return pcm;
  }
  const stereo=(sampleRate,frames)=>({sampleRate,channels:2,samples:new Float64Array(frames*2)});
  const read=(data,b)=>Array.from(data.subarray(b.offset,b.stop));
  function arrangement(source,assets,stems){
    check(fields(source,['format','version','sampleRate','frames','seed','map','layers'])&&source.format==='ink-studio/atmosphere-plan'&&
      source.version===1&&int(source.sampleRate,8000,96000)&&int(source.frames,1,4320000)&&
      Array.isArray(source.layers)&&int(source.layers.length,1,16)&&plain(assets),'Invalid atmosphere plan');
    const {sampleRate,frames}=source,mix=stereo(sampleRate,frames),gains={},I=kernels();
    const grouped=stems?Object.fromEntries(kinds.map(k=>[k,stereo(sampleRate,frames)])):{};
    for(const layer of source.layers){
      check(id(layer?.id)&&!Object.hasOwn(gains,layer.id)&&kinds.includes(layer.kind)&&range(layer.trimDb,-72,12)&&
        Array.isArray(layer.range)&&layer.range.length===2&&int(layer.range[0],0,frames-1)&&
        int(layer.range[1],layer.range[0]+1,frames)&&layer.mixer?.sampleRate===sampleRate&&
        layer.mixer.end?.samples===layer.range[1]&&layer.mixer.tail==='cut','Atmosphere layer mixer needs the same sample clock');
      if(!layer.mixer.strips?.out?.clips?.length){gains[layer.id]=1;continue;}
      const {value,report}=media('mixer.render')(layer.mixer,assets);
      gains[layer.id]=report.headroom;
      const stem=grouped[layer.kind]?.samples;
      for(const b of I.blocks(layer.range[0],value.samples.length/2,2)){
        const out=I.layer(read(value.samples,b),read(mix.samples,b),stem?read(stem,b):[],layer.trimDb);
        mix.samples.set(out.mix,b.offset);
        if(stem)stem.set(out.stem,b.offset);
      }
    }
    return {mix,gains,stems:grouped};
  }
  function sum(dry,wet,first,end){
    const out=stereo(wet.sampleRate,end-first),I=kernels();
    const blocks=I.blocks(first,end,2);
    I.blocks(first,end,dry.channels).forEach((b,i)=>{
      const input=Array.from(dry.samples.slice(b.offset,b.stop));
      out.samples.set(I.combine(input,read(wet.samples,blocks[i]),dry.channels===1),b.source);
    });
    return out;
  }
  function normalize(rows){
    const I=kernels();
    let peak=0;
    for(const {samples} of rows)for(const b of I.blocks(0,samples.length/2,2))peak=I.peak(read(samples,b),peak);
    const headroom=I.headroom(peak);
    if(headroom<1)for(const {samples} of rows)for(const b of I.blocks(0,samples.length/2,2))
      samples.set(I.scale(read(samples,b),headroom),b.offset);
    return headroom;
  }
  function render(source,score,assets,options={}){
    check(fields(options,['stems'])&&(options.stems===undefined||typeof options.stems==='boolean'),'Invalid atmosphere render options');
    const dry=dryScore(score,source),{mix,gains,stems}=arrangement(source,assets,options.stems);
    const value=sum(dry,mix,0,source.frames),headroom=normalize([value,mix,...Object.values(stems)]);
    return {value,atmosphere:mix,stems,report:{sampleRate:source.sampleRate,frames:source.frames,headroom,layerHeadroom:gains}};
  }
  function bounds(source,span={}){
    const clock=music('musicTiming.compile')(source.map),rate=T.read(source.sampleRate);
    function frame(value){
      const x=typeof value==='number'?{seconds:value}:value;
      let time;
      if(music('musicTiming.isPosition')(x))time=clock.resolve(x);
      else {
        check(fields(x,['samples','seconds'])&&Object.keys(x).length===1,'A mixer position needs samples, seconds, or a musical address');
        if(x.samples!==undefined){
          check(int(x.samples,0,source.sampleRate*3600),'Mixer position needs an integer sample address');
          return x.samples;
        }
        time=T.read(x.seconds);
        check(range(T.seconds(time),0,3600),'Mixer position is outside the seconds range');
      }
      return T.index(T.roundDown(T.mul(time,rate)));
    }
    const first=span.from===undefined?0:frame(span.from),end=span.to===undefined?source.frames:frame(span.to);
    check(int(first,0,source.frames-1)&&int(end,first+1,source.frames),'Atmosphere range is outside the score');
    return [first,end];
  }
  function audition(source,score,assets,settings,options){
    check(fields(options,['variants','range','levels'])&&Array.isArray(options.variants)&&int(options.variants.length,1,8)&&
      fields(options.range??{},['from','to'])&&fields(options.levels??{},['targetRmsDb','peakDb','gapSeconds','maxGainDb']),
      'Invalid atmosphere audition options');
    const plan=media('atmosphere.plan'),original=plan(source,assets,settings),dry=dryScore(score,original),I=kernels();
    const span=bounds(source,options.range??{});
    check(I.range_ok(...span,original.frames,original.sampleRate,options.variants.length),
      'Atmosphere audition exceeds its budget. Choose a shorter passage or fewer variants');
    const ids=new Set(),variants=[],known=new Set(settings.layers.map(x=>x.id));
    const clips=options.variants.map(choice=>{
      check(fields(choice,['id','layers','muted'])&&id(choice.id)&&plain(choice.layers??{})&&
        (choice.muted===undefined||typeof choice.muted==='boolean'),'Invalid atmosphere audition variant');
      check(Object.entries(choice.layers??{}).every(([k,v])=>known.has(k)&&fields(v,['density','trimDb'])),
        'Variant layers can change density or trim on known layers');
      check(!ids.has(choice.id),'Atmosphere audition variant IDs must be distinct');
      ids.add(choice.id);
      const planned=Object.keys(choice.layers??{}).length?plan(source,assets,{...settings,
        layers:settings.layers.map(row=>({...row,...choice.layers[row.id]}))}):original;
      const mix=choice.muted?stereo(original.sampleRate,original.frames):arrangement(planned,assets,false).mix;
      variants.push({id:choice.id,muted:choice.muted??false,layers:planned.layers.map(({id,kind,clips,quietWindows})=>
        ({id,kind,clips:I.included(clips,...span,choice.muted??false).map(i=>clips[i]),quietWindows}))});
      return {id:choice.id,value:sum(dry,mix,...span)};
    });
    const headroom=normalize(clips.map(row=>row.value));
    const result=media('gestureBank.audition')(clips,{...options.levels,sampleRate:source.sampleRate,levelMatch:'shared'});
    return {value:result.value,report:{...result.report,sourceRange:span,headroom,variants}};
  }
  function build(assets,recipe){
    check(fields(recipe,['analysis','env','zones'])&&Array.isArray(recipe.zones)&&int(recipe.zones.length,1,48),
      'Give the instrument at least one labeled key zone');
    const {takes}=media('sampleInstrument.analyze')(assets,recipe.analysis),I=kernels();
    const names=new Set(),details=[],jobs=[],zones=[];
    const note=x=>int(x,0,127)?x:I.note(music('musicHarmony.midi')(x));
    let size=0;
    for(const row of recipe.zones){
      check(fields(row,['id','label','low','high','takes','root','roots','velocity','articulation','gain','shape'])&&
        id(row.id)&&!names.has(row.id)&&typeof(row.label??row.id)==='string'&&(row.label??row.id).trim()&&
        (row.label??row.id).length<=120&&Array.isArray(row.takes)&&int(row.takes.length,1,16)&&
        new Set(row.takes).size===row.takes.length&&row.takes.every(k=>Object.hasOwn(takes,k))&&
        plain(row.shape??{})&&plain(row.roots??{})&&Object.keys(row.roots??{}).every(k=>row.takes.includes(k))&&
        (row.articulation===undefined||id(row.articulation)),'Invalid instrument zone, take or articulation');
      names.add(row.id);
      const low=note(row.low),high=note(row.high),firstZone=zones.length;
      check(int(low,0,127)&&int(high,0,127)&&I.zone_ok(low,high,firstZone),'Instrument exceeds its keyed zone budget');
      const roots=Object.fromEntries(row.takes.map(k=>{
        const raw=Object.hasOwn(row.roots??{},k)?row.roots[k]:row.root;
        const root=raw===undefined?takes[k].root?.midi??null:raw===null||range(raw,0,127)?raw:music('musicHarmony.midi')(raw);
        return [k,root];
      }));
      const duration=row.shape?.duration??1,cents=row.shape?.pitchCents??0;
      const error='Choose a valid duration or narrow the zone around its source root';
      check(range(duration,.5,2)&&Number.isFinite(cents),error);
      const data=row.takes.map(k=>{
        const t=takes[k];
        return {frames:t.frames,channels:t.channels,protected_frames:t.protectedFrames,hz:t.root?.hz??0,root:roots[k]??-1};
      });
      const plan=I.zone(low,high,data,duration,cents,size,jobs.length);
      check(plan.issue!==1,error);
      check(!plan.issue,'Baked instrument exceeds its audio budget');
      size=plan.size;
      for(const file of plan.files){
        const {key,take,mode,hz,attack,pitch}=file;
        const name=row.takes[take],asset='zone-'+(details.length+1)+'-key-'+key+'-take-'+(take+1);
        if(take===0)zones.push({low:key,high:key,root:key,samples:[],
          ...(row.velocity!==undefined&&{velocity:row.velocity}),...(row.articulation!==undefined&&{articulation:row.articulation}),
          ...(row.gain!==undefined&&{gain:row.gain})});
        zones.at(-1).samples.push(asset);
        jobs.push({asset,source:name,key,zone:row.id,options:{attackFrames:attack,fundamentalHz:hz,mode,...row.shape,pitchCents:pitch}});
      }
      details.push({id:row.id,label:row.label??row.id,low,high,takes:row.takes,roots,firstZone,
        ...(row.articulation!==undefined&&{articulation:row.articulation})});
    }
    const baked={},files=[];
    for(const {options,...job} of jobs){
      const {value,report}=media('shapeInstrumentSample')(assets[job.source],options);
      baked[job.asset]=value;
      files.push({...job,processing:report});
    }
    const value={type:'sample',zones,...(recipe.env!==undefined&&{env:recipe.env})};
    music('musicInstruments.compile')(value,baked);
    return {value,assets:baked,report:{takes,zones:details,files}};
  }
  function prioritize({source,questions,plan,memory,assets,options}){
    const values=[null,plan];
    const slots=kernels().plans(questions.map(row=>row.plan==null?0:values.push(row.plan)-1),1);
    const requests=questions.map((row,i)=>({...row,plan:values[slots[i]]}));
    const {report,tests}=music('musicProduction.critique.prioritize')(source,requests,memory,assets,options);
    return {value:report,tests};
  }
  function transitions({sources,timeline,intents,assets,options,worldEvents}){
    if(worldEvents.length){
      const values=[],slot=x=>values.push(x)-1;
      const rows=kernels().events([...(options.world?.events??[])].map(slot),[...worldEvents].map(slot));
      options={...options,world:{...options.world,events:rows.map(i=>values[i])}};
    }
    return music('musicProduction.renderTimeline')(sources,timeline,intents,assets,options);
  }
  installAudition({kernels,media,music,fields,plain,id,int,range,register,bank,audio,T,sum,normalize,stereo,validate});
  const implementations=[reference,render,audition,build,({source,score,assets,options})=>render(source,score,assets,options),
    ({source,score,assets,settings,options})=>audition(source,score,assets,settings,options),
    ({assets,source})=>build(assets,source),prioritize,transitions];
  mixPaths.forEach((path,i)=>register(path,implementations[i],path!=='atmosphere.reference'));
  return {atmosphereReference:({score,performance})=>({value:reference(score,performance)})};
}
