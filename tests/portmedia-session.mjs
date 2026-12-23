import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/session.mjs';
import {install} from '../web/portmedia.mjs';

const {near,vec,report}=suite('mediaGraph.session');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const ref=original.KIT.procedural.mediaGraph;
install({ink(name){
  assert.ok(['portmedia_core','portmedia_session'].includes(name),name);
  return I;
},original:path=>assert.fail('Unexpected service '+path),provide(path,fn,{partial}){
  if(/instrumentSession\.build$|buildInstrumentSession\.run$|instrumentSession\.audition$|auditionInstrumentSession\.run$/.test(path))return;
  if(!/instrumentSession\.|InstrumentSession|prepareImpulseResponse/.test(path))return;
  const key=path.slice(prefix.length);
  assert.ok(path.startsWith(prefix)&&!partial&&!ports.has(key));
  ports.set(key,fn);
}});
function compare(name,...args){
  const path=name.startsWith('audio.')?'operations.'+name.replace('.','%2E')+'.run':name;
  const before=path.split('.').reduce((obj,k)=>obj[k.replace('%2E','.')],ref);
  const after=ports.get(path);
  const copy=structuredClone(args);
  let expected;
  try{expected=before(...copy);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(...args);
  if(name==='prepareImpulseResponse'){
    assert.equal(actual.tail,expected.tail);
    assert.equal(actual.cost,expected.cost);
    for(const Type of [Float64Array,Float32Array]){
      const input=Float64Array.from(vec(282)),a=Type.from(vec(512)),b=a.slice();
      for(let k=0;k<2;k++){
        const x=expected.block(input,a),y=actual.block(input,b);
        assert.deepEqual(x,y);
        near(a,b,'convolution',0);
      }
    }
  }else{
    near(expected,actual,name,0);
    assert.deepStrictEqual(actual,expected,name);
  }
  tested.add(path);
  return actual;
}
const mono=samples=>({sampleRate:8000,channels:1,samples});
const noise=vec(3600,.68),samples=noise.map((x,i)=>i<128||i>=3200?0:x);
const offset=23;
const assets={a:mono(samples),b:{sampleRate:8000,channels:2,samples:Float32Array.from(samples.flatMap((x,i)=>
  [0,i<offset?0:-samples[i-offset]]))}};
const base={id:'take',key:60,dynamic:'soft',articulation:'tap',fromSample:100,toSample:2800};
const session={format:'ink-studio/instrument-session',version:1,id:'session',sampleRate:8000,
  perspectives:{front:{asset:'a'},room:{asset:'b'}},registers:[60,72],range:[50,80],
  dynamics:[{id:'soft',velocity:.2},{id:'loud',velocity:.85}],articulations:['tap','bow'],takes:[base]};
const options={maxShiftMs:7,windowMs:10,channels:{room:1}};
const alignment=compare('instrumentSession.align',session,assets,options);
assert.equal(alignment.value.perspectives.room.offsetSamples,offset);
assert.equal(alignment.value.perspectives.room.polarity,-1);
compare('audio.alignInstrumentSession',{source:session,assets,options:{...options,retainDelaySamples:{room:5},
  syncSamples:[130,550,970],correctPolarity:false}});
compare('instrumentSession.align',session,assets);
compare('instrumentSession.align',session,{...assets,a:mono(new Array(3600).fill(0))},options);
compare('instrumentSession.align',session,{...assets,b:mono(samples.slice(0,1200))},{maxShiftMs:4});
const aligned=alignment.value;
const requests={takes:[{take:'take'},{take:'take',perspective:'room'}]};
compare('instrumentSession.auditionTakes',aligned,assets,requests);
compare('audio.auditionInstrumentSessionTakes',{source:aligned,assets,options:{...requests,sampleRate:12000,gapSeconds:.04}});
const tone=mono(Float64Array.from({length:3600},(_,i)=>i<120?0:(i<2300?.71:.08)*Math.sin(i*Math.PI/20)));
const marked={...aligned,takes:[base,{...base,id:'other',key:72,dynamic:'loud',articulation:'bow',onsetSample:112,
  attackEndSample:635,releaseSample:2500,releaseEndSample:2650,loop:[700,2200]},
  {...base,id:'free',loop:null,releaseSample:null}]};
const notes=compare('instrumentSession.analyze',marked,{...assets,a:tone});
assert.ok(notes.value.takes[0].loop);
assert.equal(notes.report.takes[0].release,'inferred');
compare('audio.analyzeInstrumentSession',{source:session,assets});
compare('instrumentSession.analyze',session,{...assets,a:mono(new Array(3600).fill(0))});
compare('instrumentSession.analyze',{...session,analyze:'room'},assets);
for(const pcm of [mono([1]),mono(vec(37)),{channels:2,sampleRate:12000,samples:vec(72)}])
  for(const rate of [8000,11025])compare('prepareImpulseResponse','hall',pcm,rate);
const shifted={...session,perspectives:{front:{asset:'a',polarity:-1},room:{asset:'b',offsetSamples:15,polarity:1}}};
compare('instrumentSession.align',shifted,assets,options);
compare('instrumentSession.align',shifted,assets,{...options,reference:'room',retainDelaySamples:{front:-3}});
compare('instrumentSession.align',session,{...assets,b:mono(Array.from({length:3600},(_,i)=>samples[i+10]??0))},{maxShiftMs:5});
const series={...session,takes:Array.from({length:14},(_,i)=>({...base,id:'take'+i,
  fromSample:100+(13-i)*200,toSample:500+(13-i)*200,onsetSample:146+(13-i)*200}))};
compare('instrumentSession.align',series,assets,options);
compare('instrumentSession.align',session,{a:tone,b:tone},{maxShiftMs:10,windowMs:16});
compare('instrumentSession.analyze',{...session,takes:[{...base,toSample:260}]},assets);
compare('instrumentSession.analyze',{...session,takes:[{...base,releaseSample:2640,loop:[920,2470]}]},assets);
compare('instrumentSession.auditionTakes',session,{...assets,a:mono(new Array(3600).fill(0))},{takes:[{take:'take'}]});
for(const bad of [null,{}, {...session,analyze:'absent'},{...session,perspectives:{x:{asset:'absent'}}},
  {...session,registers:[60,59]},{...session,articulations:['key-up']},{...session,range:[71,82]},
  {...session,dynamics:[session.dynamics[0],session.dynamics[0]]},{...session,takes:[]},{...session,takes:[base,base]},
  {...session,takes:[{...base,toSample:102}]},{...session,takes:[{...base,releaseSample:110,attackEndSample:250}]},
  {...session,takes:[{...base,loop:[200,220]}]},{...session,takes:[{...base,releaseEndSample:220}]}]){
  compare('instrumentSession.analyze',bad,assets);
  compare('audio.analyzeInstrumentSession',{source:bad,assets});
  compare('instrumentSession.align',bad,assets);
  compare('instrumentSession.auditionTakes',bad,assets,requests);
}
for(const o of [null,{invalid:true},{reference:'missing'},{windowMs:5},{maxShiftMs:400},{retainDelaySamples:{front:1}},
  {syncSamples:[3,3]},{channels:{front:2}},{minCorrelation:0},{correctPolarity:1}]){
  compare('instrumentSession.align',session,assets,o);
  compare('audio.alignInstrumentSession',{source:session,assets,options:o});
}
for(const o of [null,{},{takes:[]},{takes:[null]},{takes:[{take:'missing'}]},{takes:[{take:'take',perspective:'bad'}]},
  {...requests,gapSeconds:-1},{...requests,sampleRate:1000}]){
  compare('instrumentSession.auditionTakes',session,assets,o);
  compare('audio.auditionInstrumentSessionTakes',{source:session,assets,options:o});
}
const short={...assets,b:mono(samples.slice(0,700))};
compare('instrumentSession.analyze',session,short);
compare('instrumentSession.auditionTakes',session,short,requests);
for(const impulse of [mono([]),{...mono([1]),channels:3},{...mono([1]),channels:2},mono(new Float32Array(64001))])
  compare('prepareImpulseResponse','x',impulse,8000);
compare('prepareImpulseResponse','x',mono([1]),100);
compare('prepareImpulseResponse','x',mono([1,0,0,.7]),8000);
// Force multiple history rotations on a small grid. Compare the same
// overlap-add kernel with direct convolution, avoiding a 65536-bin fixture.
const response=vec(77,.2),input=vec(600,.5),expected=new Float64Array(input.length+2*(response.length-1));
for(let i=0;i<input.length;i++)for(let j=0;j<response.length;j++)expected[i+2*j]+=input[i]*response[j];
const plan={...I.prepare(response.length,8000,8000),size:64,hop:32,partitions:3};
const actual=I.convolve(plan,{samples:response,frames:response.length,channels:1,rate:8000},input,
  new Array(expected.length).fill(0),false);
for(let i=0;i<expected.length;i++)assert.ok(Math.abs(actual[i]-expected[i])<1e-12);
assert.equal(ports.size,7);
assert.deepEqual(tested,new Set(ports.keys()));
report();
