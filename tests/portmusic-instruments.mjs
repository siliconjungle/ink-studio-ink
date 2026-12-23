import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/instruments.mjs';
import {installInstruments} from '../web/portmusic-instruments.mjs';

const {near,report}=suite('instrument bank');
const ref=original.KIT.procedural.musicInstruments,api={};
installInstruments(I,(path,fn,options)=>{
  assert.equal(!!options?.partial,path.endsWith('.compile'));api[path.split('.').at(-1)]=fn;
},path=>{
  assert.ok(/^KIT\.procedural\.music(Harmony|Instruments|Subtractive|NoteExpression|InstrumentGraph)\./.test(path));
  return path.split('.').reduce((v,k)=>v[k],original);
});
assert.equal(Object.keys(api).length,11);
const attempt=fn=>{try{return {result:fn()};}catch(e){return {error:[e.name,e.message]};}};
function compare(name,run){
  const a=attempt(()=>run(ref[name])),b=attempt(()=>run(api[name]));
  assert.deepEqual(b.error,a.error);
  near(a,b,name,0);assert.deepEqual(b,a,name);
  return b.result;
}
for(const value of [undefined,null,false,0,'',[],{},Object.create(null),{gain:0},new Date(),true,1,'x']){
  compare('record',f=>f(value));
  for(const keys of [[],['gain'],['extra',3]])compare('fields',f=>f(value,keys));
}
for(const id of ['',null,12,'x','A-b_2','x.y','é','x'.repeat(48),'x'.repeat(49),'constructor','prototype','__proto__','Constructor'])
  compare('id',f=>f(id));
for(const input of [undefined,null,{},[],{x:0},{x:null},{x:'3'},{x:NaN},{x:2,y:1},{x:-1},{z:4}])
  compare('options',f=>f(input,{x:[.3,0,2],y:[1,0,2]}));
for(const env of [undefined,null,{},[],{release:.14},{decay:9},{sustain:0},{attack:.001},{bad:1}])
  compare('envelope',f=>f(env));
for(const input of [undefined,[],['α','🎵',false,1,null],{x:1},[NaN,Infinity],23n])compare('hash',f=>f(input));
const sample={type:'sample',zones:[{samples:['a','b'],articulation:'mf'},{samples:['a']}]};
const graph={type:'graph',nodes:{a:sample,b:{}},articulations:{ff:{nodes:{c:{zones:[{samples:['b'],articulation:'ff'}]}}}}};
const zoned={type:'zoned',instruments:{sample,graph,hat:{type:'drum',kind:'hat'},other:{type:'zoned',instruments:{sample}}},
  zones:[{articulation:'low'},{}],articulations:{loud:{}}};
for(const p of [null,undefined,{},sample,graph,zoned,{type:'sample',zones:[null]},{type:'drum',kind:'hat'}]){
  const zones=compare('sampleZones',f=>f(p));
  if(zones)zones.forEach((z,i)=>assert.equal(z,ref.sampleZones(p)[i]));
  compare('articulationNames',f=>[...f(p)]);
  compare('assetNames',f=>f(p));
}
const assets=Object.fromEntries(['a','b'].map((name,i)=>[name,{sampleRate:8000,channels:i+1,
  samples:Float32Array.from({length:256*(i+1)},(_,k)=>Math.sin(k*.1))}]));
const zone={samples:['a','b'],levels:[-3,1],gain:-1,root:'A4',tune:37,low:42,velocity:[.2,.9]};
for(const extra of [{},{oneShot:false},{oneShot:false,loop:[.002,.015]},{oneShot:false,loop:[.002,.015],loopFade:.003}]){
  for(const roundRobin of [0,3])for(const articulation of ['legato',undefined])for(const midi of [41,60]){
    const output=compare('sampler',f=>{
      const player=f({type:'sample',zones:[{...zone,...extra},{...zone,articulation:'legato',gain:-4,...extra}]},assets);
      const travel=[];
      const note={midi,velocity:.5,zoneVelocity:.9,roundRobin,frequency:433,play:{articulation,bend:-22,offset:.001},
        expression:roundRobin?{pitchTime(t){travel.push(t);return t*.89;}}:undefined};
      const body=player.prepare(note,48000,.019);
      const play=()=>Array.from({length:128},(_,i)=>body.signal(i/2100,i,i%2));
      return {duration:body.duration,asset:body.asset,stereo:body.stereo,first:play(),a:body.extendGate?.(.045),
        b:body.extendGate?.(.012),second:play(),travel};
    });
    assert.ok(output);
  }
}
for(const raw of [null,{},sample,{zones:[]},...[{samples:['c']},{samples:['a'],low:-1},{...zone,levels:[1]},
    {...zone,oneShot:false,loop:[0,.2]},{...zone,loopFade:.1},{...zone,root:145}].map(z=>({zones:[z]}))])
  compare('sampler',f=>!!f(raw,assets));
const patches=[{type:'keys',articulations:{soft:{env:{release:.015},drive:.87}}},
  {type:'fm',width:15,grain:.1},{type:'analog',grain:.17},{type:'sample',zones:[zone]},
  {type:'subtractive',articulations:{soft:{pwm:{depth:.04}}}},
  ...['kick','snare','hat','rim','metal','brush'].map(kind=>({type:'drum',kind}))];
const band={instrument:'keyboard',low:0,high:80,velocity:[0,1],gainDb:-2};
const layered={type:'zoned',instruments:{keyboard:patches[0],drums:patches[5]},zones:[band],fallback:'drums'};
for(const patch of [...patches,layered])for(const variant of [0,1,2]){
  const values=compare('compile',f=>{
    const player=f(patch,assets);
    const note={time:0,start:.0001,midi:variant===2?81:69,frequency:440,fromFrequency:392,gate:.008,
      velocity:.72,salt:4294967211,roundRobin:1,play:{articulation:['open','soft',undefined][variant],
        brightness:.74,glide:.06,bend:12,vibrato:21},
      performance:variant?{fadeIn:.003,release:{level:.4,roundRobin:0,articulation:'soft'}}:undefined,
      choke:variant===2?.008:undefined,
      expression:variant===1?{pitchTime:t=>t*1.02,pitchMax:1.02,filter:t=>.38,roughness:t=>.24,gain:t=>.89}:undefined};
    const v=player.prepare(note,8000,.008);
    const pcm=Array.from({length:340},(_,i)=>v.signal((i>>1)/8000,i>>1,i%2));
    return {duration:v.duration,stereo:v.stereo,asset:v.asset,pcm,next:v.extendGate?.(.05)};
  });
  assert.ok(values,patch.type);
}
for(const raw of [null,{}, {type:'drum'}, {type:'bad'},{type:'keys',tine:2},{type:'zoned'},
  {...layered,zones:[band,band]},{...layered,fallback:'bad'},{type:'sample',zones:[zone],articulations:{}},
  {type:'fm',articulations:{wrong:{type:'keys'}}}])compare('compile',f=>!!f(raw,assets));
report();
