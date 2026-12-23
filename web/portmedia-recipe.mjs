import {limits,durations,defaults,locks as lockFields,recipeOperations} from './portmedia-patches.mjs';

const format='ink-studio/sound-recipe',mutationFormat='ink-studio/sound-mutation';
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const attackError='Attack needs to fit inside every layer. Shorten the attack or increase the duration.';
const keys=Object.keys(limits);
const id=s=>typeof s==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(s)&&!['constructor','prototype','__proto__'].includes(s);
function encoded(parts){
  const text=JSON.stringify(parts);
  return Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
}
function timing(recipe){
  const {family,render,shape,synth}=recipe;
  return {family,rate:render.sampleRate,reference:shape?.attackReferenceDuration??render.duration,
    positions:synth?.retrigger?.positions??[0],gate:synth?.retrigger?.gate??1};
}
function parameters({pitchSweep,pitchSteps,pulseWidth,noise,filter,punch}={}){
  return {motion:{enabled:!!(pitchSweep||pitchSteps),start:pitchSweep?.fromSemitones??0,stop:pitchSweep?.toSemitones??0,
    curve:pitchSweep?.curve??1,steps:pitchSteps??[{at:0,semitones:0}],width:pulseWidth??0},
    color:noise?.color??'white',level:noise?.level??0,filter:filter?.type??'',fromHz:filter?.fromHz??1,toHz:filter?.toHz??1,
    punch:punch?.amount??0,decayMs:punch?.decayMs??1};
}
export function installRecipe({kernels,register,op,plain,int,range}){
  const fields=(v,names)=>plain(v)&&Object.keys(v).every(k=>names.includes(k));
  function shapeOf(raw,duration){
    check(fields(raw,[...Object.keys(defaults),'attackReferenceDuration']),'Unknown sound recipe shape control');
    const shape={...defaults,attackReferenceDuration:duration,...raw};
    check(range(shape.attackReferenceDuration,...limits.duration),'Invalid attack reference duration');
    for(const key of Object.keys(defaults))check(range(shape[key],...limits[key]),'Invalid sound recipe shape control '+key);
    return shape;
  }
  function controls(raw,rate){
    check(fields(raw,['pitchSweep','pitchSteps','pulseWidth','retrigger','noise','filter','punch']),'Unknown one-shot synth control');
    const {pitchSweep,pitchSteps,pulseWidth,retrigger,noise,filter,punch}=raw,synth={};
    if(pitchSweep!==undefined){
      check(fields(pitchSweep,['fromSemitones','toSemitones','curve']),'Invalid one-shot pitch sweep');
      const {fromSemitones=0,toSemitones=0,curve=1}=pitchSweep;
      check(range(fromSemitones,-24,24)&&range(toSemitones,-24,24)&&range(curve,.25,4),
        'Pitch sweep requires offsets of up to 24 semitones and a curve from 0.25 to 4');
      synth.pitchSweep={fromSemitones,toSemitones,curve};
    }
    if(pitchSteps!==undefined){
      check(Array.isArray(pitchSteps)&&int(pitchSteps.length,1,32),'Use one to 32 pitch steps');
      synth.pitchSteps=Array.from(pitchSteps,(row,i)=>{
        check(fields(row,['at','semitones'])&&range(row.at,0,1)&&row.at<1&&
          (i?row.at>pitchSteps[i-1].at:row.at===0)&&range(row.semitones,-24,24),
          'Pitch steps need increasing positions starting at zero and offsets of up to 24 semitones');
        return {at:row.at,semitones:row.semitones};
      });
    }
    if(pulseWidth!==undefined){
      check(range(pulseWidth,.05,.95),'Pulse width must be between 0.05 and 0.95');
      synth.pulseWidth=pulseWidth;
    }
    if(retrigger!==undefined){
      check(fields(retrigger,['positions','gate']),'Invalid one-shot retrigger');
      const {positions,gate=.8}=retrigger;
      check(Array.isArray(positions)&&int(positions.length,2,16)&&range(gate,.1,1),
        'Use two to 16 retrigger positions and a gate from 0.1 to 1');
      check(Array.from(positions).every((x,i)=>range(x,0,1)&&x<1&&(i?x>positions[i-1]:x===0)),
        'Retrigger positions must increase from zero and stay below one');
      synth.retrigger={positions:[...positions],gate};
    }
    if(noise!==undefined){
      check(fields(noise,['color','level']),'Invalid one-shot noise');
      const {color='white',level=.4}=noise;
      check(['white','pink','brown'].includes(color)&&range(level,0,1),'Invalid one-shot noise color or level');
      synth.noise={color,level};
    }
    if(filter!==undefined){
      check(fields(filter,['type','fromHz','toHz']),'Invalid one-shot filter sweep');
      const {type='lowpass',fromHz,toHz}=filter;
      check(['lowpass','highpass'].includes(type)&&range(fromHz,20,rate*.49)&&range(toHz,20,rate*.49),
        'Filter sweep cutoffs must be between 20 Hz and 49% of the render rate');
      synth.filter={type,fromHz,toHz};
    }
    if(punch!==undefined){
      check(fields(punch,['amount','decayMs']),'Invalid one-shot envelope punch');
      const {amount=1,decayMs=24}=punch;
      check(range(amount,0,3)&&range(decayMs,1,120),'Invalid punch amount or decay time');
      synth.punch={amount,decayMs};
    }
    return synth;
  }
  function insert(raw,rate){
    check(fields(raw,['type','rateHz','bits','interpolation','wet'])&&(raw.type===undefined||raw.type==='retro-sampler'),
      'Expected a retro-sampler insert');
    const {rateHz=rate,bits=0,interpolation='hold',wet=1}=raw;
    check(range(rateHz,100,rate)&&(bits===0||int(bits,2,24))&&['hold','linear','cubic'].includes(interpolation)&&range(wet,0,1),
      'Invalid retro capture rate, bit depth, interpolation or wet level');
    return {type:'retro-sampler',rateHz,bits,interpolation,wet};
  }
  function normalize(source){
    check(fields(source,['format','version','id','family','seed','render','shape','synth','retro'])&&
      source.format===format&&source.version===1&&typeof source.family==='string'&&Object.hasOwn(durations,source.family)&&
      (source.id===undefined||id(source.id))&&Number.isSafeInteger(source.seed),
      'Expected a version 1 sound recipe with a known family and an integer seed');
    const {family,seed,render:settings={}}=source;
    check(fields(settings,['sampleRate','duration','peak','encoding']),'Invalid sound recipe render settings');
    check((settings.sampleRate===undefined||int(settings.sampleRate,8000,96000))&&
      (settings.duration===undefined||range(settings.duration,.04,4))&&(settings.peak===undefined||range(settings.peak,.01,1))&&
      (settings.encoding===undefined||['pcm16','pcm24','float32'].includes(settings.encoding)),
      'Sound recipes need a bounded duration, sample rate, peak and WAV encoding');
    const recipe=kernels().header(family,source.id??'',seed,settings.sampleRate??0,settings.duration??0,settings.peak??0,settings.encoding??'');
    const {sampleRate,duration}=recipe.render;
    if(source.shape!==undefined)recipe.shape=shapeOf(source.shape,duration);
    if(source.synth!==undefined)recipe.synth=controls(source.synth,sampleRate);
    if(source.retro!==undefined)recipe.retro=insert(source.retro,sampleRate);
    if(recipe.shape||recipe.synth?.retrigger)
      check(kernels().fits(timing(recipe),duration,recipe.shape?.attack??1,false),attackError);
    return recipe;
  }
  function mutate(source,options={}){
    const base=normalize(source),{family,render}=base;
    check(fields(options,['format','version','seed','count','locks','bounds'])&&
      (options.format===undefined||options.format===mutationFormat)&&(options.version===undefined||options.version===1),
      'Expected version 1 sound mutation settings');
    const {seed=base.seed,count=8,locks=[],bounds:authored}=options;
    check(Number.isSafeInteger(seed)&&int(count,1,32),'Sound mutation needs an integer seed and 1 to 32 variations');
    check(Array.isArray(locks)&&locks.length<=3&&new Set(locks).size===locks.length&&
      Array.from(locks).every(k=>typeof k==='string'&&Object.hasOwn(lockFields,k)),
      'Sound mutation locks must be unique pitchContour, duration, or attack values');
    check(authored===undefined||fields(authored,keys),'Unknown sound mutation bound');
    const shape=base.shape??{...defaults,attackReferenceDuration:render.duration};
    const pinned=new Set(locks.flatMap(k=>lockFields[k]));
    const specs=keys.map(key=>{
      const value=shape[key]??render[key],custom=authored!==undefined&&Object.hasOwn(authored,key);
      const b=custom?authored[key]:[value,value];
      check(Array.isArray(b)&&b.length===2&&range(b[0],...limits[key])&&range(b[1],b[0],limits[key][1]),
        'Invalid sound mutation bound '+key);
      check(!pinned.has(key)||!authored||range(value,...b),'Sound mutation bound excludes locked '+key);
      return {value,pinned:pinned.has(key),custom,lo:b[0],hi:b[1]};
    });
    const salts=Array.from({length:count},(_,i)=>keys.map(k=>encoded([mutationFormat,1,seed,base.seed,family,i,k])));
    const result=kernels().mutate(timing(base),specs,render.duration,shape.attack,!!authored,salts);
    check(result.valid,attackError);
    const bounds=Object.fromEntries(result.bounds.map(({lo,hi},i)=>[keys[i],[lo,hi]]));
    const value=result.values.map((row,i)=>{
      const {duration,peak,...variation}=Object.fromEntries(keys.map((k,j)=>[k,row[j]]));
      return normalize({...base,id:kernels().variant_id(base.id,i),render:{...render,duration,peak},shape:{...shape,...variation}});
    });
    return {value,plan:{recipe:base,settings:{format:mutationFormat,version:1,seed,count,locks:[...locks],bounds}}};
  }
  function render(source){
    const recipe=normalize(source),{family,seed,render:{sampleRate,duration,peak},synth,retro}=recipe;
    const seeds=[0,1,2,3,'noise-bed'].map(k=>encoded([format,1,seed,family,k]));
    const shape=Object.fromEntries(Object.keys(defaults).map(k=>[k,(recipe.shape??defaults)[k]]));
    const {rateHz=sampleRate,bits=0,interpolation='hold',wet=0}=retro??{};
    const data=kernels().render(timing(recipe),duration,peak,shape,parameters(synth),{rateHz,bits,interpolation,wet},seeds);
    const {samples,latencySamples,headroom}=data.output;
    const hits=data.hits.map(({startSample,frames,attackFrames})=>({startSample,frames,attackFrames}));
    return {value:{sampleRate,channels:1,samples:Float32Array.from(samples)},recipe,
      report:{frames:data.frames,seconds:data.seconds,attackFrames:hits[0].attackFrames,...(synth?.retrigger&&{hits}),
        ...(wet&&{retro:{bits,interpolation,retriggers:0,minimumHz:rateHz,maximumHz:rateHz,latencySamples,headroom}}),
        peak:data.peak,rms:data.rms}};
  }
  const api={normalize,mutate,render};
  for(const [name,fn] of Object.entries(api))register('soundRecipe.'+name,fn,false);
  recipeOperations(op,api);
  return normalize;
}
