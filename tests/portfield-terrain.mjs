import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as terrain} from '../build/portfield/terrain.mjs';
import {installTerrain} from '../web/portfield-terrain.mjs';
const {near,report}=suite('portfield-terrain');
const api={},ref=original.KIT.procedural.terrainSet;
installTerrain({ink:()=>terrain,load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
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
const doc=both('create',source);
assert.equal(api.create(doc),doc);
assert.ok(original.KIT.procedural.data.isImmutable(doc));
both('inspect',doc);
const revision=both('revision',source);
const operations=[
  {op:'set-replacement',id:'scatter/1',prototypeId:null},
  {op:'set-mask',mask:{id:'high',source:'height',range:[1,3]}},
  {op:'set-route',route:{...road,id:'next'}},
  {op:'insert-point',route:'road',point:'c',after:'a',at:[1,.4]},
  {op:'move-point',route:'road',point:'c',at:[.8,.6]},
  {op:'remove-point',route:'road',point:'a'},
  {op:'clear-replacement',id:'scatter/1'}
];
for(let i=1;i<=operations.length;i++)assert.ok(both('edit',doc,{operations:operations.slice(0,i),revision}));
for(const op of [{op:'bad'},null,operations[4],operations[6],{...operations[3],after:'missing'}])both('edit',source,{operations:[op]});
both('edit',source,{operations,revision:'stale'});
both('create',{...source,tiles:[]});
both('mesh',{format:'ink-studio/terrain-tile',tileCells:2,gridOrigin:[-1,3],at:[2,1],cell:.25,heights,normals:Array(27).fill(1)});
both('mesh',{});
for(const viewer of [[1,0],[5,6],[20,20]])both('lod',{id:'object',point:[1,9,0],lods:[0,4,8].map(distance=>({distance,asset:'a'+distance}))},viewer);
report();
