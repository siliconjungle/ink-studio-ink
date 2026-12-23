import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as bake} from '../build/portfield/bake.mjs';
import {installBake} from '../web/portfield-bake.mjs';
const {near,report}=suite('portfield-bake');
const api={},ref=original.KIT.procedural.terrainSet;
installBake({ink:()=>bake,load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
const road={id:'road',kind:'road',width:.2,points:[{id:'a',at:[0,0]},{id:'b',at:[2,1]}]};
const heights=Array.from({length:9},(_,i)=>Math.sin(i));
const source={format:'ink-studio/terrain-set',version:1,id:'Land',grid:{origin:[0,0],cell:.5,tileCells:2,size:[2,1]},
  tiles:[1,0].map(x=>({at:[x,0],heights})),routes:[road]};
function both(key,...args){
  let a;
  try{a=ref[key](...args);}catch(e){assert.throws(()=>api[key](...args),{name:e.name,message:e.message});return;}
  const b=api[key](...args);
  near(a,b,key);
  return b;
}
assert.ok(both('bake',source));
assert.ok(both('bake',{...source,routes:[],masks:[{id:'high',source:'height',range:[-.2,.7],feather:.1}]}));
assert.ok(both('bake',{...source,routes:[{...road,kind:'river',depth:.3}],
  masks:[{id:'mud',source:'moisture',range:[.2,.9]}]}));
both('bake',{...source,stitch:{mode:'strict'}});
both('bake',{...source,tiles:[]});
report();
