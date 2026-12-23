import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_flow} from '../build/portpixel/flow.mjs';
import {functions as portpixel_core} from '../build/portpixel/core.mjs';
import {functions as portpixel_mesh} from '../build/portpixel/mesh.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installWarp} from '../web/portpixel.mjs';
import {installFlow} from '../web/portpixel-flow.mjs';
const {near,report,random}=suite('dense optical flow');
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const R=raster(RI,RO);
const api={},studio={ink:k=>({portpixel_flow,portpixel_core,portpixel_mesh})[k],
  provide:(path,fn)=>api[path]=fn,load:p=>p.endsWith('.channel')?R.channel:lookup(p)};
installFlow(studio,installWarp(studio));
function compare(before,after,options){
  for(const [key,args] of [['opticalFlow',[before,after,options]],['operations.warp%2EopticalFlow.run',[{before,after,options}]]]){
    const path='KIT.procedural.rasterWarp.'+key;
    let a;
    try{a=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(a,api[path](...args),key,0);
  }
}
for(const [width,height,channels] of [[1,1,1],[7,1,2],[8,9,3],[11,8,4],[25,24,1],[49,51,2]]){
  const data=Uint8Array.from({length:width*height*channels},(_,i)=>i%11?random()*256:0);
  const before={width,height,channels,data};
  const after={...before,data:Uint8Array.from(data,(v,i)=>data[(i+channels*2)%data.length])};
  compare(before,after,{search:2,iterations:3});
  if(width>25)continue;
  compare(before,after,{direction:'backward',maxMotion:1.7,radius:1,channel:channels-1});
  compare(before,{...after,data:data.slice().reverse()},{search:0,sampleRange:[4,190],radius:3});
  compare(before,before);
  compare(before,after,{radius:0});
  compare(before,after,{channel:'missing'});
  compare(before,{...after,width:width+1,data:new Uint8Array((width+1)*height*channels)});
}
report();
