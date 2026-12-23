import {models,coordinates,gestureOperations,vocabulary} from './portmedia-models.mjs';
import {numberValue} from './numeric-values.mjs';

const units=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
const text=s=>typeof s==='string'&&s.trim().length>0&&s.length<=512;
const takeId=x=>typeof x==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const descriptorFields=['version',...Object.keys(coordinates),'root','peak','rms'];
const filterNames=['session','take','material','articulation','tag','perspective','origin','license'];
const fold=v=>String(v??'').trim().toLowerCase();
const defaults={lowHz:55,highHz:1100,threshold:.18,attackMs:32,probeRate:8000,windowMs:30,hopMs:18};
const parameterSlots=Object.fromEntries(Object.values(models).flatMap(m=>Object.keys(m.parameters).map(k=>[k,0])));
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};

export function installBank({I,register,op,plain,int,range,audio,transientSettings}){
  const fields=(o,keys)=>plain(o)&&Object.keys(o).every(k=>keys.includes(k));
  function input(source){
    const pcm=audio(source);
    check(I.instrument_input(pcm.sampleRate,pcm.channels,pcm.samples.length),
      'Use a mono or stereo slice up to 15 seconds at 8 to 96 kHz');
    return pcm;
  }
  function synthesizeGesture(options={}){
    check(fields(options,['model','sampleRate','seed','duration','parameters','room'])&&Object.hasOwn(models,options.model),
      'Choose the breath, scrape or metal gesture model');
    const {model,sampleRate=24000,seed=0,parameters={},room=0}=options;
    const spec=models[model],duration=options.duration??spec.duration;
    check(int(sampleRate,8000,96000)&&Number.isSafeInteger(seed)&&range(duration,.04,5)&&range(room,0,1)&&
      fields(parameters,Object.keys(spec.parameters)),'Invalid gesture synthesis options');
    const state=Object.fromEntries(Object.entries(spec.parameters).map(([key,[fallback,min,max]])=>{
      const x=parameters[key]??fallback;
      check(range(x,min,max),'Invalid gesture parameter '+key);
      return [key,x];
    }));
    const frames=I.frames_for(sampleRate,duration);
    const data=I.synthesize(String(model),units(model),seed,{...parameterSlots,...state,rate:sampleRate,frames},room);
    const value={sampleRate,channels:1,samples:Float64Array.from(data.direct)};
    const perspectives={direct:value};
    if(room)perspectives.room={sampleRate,channels:2,samples:Float64Array.from(data.room)};
    return {value,perspectives,report:{version:1,model,sampleRate,seed,duration,parameters:state,room,frames}};
  }
  function detection(pcm,settings){
    const {name,take,...plan}=transientSettings(pcm,settings);
    return {...plan,take:take.map(c=>c==='mix'?pcm.channels:c)};
  }
  function checkAttacks(count){
    if(count>4096)throw new TypeError('Expected a bounded version 1 musical event track');
  }
  function take(pcm,settings){
    const {sampleRate,channels,samples}=pcm;
    check(fields(settings,[...Object.keys(defaults),'detect'])&&range(settings.lowHz??55,35,4000)&&
      range(settings.highHz??1100,300,8000)&&range(settings.probeRate??8000,8000,24000)&&range(settings.windowMs??30,8,80)&&
      range(settings.hopMs??18,4,50)&&range(settings.threshold??.18,.04,.3)&&range(settings.attackMs??32,0,180),
      'Invalid pitch analysis or attack settings');
    const options=Object.fromEntries(Object.entries(defaults).map(([k,v])=>[k,settings[k]===undefined?v:Number(settings[k])]));
    check(I.pitch_bounds(sampleRate,options.probeRate,options.highHz,options.lowHz),'Pitch bounds need to fit the analysis sampling rate');
    const {analysis:row,attacks}=I.analyze_take(Array.from(samples),sampleRate,channels,options,detection(pcm,settings.detect??{}));
    checkAttacks(attacks.length);
    return {sampleRate,channels,frames:samples.length/channels,root:row.root.hz?row.root:null,voicedFraction:row.voicedFraction,
      peak:row.peak,peakRms:row.peakRms,protectedFrames:row.protectedFrames,pitchTrack:row.pitchTrack,
      attacks:attacks.map(({sample,strength})=>({id:'hit-'+sample,sample,strength})),noisy:row.noisy};
  }
  function analyze(assets,options={}){
    check(plain(assets)&&int(Object.keys(assets).length,1,24)&&Object.keys(assets).every(takeId),
      'A sample instrument needs one to 24 named takes');
    let total=0;
    const takes=Object.fromEntries(Object.entries(assets).map(([name,source])=>{
      const pcm=input(source);
      total+=pcm.samples.length/pcm.channels/pcm.sampleRate;
      check(total<=90,'Sample bank analysis exceeds 90 seconds of source audio');
      return [name,take(pcm,options)];
    }));
    return {takes};
  }
  function describe(source){
    const pcm=input(source),{samples,channels,sampleRate}=pcm,data=Array.from(samples);
    const {full:{peak,rms},analysis,attacks,features:d}=I.describe_take(data,sampleRate,channels,defaults,detection(pcm));
    checkAttacks(attacks);
    const {voicedFraction}=analysis,root=analysis.root.hz?analysis.root:null;
    return {version:1,duration:d.duration,pitchMotion:Number.isNaN(numberValue(d.pitchMotion))?null:d.pitchMotion,
      tailRoughness:d.tailRoughness,voicedFraction,brightness:d.brightness,tailLevel:d.tailLevel,attackRate:d.attackRate,root,peak,rms};
  }
  function audition(rows,options={}){
    check(Array.isArray(rows)&&int(rows.length,1,32)&&fields(options,
      ['sampleRate','targetRmsDb','peakDb','gapSeconds','maxGainDb','levelMatch']),'Invalid gesture audition');
    const {sampleRate=rows[0]?.value?.sampleRate,targetRmsDb=-23,peakDb=-3,gapSeconds=.28,maxGainDb=24,levelMatch='individual'}=options;
    check(int(sampleRate,8000,96000)&&range(targetRmsDb,-48,-10)&&range(peakDb,-12,-1)&&range(gapSeconds,0,2)&&
      range(maxGainDb,0,36)&&['individual','shared'].includes(levelMatch),'Invalid gesture audition levels or clock');
    const spans=[];
    let plan;
    const sources=rows.map(row=>{
      check(fields(row,['id','value'])&&text(row.id),'Audition clip needs an ID and audio');
      const source=input(row.value);
      spans.push({rate:source.sampleRate,frames:source.samples.length/source.channels});
      plan=I.reel(spans,sampleRate,gapSeconds);
      check(plan.valid,'Gesture audition exceeds the playback budget');
      return source;
    });
    const samples=new Float64Array(plan.frames*2),chunk=32768;
    const levels=sources.map((source,i)=>{
      const {startSample,endSample,step}=plan.clips[i],{samples:pcm,channels}=source;
      let power=0,peak=0;
      for(let j=0;j<endSample-startSample;j+=chunk){
        const count=Math.min(chunk,endSample-startSample-j);
        const {first,end}=I.read_range(step,j,count,pcm.length/channels);
        const data=Array.prototype.slice.call(pcm,first*channels,end*channels);
        const out=I.playback(data,channels,step,j,count,first,power,peak);
        samples.set(out.samples,2*(startSample+j));
        power=out.power;
        peak=out.peak;
      }
      return {power,peak};
    });
    const shared=levelMatch==='shared';
    const result=I.audition_levels(plan.clips,levels,maxGainDb,targetRmsDb,peakDb,shared);
    const clips=result.clips.map(({startSample,endSample,gain,peak,rms},i)=>{
      for(let j=startSample*2;j<endSample*2;j+=chunk){
        const part=samples.subarray(j,Math.min(j+chunk,endSample*2));
        part.set(I.adjust(Array.from(part),gain,false));
      }
      return {id:rows[i].id,startSample,endSample,gain,peak,rms};
    });
    return {value:{sampleRate,channels:2,samples},report:{sampleRate,targetRmsDb,peakDb,gapSamples:plan.gap,
      ...(shared&&{sharedGain:result.sharedGain}),clips}};
  }
  // Decode the phrase vocabulary at the string boundary before merging
  // explicit query fields. All corpus filtering, scoring and sorting use Ink.
  function phrase(source){
    check(text(source),'Enter a descriptor query or a JSON search');
    let words=source.toLowerCase().replace(/[.,]/g,' ');
    const filters={},targets={};
    for(const pattern of vocabulary){
      const matches=Array.from(words.matchAll(pattern));
      check(matches.length<=1,'A gesture phrase can set each descriptor or articulation once');
      if(!matches.length)continue;
      const word=matches[0][1],{key,value,weight}=I.gesture_hint(word);
      if(weight)targets[key]={value,weight};
      else filters[key]=word;
      words=words.replace(pattern,' ');
    }
    check(!words.replace(/\b(a|an|the|with|and|find)\b/g,'').trim()&&(Object.keys(targets).length||Object.keys(filters).length),
      'Unknown gesture query terms. Use JSON descriptor targets and filters.');
    return {filters,targets};
  }
  function search(entries,options={}){
    check(Array.isArray(entries)&&entries.length<=16384,'Gesture search supports up to 16384 slices');
    check(fields(options,['phrase','filters','targets','offset','limit'])&&(options.phrase===undefined||typeof options.phrase==='string')&&
      fields(options.filters??{},filterNames)&&fields(options.targets??{},Object.keys(coordinates))&&
      int(options.limit??12,1,100)&&int(options.offset??0,0,16384),'Invalid gesture search options');
    const shorthand=options.phrase===undefined?{}:phrase(options.phrase);
    const filters={...shorthand.filters,...options.filters},filterKeys=Object.keys(filters);
    check(Object.values(filters).every(text),'Invalid gesture search filter');
    const targets=Object.fromEntries(Object.entries({...shorthand.targets,...options.targets}).map(([key,setting])=>{
      const [lo,hi,scale]=coordinates[key],plan=typeof setting==='number'?{value:setting}:setting;
      check(fields(plan,['value','weight','tolerance'])&&range(plan.value,lo,hi)&&range(plan.weight??1,.01,100)&&
        range(plan.tolerance??scale,.0001,1000),'Invalid target for '+key);
      return [key,{value:plan.value,weight:plan.weight??1,tolerance:plan.tolerance??scale}];
    }));
    const names=Object.keys(targets),ids=new Set();
    const corpus=Array.from(entries,entry=>{
      const d=entry?.descriptors;
      check(plain(entry)&&text(entry.id)&&!ids.has(entry.id)&&fields(d,descriptorFields)&&d.version===1&&
        [entry.tags,entry.perspectives].every(a=>a===undefined||Array.isArray(a)&&a.every(text))&&
        Object.entries(coordinates).every(([k,[lo,hi]])=>k==='pitchMotion'&&d[k]===null||range(d[k],lo,hi)),
        'Invalid or duplicate acoustic index entry');
      ids.add(entry.id);
      return {id:units(entry.id),values:names.map(k=>d[k]??NaN),fields:filterKeys.map(k=>
        k==='tag'?Array.from(entry.tags??[],fold):k==='perspective'?Array.from(entry.perspectives??[],fold):[fold(entry[k])])};
    });
    const {offset=0,limit=12}=options;
    const {total,items}=I.search_bank(corpus,Object.values(filters).map(fold),Object.values(targets),Number(offset),Number(limit));
    return {total,items:items.map(({index,distance,distances})=>({...entries[index],distance,
      distances:Object.fromEntries(names.map((name,i)=>[name,distances[i]]))})),query:{filters,targets}};
  }
  const api={synthesizeGesture,sampleInstrument:{analyze},gestureBank:{describe,search,audition}};
  register('synthesizeGesture',synthesizeGesture,false);
  register('sampleInstrument.analyze',analyze,false);
  for(const [key,fn] of Object.entries(api.gestureBank))register('gestureBank.'+key,fn,false);
  gestureOperations(op,api);
  return {input,analyze,detection,checkAttacks,takeId,synthesizeGesture};
}
