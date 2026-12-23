import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as E} from '../build/portpixel/effects.mjs';
import {functions as K} from '../build/portpixel/raised.mjs';
import {functions as I} from '../build/portpixel/core.mjs';
import {functions as D} from '../build/physics/world.mjs';
import {dice} from '../web/physics-world.mjs';
import {installWarp} from '../web/portpixel.mjs';
import {installIndexed} from '../web/portpixel-indexed.mjs';
import {installTiles} from '../web/portpixel-tiles.mjs';
import {installTime} from '../web/portpixel-time.mjs';
const {near,report,random}=suite('pixel tile and frame effects');
const lookup=path=>path.split('.').reduce((v,k)=>v[decodeURIComponent(k)],original);
import {installAssets} from '../web/portgraph-assets.mjs';
import {functions as assets} from '../build/portgraph/assets.mjs';
const graph={};
installAssets({ink:()=>assets,provide:(path,fn)=>graph[path]=fn,original:lookup,load:lookup});
assert.equal(typeof graph['KIT.procedural.graph.raster'],'function');
const ports=new Map(),seen=new Set();
const studio={ink:key=>({portpixel_effects:E,portpixel_raised:K,portpixel_core:I})[key],
  load:key=>key==='KIT.grow.dice'?seed=>dice(D,seed):graph[key]??lookup(key),provide(){}};
const register={...studio,provide(path,fn,{partial=false}={}){
  assert.ok(!ports.has(path));assert.equal(typeof lookup(path),'function');
  assert.equal(partial,false);
  ports.set(path,fn);
}};
installTiles(register,installIndexed(studio));installTime(register,installWarp(studio));
function check(name,run,invalid=false){
  const path='KIT.procedural.'+(/^(tile|operations.fx)/.test(name)?'pixelEffects.':'rasterWarp.')+name;
  const ref=lookup(path),fn=ports.get(path);
  if(invalid){
    let error;
    try{run(ref);}catch(e){error=e;}
    assert.ok(error);assert.throws(()=>run(fn),{name:error.name,message:error.message});return;
  }
  near(run(ref),run(fn),name,0);seen.add(path);
}
const call=(name,...args)=>check(name,fn=>fn(...args));
const bad=(name,...args)=>check(name,fn=>fn(...args),true);
const width=7,height=5;
const plane=(channels,Type,fn)=>({width,height,channels,data:Type.from({length:width*height*channels},(_,i)=>fn(i))});
const source={...plane(4,Uint8Array,()=>random()*256),pivot:[2,3]};
const bank=plane(4,Float64Array,()=>random()*300);
const mask=plane(1,Uint8Array,i=>i%7?255:0);
const frame={seed:41,time:-.41};
const opts={tileSize:[2,2],rate:14,amount:.8,mask,...frame};
for(const mode of ['swap','repeat','omit']){
  call('tileScramble',source,{...opts,mode});
  call('operations.fx%2EtileScramble.run',{source,options:{mode,tileSize:[1,2],amount:1}},frame);
}
for(const boundary of ['wrap','keep','omit']){
  const options={...opts,offset:-2,stride:7,boundary};
  call('tileStrideSlip',source,options);
  call('operations.fx%2EtileStrideSlip.run',{source,options});
}
call('tileBleed',source,bank,{...opts,bankMask:mask});
call('operations.fx%2EtileBleed.run',{source,bank,options:{tileSize:[1,1]}},frame);
call('tileScramble',source);call('tileStrideSlip',source);call('tileBleed',source,bank);
bad('tileStrideSlip',source,{tileSize:[1,1],wrapAt:0});bad('tileScramble',source,{mode:'bad'});bad('tileBleed',source,mask);
const frames=[source,plane(4,Uint8Array,i=>i),plane(4,Uint8Array,()=>random()*256)];
const asset={width,height,layers:{image:{frames}},tags:{short:{start:1,end:3,loop:false}}};
call('frames',asset);call('operations.warp%2Eframes.run',{source:asset,options:{tag:'short'}});bad('frames',asset,{tag:'bad'});
const map=plane(2,Float32Array,()=>random()-.5);
const history=Object.freeze({origin:-.3,frames,times:[0,.2,.4],fps:5});
for(const playback of ['loop','hold','pingpong'])for(const interpolation of ['step','linear','nearest']){
  const options={time:-.34,channel:'magnitude',playback,interpolation,scale:2,mask,valid:mask};
  call('timeRemap',history,map,options);
  call('timeRemap',frames,map,{...options,channel:'luma',mode:'absolute',mask:undefined,valid:undefined});
  check('operations.warp%2EtimeRemap.instantiate',fn=>{
    const run=fn(),input={frames:[],history,map,options,mask};
    return [run(input,frame),run(input,{time:.12}),run({...input,history:null,frames},frame)];
  });
}
call('timeRemap',[source],mask);bad('timeRemap',[],map);bad('timeRemap',frames,map,{mask:source});
check('operations.warp%2EtimeRemap.instantiate',fn=>fn()({frames,history},frame),true);
assert.equal(seen.size,ports.size);report();
