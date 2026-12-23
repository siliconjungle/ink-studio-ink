import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as scan} from '../build/portlens/scan.mjs';
import {functions as targets} from '../build/portlens/targets.mjs';
import {installScan} from '../web/portlens.mjs';
const {near,report}=suite('Graph scanline tables, selections, depth and budgets');
const api={},lookup=p=>p.split('.').reduce((v,k)=>v[k],original),pending=new Set();
installScan({ink:key=>({scan,targets})[key.slice(9)],provide(path,fn){
  const key=path.slice('KIT.renderGraph.'.length);
  assert.equal(typeof lookup(path),'function');assert(!pending.has(key));pending.add(key);api[key]=fn;
}});
assert.equal(pending.size,6);
function call(key,...args){
  pending.delete(key);
  const fn=lookup('KIT.renderGraph.'+key);
  near(fn(...args),api[key](...args),key,0);
}
function bad(key,...args){
  let error;
  try{lookup('KIT.renderGraph.'+key)(...args);}catch(e){error=e;}
  assert(error,key);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
const rows=[.15,.2,.35,.6,.85].map((at,i)=>({at,values:[i,i-1,.5,2,32,-100*i/4,i*16,0]}));
const edits=()=>[{mode:'skip',start:0,count:2},{mode:'repeat',start:3,count:4},{mode:'blank',start:5},
  {mode:'repeat',start:0,source:11},{mode:'repeat',start:1,source:1}];
const dynamic=({y,v,width,height,time})=>y%2?undefined:{offset:[v,time],tint:[y,width,height]};
for(const height of [1,2,11,16,100])for(const keys of [undefined,rows,dynamic,rows.slice(0,1)])
  for(const edit of [edits,undefined,edits()])call('rowTable',keys,40,height,.2,edit);
bad('rowTable',()=>({tint:[256,0,0]}),1,2,0);bad('rowTable',null,2,2,0,()=>[{mode:'repeat',start:-1}]);
const world={count:5,renderMetadata:{objectIds:[1,2,0,1,2],objects:[null,'first','second'],
  targetIds:[1,0,0,0,1],targets:[null,{tags:['hot','blue'],prefabs:['a']}]}};
for(const filter of [{tag:'hot'},{object:'first'},{entity:'second',prefab:'a'},{material:4},{}])call('selection',world,filter);
for(const type of ['bloom','halation','outline','chromatic','blocks','pixelSort','other']){
  call('effects.settings',{type});
  call('effects.settings',{type,budget:{maxPixels:128,scale:.25},depth:{far:300},protectObjects:false});
}
for(const effect of [true,false])for(const b of [undefined,{filter:'nearest',scale:.1,maxPixels:101}])call('effects.budget',b,effect);
bad('effects.budget',{maxSamples:.1});bad('effects.budget',{maxSamples:1.5});bad('effects.budget',{filter:'cubic'});
bad('effects.settings',{type:'blocks',seed:-1});bad('effects.depth',{near:3,far:1});
call('effects.depth');call('effects.depth',{});call('effects.depthWeight',null,3);
for(const feather of [0,1,10])for(const invert of [false,true])for(const background of [false,true]){
  const mask={near:2,far:10,feather,invert,background};
  call('effects.depth',mask);
  for(const z of [NaN,Infinity,-1,2,2.5,5,8,10,12])call('effects.depthWeight',mask,z);
}
assert.equal(pending.size,0);report();
