import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as masks} from '../build/portfield/masks.mjs';
import {installMasks} from '../web/portfield-masks.mjs';
const {near,report}=suite('portfield-masks');
const ref=original.KIT.procedural.surfaceCells,api={};
installMasks({ink:()=>masks,load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide:(k,f)=>api[k.split('.').at(-1)]=f});
function compare(key,...args){
  const a=ref[key](...args),b=api[key](...args);
  if(!a){assert.equal(b,null);return;}
  for(const k of ['holes','bounds','rings'])near(a[k],b[k],k);
  for(const p of [[0,0],[.5,.2],[.3,-.7],[-1,1],[2.2,-3]]){
    const d=a.distance(...p),e=b.distance(...p);
    if(Number.isFinite(d))near(d,e);else assert.equal(e,d);
  }
}
for(const facets of [2,5,16]){
  compare('pathMask',[{radius:.1,points:[[0,0],[0,0],[1,1],[2,2],[2.1,.5]]},{radius:.5,points:[[-1,1]]}],{facets});
}
compare('pathMask',[]);
const bounds={min:[-1,-1],max:[1,1]};
for(const sample of [()=>Infinity,(x,y)=>x*x+y*y-.49,(x,y)=>Math.abs(Math.hypot(x,y)-.65)-.15,(x,y)=>x+y]){
  compare('fieldMask',sample,{bounds,cell:.13});
}
assert.throws(()=>api.pathMask([{points:[],radius:1}]),/radii/);
assert.throws(()=>api.fieldMask(null,{bounds}),/signed field/);
report();
