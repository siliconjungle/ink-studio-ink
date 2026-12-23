import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portmedia/core.mjs';
import {functions as motion} from '../build/portmedia/motion.mjs';
import {functions as workshop} from '../build/portmedia/workshop.mjs';
import {install} from '../web/portmedia.mjs';
import {workshopPaths} from '../web/portmedia-workshop.mjs';

const {near,report}=suite('mediaGraph.workshop');
const ports=new Map(),tested=new Set(),prefix='KIT.procedural.mediaGraph.';
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
let ready=false;
install({ink(name){
  if(name==='portmedia_core')return core;
  assert.ok(ready);
  if(name==='portmedia_motion')return motion;
  assert.equal(name,'portmedia_workshop');
  return workshop;
},original:path=>assert.fail(path),load(path){
  assert.ok(ready);
  assert.ok(!workshopPaths.includes(path.slice(prefix.length))&&!path.includes('.operations.'),path);
  return lookup(path);
},provide(path,fn,{partial}){
  const name=path.slice(prefix.length);
  if(!workshopPaths.includes(name))return;
  assert.equal(partial,true);
  assert.equal(fn.length,lookup(path).length);
  ports.set(name,fn);
}});
ready=true;
function compare(key,...args){
  const before=lookup(prefix+key),after=ports.get(key);
  tested.add(key);
  let expected;
  try{expected=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=after(...args);
  near(expected,actual,key,0);
  assert.deepEqual(actual,expected);
  return actual;
}
const source={sampleRate:16000,channels:1,samples:Array.from({length:5200},(_,i)=>Math.sin(i*(i<3250?.18:.21))*.48)};
const performance={tempo:172,beats:1,notes:[{id:'short',velocity:.83,transpose:0,beat:.1,duration:.43}]};
const build=options=>compare('playableSound.build',source,options);
const {value,assets}=build({performance});
assert.ok(Object.isFrozen(value));
assert.ok(build({trackPitch:false,variants:[{id:'test',family:'handoff',motion:.75,phase:.49,tailDb:-14}]}));
build({variants:[]});
build({fit:{partials:4}});
const options={sampleRate:8000,pitches:[60],velocities:[.72]};
const audition=opts=>compare('playableSound.audition',value,assets,opts);
assert.ok(audition(options));
assert.ok(audition({...options,match:'shared',candidates:['sample'],pitches:undefined}));
audition({...options,anchor:{key:45}});
audition({...options,velocities:[]});
const operation='operations.music%2EauditionPlayableSound.run';
assert.ok(compare(operation,{workshop:value,assets,options:{...options,candidates:['contour']}}));
compare(operation,{workshop:value,assets,options:{pitches:[130]}});
const keep=selection=>compare('playableSound.keep',value,assets,selection);
assert.ok(keep({candidate:'sample',from:'source'}));
assert.ok(keep({candidate:'attack',trigger:{sampleRate:8000,key:60},fallback:'sample'}));
keep({candidate:'other'});
const spec={id:'study',settings:{performance,sampleRate:8000,keys:[60],velocities:[.84]},candidates:[
  {id:'native',family:'wood',patch:original.KIT.procedural.musicProduction.instrumentPresets['glass-reed']},
  {id:'source',family:'found',source:{asset:'take'}}]};
const {bank,libraries}=compare('soundDiscovery.audition',spec,{take:source});
compare('soundDiscovery.audition',{...spec,settings:{keys:[1,1]}});
const select={candidate:'native',reason:'clear attack'};
assert.ok(compare('soundDiscovery.keep',bank,libraries,select));
assert.ok(compare('soundDiscovery.keep',bank,libraries,{...select,from:'slice',resample:true,
  slice:{cell:bank.anchor.id,fromSample:80,toSample:2200},range:{low:40,high:70}}));
compare('soundDiscovery.keep',bank,libraries,{...select,from:'slice',slice:{}});
const save='operations.music%2EkeepDiscoveredSound.run';
assert.ok(compare(save,{bank,libraries,selection:{...select,from:'source',candidate:'source'}}));
compare(save,{bank,libraries,selection:{...select,reason:''}});
assert.deepEqual(tested,new Set(workshopPaths));
report();
