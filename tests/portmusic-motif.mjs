import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/motif.mjs';
import {mediaTimecode} from '../web/portmedia-time.mjs';
import {installMotif} from '../web/portmusic-motif.mjs';
const {near,report}=suite('music motifs');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const methods=new Map();
installMotif(I,(path,fn,options)=>{
  assert.equal(options.partial,true);
  methods.set(path,fn);
},path=>{
  assert.equal(path,'KIT.procedural.data.freeze');
  return lookup(path);
},path=>{
  assert.equal(path,'KIT.procedural.takeTime');
  return mediaTimecode(I);
});
assert.equal(methods.size,14);
function call(fn,args){
  try{return {value:fn(...structuredClone(args))};}
  catch(e){return {error:e.name,message:e.message};}
}
const rational={numerator:'1',denominator:'4'};
const phrase={id:'phrase',length:4,events:[
  {beat:2,duration:.75,midi:63,velocity:.3,degree:2},
  {id:'repeat-1-0',beat:0,duration:rational,degree:-1,play:{bend:30,curves:{pressure:[[0,.5],[1,.75]]}}},
  {beat:.5,duration:.25,degree:4,velocity:.79},{beat:3.25,duration:.5,velocity:.95}]};
const empty={length:1,events:[]};
const bad=[null,{},[1],{...phrase,length:'no'}, {...phrase,events:[{beat:0,duration:1,velocity:2}]},
  {...phrase,events:[{beat:0,duration:1,play:{curves:{bad:[]}}}]},
  {...phrase,events:[...phrase.events,{beat:0,duration:1}]},
  {...phrase,events:[{beat:0,duration:1,id:'x'},{beat:2,duration:1,id:'x'}]}];
for(const [path,fn] of methods){
  function compare(...args){
    const expected=call(lookup(path),args),actual=call(fn,args);
    const label=path+' '+JSON.stringify(args).slice(-110);
    near(expected,actual,label,0);
    assert.deepEqual(actual,expected,label);
    if(actual.value?.events){
      assert.ok(original.KIT.procedural.data.isImmutable(actual.value));
      assert.ok(Object.isFrozen(actual.value.events));
    }
  }
  if(path.endsWith('.makePhrase')){
    compare();
    for(const row of [{bars:3},{degrees:[1,1]},{style:'wrong'},null])compare(row);
    for(let seed=-8;seed<15;seed++)for(const bars of [2,4])for(const style of ['lyrical','syncopated'])
      compare({bars,style,beatsPerBar:7,seed,degrees:[1,-2,1,4,3],end:4});
  }else if(path.endsWith('.generate')){
    for(const row of [null,{length:4},{length:4,grid:0},{length:2,count:1,last:1},
      {length:2,count:1,first:1,last:2},{length:3,degrees:[0,0,36,-35],count:6}])compare(row);
    for(let seed=-5;seed<20;seed++)compare({length:8,grid:rational,seed,first:seed%2?undefined:1,last:3,count:13});
  }else if(path.endsWith('.vary')){
    const ops=[{type:'repeat',count:2},{type:'syncopate',chance:.65},{type:'answer',shift:1},
      {type:'accentShift',steps:-3},{type:'transpose',degrees:3},{type:'thin',keep:.6},{type:'reverse'}];
    compare(phrase);
    for(const op of [...ops,{type:'bad'},null,{type:'repeat',count:0},{type:'answer',shift:50}]){
      compare(phrase,[op]);compare(empty,[op]);
    }
    for(let seed=-7;seed<14;seed++)compare(phrase,ops,seed);
  }else for(const raw of [empty,phrase,...bad])compare(raw);
}
report();
