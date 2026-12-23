import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/core.mjs';
import {install} from '../web/portmedia.mjs';

const {near,random,report}=suite('mediaGraph.texture');
const base='KIT.procedural.mediaGraph.',graph=original.KIT.procedural.mediaGraph;
const independent=new Map();
let analyze;
install({ink(name){assert.equal(name,'portmedia_core');return I;},
  load(path){assert.fail('Unexpected Studio service '+path);},
  original(path){assert.fail('Unexpected original lookup '+path);},
  provide(path,fn,{partial}){
    if(/(timbreComposition\.(extract|compare)|timbreEvolution\.analyze|%2E(extractTimbreGesture|measureTimbreEvolution|matchTimbreGesture)\.run)$/.test(path)){
      assert.equal(partial,false);
      independent.set(path.slice(base.length),fn);
    }
    if(path!==base+'timbreEvolution.analyze')return;
    assert.equal(partial,false);
    analyze=fn;
  }});
function compare(source,settings){
  let expected;
  try{expected=graph.timbreEvolution.analyze(source,settings);}
  catch(e){
    assert.throws(()=>analyze(source,settings),{name:e.name,message:e.message});
    return;
  }
  const actual=analyze(source,settings);
  near(expected,actual,'texture',0);
  assert.deepStrictEqual(actual,expected);
  assert.ok(Object.isFrozen(actual.texture[0]));
  return actual;
}
for(const sampleRate of [8000,16000,44100,96000]){
  for(const channels of [1,2]){
    const samples=Float64Array.from({length:channels*Math.floor(sampleRate*.17)},(_,i)=>
      .36*Math.sin(2*Math.PI*330*Math.floor(i/channels)/sampleRate)+.1*(random()-.5));
    const source={sampleRate,channels,samples};
    assert.ok(compare(source,{id:'noise'}));
    compare(source,{floorDb:-1});
  }
}
for(const length of [0,119,120,121,256,1000]){
  const source={channels:1,sampleRate:8000,samples:Array.from({length},(_,i)=>.4*Math.sin(i*.2))};
  compare(source);
}
for(const source of [null,{}, {channels:3,sampleRate:8000,samples:[0,0,0]}])compare(source);
assert.equal(independent.size,6);
function parity(path,...args){
  const expected=path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],graph);
  let result;
  try{result=expected(...args);}
  catch(e){
    assert.throws(()=>independent.get(path)(...args),{name:e.name,message:e.message},path);
    return;
  }
  const value=independent.get(path)(...args);
  near(result,value,path,0);
  assert.deepEqual(value,result);
  return value;
}
const sample={sampleRate:16000,channels:1,samples:Array.from({length:17005},(_,i)=>
  i<600||i>15700?0:Math.exp(-(i%3250)/1350)*.7*Math.sin(i*.17))};
const op=name=>'operations.music%2E'+name+'.run';
const target=parity('timbreComposition.extract',sample);
assert.ok(target.pitchTrack.length&&Object.isFrozen(target.pitchTrack[0]));
const shifted=parity(op('extractTimbreGesture'),{source:sample,options:{id:'b',tailSample:14000,confidence:.6}}).value;
parity(op('measureTimbreEvolution'),{source:sample});
const candidates=[shifted,{...target,id:'a'},target,{...target,id:'z',timeline:target.timeline.map(row=>({...row,rms:0}))}];
for(const options of [{},{gain:0},{brightness:0},{gain:2,brightness:4},{gain:0,brightness:0}]){
  parity('timbreComposition.compare',target,candidates,options);
  parity(op('matchTimbreGesture'),{source:target,candidates,options});
}
for(const bad of [null,{},target,{...target,id:'z',attacks:[]},{...target,id:'v',pitchTrack:[null]}])
  parity('timbreComposition.compare',target,[target,bad]);
for(const settings of [{pitch:{lowHz:8}},{tailSample:-1},{id:'invalid.'},{confidence:0},{detect:{hop:0}}])
  parity('timbreComposition.extract',sample,settings);
report();
