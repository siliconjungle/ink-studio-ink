import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/core.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec,random}=suite('mediaGraph.bank');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
install({ink:name=>{assert.equal(name,'portmedia_core');return I;},
  original:path=>assert.fail('Unexpected Studio lookup '+path),
  provide(path,fn,{partial}){
    if(path.startsWith(prefix+'operations.music%2E'))return;
    if(!/gestureBank\.|[Gg]esture|sampleInstrument\.analyze|analyzeInstrumentSamples/.test(path))return;
    assert.ok(path.startsWith(prefix)&&!partial&&!ports.has(path.slice(prefix.length)));
    ports.set(path.slice(prefix.length),fn);
  }
});
function compare(name,...args){
  const path=name.startsWith('audio.')?'operations.'+name.replace('.','%2E')+'.run':name;
  const before=path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original.KIT.procedural.mediaGraph);
  const after=ports.get(path);
  assert.equal(typeof after,'function');
  tested.add(path);
  let expected;
  try{expected=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(...args);
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected,name);
  return actual;
}
const source={sampleRate:8000,channels:1,samples:Float64Array.from({length:1377},(_,i)=>.48*Math.sin(i*Math.PI/20))};
const noise={...source,samples:vec(733)};
const silence={...source,samples:new Float32Array(21)};
const stereo={...source,channels:2,samples:[...source.samples].flatMap(v=>[v*.1,v])};
for(const model of ['breath','scrape','metal']){
  const options={model,sampleRate:8000,duration:.09,room:.7,seed:-32};
  const result=compare('synthesizeGesture',options);
  assert.equal(result.value,result.perspectives.direct);
  const parameters=model==='breath'?{roughTail:.1,throat:2311}:model==='metal'?{hardness:.03,body:1450}:{pressure:.51,grain:0};
  assert.ok(compare('audio.synthesizeGesture',{options:{model,parameters,duration:.045}},{seed:123456}));
  compare('synthesizeGesture',{...options,parameters:{invalid:1}});
}
compare('synthesizeGesture',{});
compare('audio.synthesizeGesture',{options:{model:'metal',sampleRate:10}},{seed:5});
const assets={note:source,stereo,noise,silence};
for(const options of [undefined,{threshold:.1,probeRate:16000,windowMs:15,lowHz:100,attackMs:0},{highHz:3400},{bad:1}]){
  const result=compare('sampleInstrument.analyze',assets,options);
  if(!options)assert.equal(result.takes.note.root.suggestedNote,55);
  compare('audio.analyzeInstrumentSamples',{assets,options});
}
compare('sampleInstrument.analyze',{});
const taps={sampleRate:12000,channels:2,samples:new Float32Array(6100)};
for(const i of [25,81,168,720,2050,2790])taps.samples[2*i+(i%2)]=.9;
for(const channel of ['mix','all',0,1]){
  const detect={size:128,hop:32,minGap:.009,channel};
  const result=compare('sampleInstrument.analyze',{taps},{detect});
  assert.ok(result.takes.taps.attacks.length);
}
compare('audio.analyzeInstrumentSamples',{assets:{taps},options:{detect:{channel:2}}});
const highRate={sampleRate:44100,channels:1,samples:Float64Array.from({length:7400},(_,i)=>.33*Math.sin(i*.041))};
assert.ok(compare('gestureBank.describe',highRate));
const entries=Object.entries(assets).map(([id,pcm])=>{
  const descriptors=compare('gestureBank.describe',pcm);
  assert.ok(descriptors);
  compare('audio.describeGesture',{source:pcm});
  return {id,descriptors,tags:['test'],perspectives:['room'],articulation:'breath'};
});
for(const pcm of [{...source,sampleRate:120},{...source,samples:[]}]){
  compare('gestureBank.describe',pcm);
  compare('audio.describeGesture',{source:pcm});
}
for(const options of [{},{phrase:'Find a short breath with rising pitch and a rough tail'},
  {phrase:'LONG falling pitch',targets:{pitchMotion:2},filters:{tag:'TEST',perspective:'ROOM'}},
  {targets:{duration:{weight:.75,value:.123},brightness:.53},offset:1,limit:2},{filters:{session:'none'}},
  {phrase:'bright piano'},{phrase:'short long'},{limit:0},{targets:{tailLevel:30}}]){
  compare('gestureBank.search',entries,options);
  const result=compare('audio.searchGestures',{entries,options});
  if(result)assert.equal(result.items,result.value.items);
}
const corpus=Array.from({length:53},(_,i)=>({...entries[i%4],id:'item-'+(53-i),
  descriptors:{...entries[i%4].descriptors,brightness:random()}}));
for(const targets of [{},{brightness:.5},{duration:1,voicedFraction:.4,tailRoughness:.5,pitchMotion:0}]){
  assert.ok(compare('gestureBank.search',corpus,{limit:80,targets}));
}
compare('gestureBank.search',[entries[0],entries[0]]);
const clips=[{id:'a',value:silence},{id:'b',value:{...source,sampleRate:16000}},{id:'c',value:stereo}];
for(const options of [{},{sampleRate:11025,gapSeconds:.01,levelMatch:'shared'},{levelMatch:'bad'}]){
  const result=compare('gestureBank.audition',clips,options);
  if(!options.levelMatch)assert.ok(result);
  compare('audio.auditionGestures',{clips,options});
}
compare('gestureBank.audition',[],{});
const long={sampleRate:8000,channels:1,samples:new Float32Array(32775)};
long.samples.set([1,.7,-.4,.5],32765);
assert.ok(compare('gestureBank.audition',[{id:'boundary',value:long}],{}));
for(const phrase of ['long smooth tail','the steady pitch with an impact','a scrape','metal','falling pitch'])
  compare('gestureBank.search',entries,{phrase});
assert.equal(ports.size,10);
assert.deepEqual(tested,new Set(ports.keys()));
report();
