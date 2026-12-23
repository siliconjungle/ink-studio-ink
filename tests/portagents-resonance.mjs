import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/resonance.mjs';
import {installResonance} from '../web/portagents.mjs';

const A=original.KIT.world.modalAssets,B={}, {near,report}=suite('resonant mode assets');
let installed=false;
installResonance({ink(name){assert.equal(name,'portagents_resonance');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){
    const key=path.split('.').pop();assert.equal(path,'KIT.world.modalAssets.'+key);assert.equal(partial,key==='bake');assert(!B[key]);B[key]=fn;
  }});
installed=true;
function compare(key,...args){
  const a=A[key](...args),b=B[key](...args);near(a,b,key,0);assert.deepEqual(b,a);return b;
}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
function invalid(call){near(fail(()=>call(A)),fail(()=>call(B)),'invalid',0);}
const plan={format:A.planFormat,version:1,id:'plate',excitations:{hit:{point:[0,0,0]}},pickups:{mic:{point:[.25,0,0]}}};
const positions=[0,0,0,1,0,0,0,1,0];
for(const source of [{kind:'string',length:2,count:64},{kind:'string',length:.5,axis:[3,0,0]},
  {kind:'rectangle',size:[2,2],count:32},{kind:'rectangle',size:[2.5,1.1],axes:[[0,1,0],[2,0,0]]},
  {kind:'mesh',mesh:{positions},fixed:[]},
  {kind:'mesh',mesh:{positions:[...positions,0,0,1],tetrahedra:[0,1,2,3]},fixed:[]}]){
  const asset=compare('bake',{...plan,source:{speed:40,decay:1,density:1.23,decayPerHz:.018,...source}});
  assert(Object.isFrozen(asset)&&Object.isFrozen(asset.modes));
  compare('bind',asset);compare('bind',asset,{pickups:{another:{point:[.4,0,0]}}});
  for(const p of [[0,0,0],[.2,0,0],[.5,0,0],[-1e-11,0,0]])compare('shape',asset,p);
  if(source.kind!=='string')compare('shape',asset,[.13,.47,0]);
  if(source.mesh?.tetrahedra)compare('shape',asset,[.2,.1,.35]);
  invalid(m=>m.shape(asset,[0,0,5]));invalid(m=>m.bind(asset,{pickups:{mic:{point:[8,8,8]}}}));
  invalid(m=>m.shape({...asset,modes:[]},[0,0,0]));
}
const custom=compare('bake',{...plan,source:{kind:'authored',modes:[{id:'a',hz:5,decay:2}]},
  excitations:{hit:{point:[0,0,0],gains:[.5]}},pickups:{mic:{point:[2,1,0],gains:[-.9]}}});
compare('bind',custom);invalid(m=>m.shape(custom,[0,0,0]));
for(const change of [{count:0},{axes:[[1,0,0],[1,0,0]]},{speed:-3},{axes:[[0,0,0],[1,0,0]]}])
  invalid(m=>m.bake({...plan,source:{kind:'rectangle',size:[1,1],speed:5,...change}}));
report();
