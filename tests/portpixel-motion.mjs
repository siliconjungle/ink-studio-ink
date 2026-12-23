import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_motion} from '../build/portpixel/motion.mjs';
import {functions as portpixel_core} from '../build/portpixel/core.mjs';
import {functions as portpixel_mesh} from '../build/portpixel/mesh.mjs';
import {functions as portpixel_raised} from '../build/portpixel/raised.mjs';
import {installWarp} from '../web/portpixel.mjs';
import {installMotion} from '../web/portpixel-motion.mjs';
const {near,report,random}=suite('camera motion');
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const api={},studio={ink:k=>({portpixel_motion,portpixel_core,portpixel_mesh,portpixel_raised})[k],
  provide:(path,fn)=>api[path]=fn,load:lookup};
installMotion(studio,installWarp(studio));
function compare(motion,options={},extra={}){
  for(const [key,args] of [['cameraMotion',[motion,options]],['operations.warp%2EcameraMotion.run',[{motion,options,...extra}]]]){
    const path='KIT.procedural.rasterWarp.'+key;
    let a;
    try{a=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(a,api[path](...args),key,0);
  }
}
for(const [width,height] of [[1,1],[1,22],[14,11],[31,24],[99,83]]){
  const raster=(channels,fn)=>({width,height,channels,data:Float32Array.from({length:width*height*channels},(_,i)=>fn(Math.floor(i/2)%width,Math.floor(i/2/width),i))});
  const mask=raster(1,()=>random()*255),confidence=raster(1,()=>random());
  const motion=raster(2,(x,y,i)=>random()<.08?random()*17:(i%2?.03*x-.1*y-.7:-.1*x-.03*y+2)+random()*.1);
  compare(motion,{seed:-5,maxSamples:61,iterations:17,threshold:.4,mask,confidence});
  if(width>50)continue;
  compare(motion);
  compare(motion,{model:'translation',iterations:7,seed:1234567},{confidence,mask});
  compare(raster(2,()=>0),{minInliers:2});
  compare(raster(2,()=>300));
  compare(motion,{minInlierRatio:1});
  compare(motion,{confidence:motion});
  compare(motion,{maxSamples:2});
  compare(mask);
}
report();
