import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/core.mjs';
import {install} from '../web/portmedia.mjs';

const {near,random,report}=suite('mediaGraph.texture');
const base='KIT.procedural.mediaGraph.',graph=original.KIT.procedural.mediaGraph;
let analyze;
install({ink(name){assert.equal(name,'portmedia_core');return I;},
  load(path){
    assert.ok([base+'timbreComposition.extract','KIT.procedural.data.freeze'].includes(path),path);
    return path.split('.').reduce((o,k)=>o[k],original);
  },
  original(path){assert.fail('Unexpected original lookup '+path);},
  provide(path,fn,{partial}){
    if(path!==base+'timbreEvolution.analyze')return;
    assert.equal(partial,true);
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
report();
