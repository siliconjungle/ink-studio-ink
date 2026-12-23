import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as session} from '../build/portmedia/session.mjs';
import {functions as builder} from '../build/portmedia/builder.mjs';
import {install} from '../web/portmedia.mjs';
import {builderPaths} from '../web/portmedia-builder.mjs';

const {near,report}=suite('mediaGraph.builder');
const ports=new Map(),prefix='KIT.procedural.mediaGraph.';
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
install({ink(name){
  if(name==='portmedia_builder')return builder;
  assert.ok(['portmedia_core','portmedia_session'].includes(name));
  return session;
},original:path=>assert.fail(path),load(path){
  assert.match(path,/^KIT\.procedural\.(musicGestures|musicInstruments|mediaGraph\.instrumentFit\.fit)$/);
  return lookup(path);
},provide(path,fn,{partial}){
  if(!builderPaths.includes(path.slice(prefix.length)))return;
  assert.equal(partial,true);
  assert.equal(fn.length,lookup(path).length);
  ports.set(path,fn);
}});
const samples=Float64Array.from({length:3600},(_,i)=>i<120?0:(i<2300?.91:.08)*Math.sin(i*Math.PI/20));
const assets={a:{sampleRate:8000,channels:1,samples},b:{sampleRate:8000,channels:2,samples:Float32Array.from(Array.from(samples).flatMap(x=>[x,x*.7]))}};
const take={id:'take',key:60,dynamic:'soft',articulation:'tap',fromSample:100,toSample:2800};
const source={format:'ink-studio/instrument-session',version:1,id:'session',sampleRate:8000,
  perspectives:{front:{asset:'a'},room:{asset:'b',polarity:-1}},registers:[60,72],range:[50,80],
  dynamics:[{id:'soft',velocity:.2},{id:'loud',velocity:.85}],articulations:['tap','bow'],
  takes:[take,{...take,id:'second',fromSample:120,onsetSample:130,attackEndSample:310,loop:[400,640],
    releaseSample:2240,releaseEndSample:2760}]};
function compare(options,valid=true){
  for(const [path,after] of ports){
    const args=path.includes('operations.')?[{source,assets,options}]:[source,assets,options];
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
compare({body:'recorded'});
compare({perspectives:['front','room']});
compare({perspective:'room',body:'recorded',fill:'none',alternates:1});
compare({body:'hybrid'});
compare({perspectives:['front','front']},false);
compare({alternates:5},false);
compare({perspective:'missing'},false);
report();
