import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/spectral.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec}=suite('mediaGraph.spectral');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
install({ink(name){
  assert.ok(['portmedia_core','portmedia_spectral'].includes(name));
  return I;
},original:path=>assert.fail('Unexpected Studio lookup '+path),provide(path,fn,{partial}){
  if(!/harmonicPercussive|separateHarmonic|separateEditorial|warp|shapeInstrumentSample|sampleInstrument\.audition|auditionInstrumentRange/.test(path))return;
  const key=path.slice(prefix.length);
  assert.ok(path.startsWith(prefix)&&!partial&&!ports.has(key));
  ports.set(key,fn);
}});
function compare(name,...args){
  const key=name.startsWith('audio.')?'operations.'+name.replace('.','%2E')+'.run':name;
  const before=key.split('.').reduce((obj,k)=>obj[k.replace('%2E','.')],original.KIT.procedural.mediaGraph);
  const after=ports.get(key);
  assert.equal(typeof after,'function',key);
  const copy=structuredClone(args);
  let expected;
  try{expected=before(...copy);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=after(...args);
  near(expected,actual,key,0);
  assert.deepStrictEqual(actual,expected,key);
  if(name==='warpTones')near(copy[1],args[1],name,0);
  tested.add(key);
  return actual;
}
const mono={sampleRate:8000,channels:1,samples:Float64Array.from({length:512},(_,i)=>.8*Math.sin(i*Math.PI/20))};
const stereo={...mono,channels:2,samples:Float32Array.from([...mono.samples].flatMap(v=>[v/4,v]))};
const silence={...mono,samples:new Float32Array(13)};
const noise={...mono,samples:vec(378)};
const strikes={...mono,samples:Array.from({length:925},(_,i)=>[208,531,765].includes(i)?1:0)};
const separation={size:128,hop:32,timeMedian:5,frequencyMedian:3,sharpness:1.6,balance:1.1};
const detect={size:64,hop:8,minStrength:.0001,minGap:.01,sensitivity:.1};
compare('harmonicPercussive.split',silence);
compare('harmonicPercussive.split',stereo,separation);
compare('audio.separateHarmonicPercussive',{source:noise,options:separation});
compare('harmonicPercussive.session',mono,{separation,detect:false});
const session=compare('audio.separateEditorial',{source:strikes,options:{id:'kit',tail:.091,detect,separation}});
assert.ok(session.report.hits.length>=2);
for(const mode of ['beats','speech','repitch','tones']){
  const options={mode,targetFrames:605,markers:[{id:'a',sourceSample:233,targetSample:210}]};
  compare('warpAudio',stereo,options);
  compare('audio.warp',{source:noise,options:{mode,speed:1.4}});
  compare('warpAudio',silence,{mode,targetFrames:14});
  const copy=compare('warpAudio',stereo,{mode});
  assert.notEqual(copy.value.samples,stereo.samples);
}
const spans=[{from:0,to:512,start:0,end:403,rate:512/403}];
compare('warpTones',stereo,new Float64Array(806).fill(.02),spans);
compare('warpTones',mono,new Float64Array(100),[]);
compare('warpAudio',strikes,{detect,tempo:{from:127.375,to:100}});
const fps={numerator:30000,denominator:1001};
const picture=compare('warpAudio',mono,{fps,markers:[{sourceSample:512,targetSample:620},
  {id:'cut',sourceSample:240,targetFrame:1},{sourceSample:40,targetTime:{numerator:1,denominator:200}}]});
assert.equal(picture.report.fps,fps);
for(const options of [{},{pitchCents:-1200,attackFrames:20},{duration:1.4,mode:'speech',formantCents:240},
  {pitchCents:132,formantCents:132,attackFrames:20,joinFrames:4},{formantCents:-611,fundamentalHz:440}]){
  compare('shapeInstrumentSample',stereo,options);
}
compare('audio.shapeInstrumentSample',{source:noise,options:{duration:.75,pitchCents:234}});
compare('sampleInstrument.audition',{kick:silence,pad:mono},{offsets:[0,2],sampleRate:11025,gap:.013});
compare('audio.auditionInstrumentRange',{assets:{test:stereo},options:{offsets:[-1],sampleRate:8000}});
compare('warpTones',stereo,new Float32Array(806).fill(.02),spans);
compare('warpTones',mono,new Array(405).fill(0),[{from:0,start:0,rate:1.25}]);
compare('warpAudio',noise,{mode:'speech',markers:[{sourceSample:5,targetSample:3}],targetFrames:491});
compare('warpAudio',stereo,{mode:'repitch',markers:[{sourceSample:177,targetSample:177}],targetFrames:433});
compare('warpAudio',mono,{mode:'tones',speed:8});
compare('warpAudio',mono,{mode:'repitch',speed:.125});
compare('warpAudio',strikes,{targetFrames:1519,detect,markers:[{sourceSample:538,targetSample:600}]});
compare('warpAudio',strikes,{targetFrames:1519,detect,markers:[{sourceSample:531,targetSample:600}]});
compare('warpAudio',noise,{mode:'beats',speed:1.1,detect:false});
compare('harmonicPercussive.split',noise,{...separation,hop:16,frequencyMedian:63});
compare('harmonicPercussive.session',strikes,{separation,detect:{...detect,channel:'mix'}});
compare('shapeInstrumentSample',mono,{pitchCents:2400,mode:'speech',duration:2,attackFrames:0});
compare('sampleInstrument.audition',{pad:stereo},{sampleRate:8000,shape:{duration:.7,pitchCents:20},offsets:[1.5]});
for(const options of [null,{size:31},{timeMedian:4},{sharpness:0},{balance:6},{hop:1},{invalid:true}]){
  compare('harmonicPercussive.split',mono,options);
  compare('audio.separateHarmonicPercussive',{source:mono,options});
}
for(const options of [{tail:-1},{detect:null},{detect:{name:'note'}},{detect:{size:18}},{id:'constructor'},{separation:{hop:-1}}]){
  compare('harmonicPercussive.session',mono,options);
  compare('audio.separateEditorial',{source:mono,options});
}
const pin=(sourceSample,targetSample,id)=>({sourceSample,targetSample,id});
for(const options of [null,{mode:'reverse'},{speed:1,tempo:{from:1,to:1}},{targetFrames:0},{markers:{}},{fps:0},
  {markers:[pin(0,1)]},{markers:[pin(512,123)],targetFrames:124},{markers:[pin(420,100),pin(410,101)]},
  {markers:[pin(5,3),pin(5,5)]},{markers:[pin(500,1)]},{markers:[pin(30,45,'k'),pin(40,60,'k')]},
  {markers:[{sourceSample:30,targetTime:-1}]},{markers:[{sourceSample:30,targetFrame:3}]},
  {markers:[{sourceSample:0,targetFrame:1e9}],fps:1},{mode:'speech',detect:false},{detect:{channel:5}}]){
  compare('warpAudio',mono,options);
  compare('audio.warp',{source:mono,options});
}
for(const options of [{pitchCents:2500},{attackFrames:320,duration:.5},{joinFrames:513},{mode:'beats'},
  {formantCents:1500},{fundamentalHz:0},{duration:2,pitchCents:2400,attackFrames:400},{unknown:'key'}]){
  compare('shapeInstrumentSample',mono,options);
  compare('audio.shapeInstrumentSample',{source:mono,options});
}
for(const options of [{offsets:[]},{sampleRate:800},{gap:-1},{offsets:[24],shape:{pitchCents:100}},
  {shape:{badKey:true}},{analysis:{probeRate:1}}]){
  compare('sampleInstrument.audition',{tone:mono},options);
  compare('audio.auditionInstrumentRange',{assets:{tone:mono},options});
}
for(const fn of ['audio.separateHarmonicPercussive','audio.separateEditorial','audio.warp',
  'audio.shapeInstrumentSample','audio.auditionInstrumentRange'])compare(fn,{});
assert.equal(ports.size,11);
assert.deepEqual(tested,new Set(ports.keys()));
report();
