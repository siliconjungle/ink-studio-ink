import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_schedule} from '../build/portpixel/schedule.mjs';
import {functions as portpixel_address} from '../build/portpixel/address.mjs';
import {functions as portpixel_indexed} from '../build/portpixel/indexed.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installSchedule} from '../web/portpixel-schedule.mjs';
import {installIndexed} from '../web/portpixel-indexed.mjs';
const {near,report}=suite('pixel raster schedule');
const R=raster(RI,RO),api={},seen=new Set();
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const studio={ink:k=>({portpixel_address,portpixel_indexed,portpixel_schedule})[k],load:p=>R[p.split('.').at(-1)],
  provide(p,f){assert.equal(typeof lookup(p),'function');api[p]=f;}};
installSchedule(studio,installIndexed(studio));
function call(source,options){
  for(const [key,args] of [['rasterSchedule',[source,options]],['operations.fx%2ErasterSchedule.run',[{source,options},{time:1.2}]]]){
    const path='KIT.procedural.pixelEffects.'+key;
    let a;
    try{a=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(a,api[path](...args),key,0);seen.add(key);
  }
}
const palette=['#123456','#abcdef44','#011000','#ff0000'];
const cycles={shift:{range:[0,3],direction:'reverse',period:1.2,phase:-.3}};
const source={width:4,height:3,channels:1,data:[0,1,2,3,3,-1,1,0,0,1,-1,3]};
const color={...source,channels:4,data:Uint8Array.from({length:48},(_,i)=>i*19)};
const alpha={...source,channels:2,data:source.data.flatMap((v,i)=>[v,i*20])};
for(const wrap of [true,false])for(const time of [undefined,-1,.4,2]){
  const schedule=[{row:1,offset:[1,-3],pixelScale:[3,2]},{row:4,offset:[-3,2]}];
  const settings={width:7,height:6,schedule,wrap,time};
  call(color,settings);
  call(source,{...settings,palette,cycles});
  call(alpha,{...settings,palette,cycles,schedule:({height,time})=>[
    {row:0,palette:[[0,'#01020300']]},...schedule,{row:height-1,palette:[[1,'#aaaaaa']],offset:[0,Math.floor(time)]}]});
}
for(const settings of [{palette:[]},{palette,cycles:{bad:{}}},{palette,schedule:[{row:0,palette:[[0,'#ffffff'],[0,'#009900']]}]},
  {palette,schedule:[null]},{time:Infinity},{wrap:1},{palette:['#ffffff']},{palette:[0]},{}])call(source,settings);
assert.equal(seen.size,2);
report();
