import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portmedia/core.mjs';
import {functions as fit} from '../build/portmedia/fit.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec}=suite('mediaGraph.fit');
const ports=new Map(),prefix='KIT.procedural.mediaGraph.';
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
install({ink(name){
  if(name==='portmedia_core')return core;
  assert.equal(name,'portmedia_fit');
  return fit;
},original:path=>assert.fail(path),load(path){
  assert.match(path,/^KIT\.procedural\.(musicInstruments|musicHarmony)$/);
  return lookup(path);
},provide(path,fn,{partial}){
  if(!['instrumentFit.fit','operations.audio%2EfitInstrument.run'].includes(path.slice(prefix.length)))return;
  assert.equal(partial,true);
  assert.equal(fn.length,lookup(path).length);
  ports.set(path,fn);
}});
function compare(samples,options,channels=1,sampleRate=16000,valid=true){
  const source={sampleRate,channels,samples};
  for(const [path,after] of ports){
    const args=path.includes('operations.')?[{source,options}]:[source,options];
    let expected;
    try{expected=lookup(path)(...args);}
    catch(e){
      if(valid)throw e;
      assert.throws(()=>after(...args),{name:e.name,message:e.message});
      continue;
    }
    const actual=after(...args);
    near(expected,actual,path,0);
    assert.deepEqual(actual,expected);
  }
}
assert.equal(ports.size,2);
const tone=Array.from({length:5400},(_,i)=>i<200?0:Math.sin(i*.176)*.74*Math.exp(-i/3200));
compare(tone);
compare(Float32Array.from(tone.flatMap(x=>[x*.4,x])),{root:'C5',attackMs:35},2,8000);
compare(vec(2500,.48),{partials:2,modes:4},1,24000);
compare(tone,{pitchTrack:[400,1000,2200,3000].map((sample,i)=>({sample,midi:68+i,confidence:.88}))});
compare(tone,{partials:6},1,16000,false);
compare(new Float32Array(800),{},1,8000,false);
compare(tone.slice(0,15),{},1,8000,false);
report();
