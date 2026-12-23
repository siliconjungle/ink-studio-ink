import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/expression.mjs';
import {installExpression} from '../web/portmusic-expression.mjs';
const {near,report}=suite('music expression');
const ref=original.KIT.procedural.musicNoteExpression,api={};
installExpression(I,(path,fn)=>api[path.split('.').at(-1)]=fn);
function attempt(fn){
  try{return fn();}catch(e){return [e.name,e.message];}
}
const note={pitchCents:[[0,-1200],[.5,1200],[1,-1200]],cutoffHz:[[.1,40],[.4,24000],[1,5000]],
  gainDb:[[0,-12],[1,0]],amplitude:[[0,1],[1,.5]],roughness:[[.2,.5]],pressure:[[0,.25],[1,1]]};
const lanes={pitchCents:[[0,-1200],[.25,1200],[.5,-1200],[1,1200]],gainDb:[[0,1],[.7,-6]],
  amplitude:[[.5,.2],[.8,1]],pressure:[[0,1],[1,0]],breath:[[.05,.7]],contact:[[.1,.45]],room:[[0,0]]};
for(const raw of [note,lanes,null,{},[],{foo:[]},{pressure:[]},{gainDb:[[0,0],[0,1]]},
  {brightness:[[1,2]]},{pitchCents:[[.2,-1201]]},{cutoffHz:[[0,40],[1,24000]]},{damping:[null]}]){
  const expected=attempt(()=>ref.validate(raw)),actual=attempt(()=>api.validate(raw));
  assert.deepEqual(actual,expected);
  if(raw===note)assert.notEqual(actual.pressure[0],raw.pressure[0]);
}
const times=[-.1,0,.01,.125,.21,.25,.55,.8,1,1.25,2,10];
function run(f,args){
  const c=f(...args);
  if(!c)return c;
  const sample=x=>typeof x==='function'?times.map(t=>x(t)):x;
  return {...Object.fromEntries(Object.entries(c).map(([k,v])=>[k,sample(v)])),
    controls:Object.fromEntries(Object.entries(c.controls).map(([k,v])=>[k,sample(v)]))};
}
for(const raw of [null,{},note,{pitchCents:[[.2,100],[.9,100]]}])
  for(const phrase of [undefined,{lanes},{lanes:{pitchCents:[[0,12],[1,12]]}}])
    for(const offset of [-.2,0,.125,1]){
      const args=[raw,.5,44100,phrase,offset];
      const expected=run(ref.compile,args),actual=run(api.compile,args);
      near(expected,actual,'expression',0);
      assert.deepEqual(actual,expected);
    }
report();
