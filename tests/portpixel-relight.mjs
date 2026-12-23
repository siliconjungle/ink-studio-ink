import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_relight} from '../build/portpixel/relight.mjs';
import {functions as portpixel_raised} from '../build/portpixel/raised.mjs';
import {functions as portpixel_relief} from '../build/portpixel/relief.mjs';
import {functions as portpixel_rows} from '../build/portpixel/rows.mjs';
import {functions as A} from '../build/portlens/atlas.mjs';
import {functions as S} from '../build/portlens/signals.mjs';
import {functions as F} from '../build/portlens/capture.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {directAtlas} from '../web/portlens-capture.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installRelief} from '../web/portpixel-relief.mjs';
import {installRelight} from '../web/portpixel-relight.mjs';
const {near,report,random}=suite('pixel irradiance and video');
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const video=directAtlas(A,S,F,lookup),R=raster(RI,RO);
const api={},seen=new Set();
const studio={ink:k=>({portpixel_relight,portpixel_raised,portpixel_relief,portpixel_rows})[k],
  provide:(path,fn)=>api[path]=fn,original:lookup,
  load:p=>p.includes('.video.')?video[p.split('.').slice(-2).join('.')]:R[p.split('.').at(-1)]};
installRelight(studio,installRelief(studio));
function check(key,...args){
  const path='KIT.procedural.pixelEffects.'+key;
  let expected;
  try{expected=lookup(path)(...args);}catch(e){
    assert.throws(()=>api[path](...args),{name:e.name,message:e.message});return;
  }
  near(expected,api[path](...args),key,0);seen.add(key);
}
function light(emission,options={}){
  const {height,normals,mask}=options;
  check('relight',emission,options);
  check('operations.fx%2Erelight.run',{emission,options,height,normals,mask});
}
for(const [width,height] of [[1,1],[1,5],[7,6]]){
  const source=(channels,scale=255)=>({width,height,channels,data:Float64Array.from({length:width*height*channels},(_,i)=>i%9?random()*scale:0)});
  for(const c of [1,2,3,4]){
    const emission=source(c),z=source(1,.5),mask=source(1);
    light(emission);
    light(emission,{radius:3.2,emitterHeight:1.1,strength:2.3,height:z,mask,sampleStep:2});
    light(emission,{normals:source(4),normalEncoding:'rgb8',sampleStep:3,emissionEncoding:'linear',mask});
    light({...source(c,2),colorSpace:'srgb-linear'},{normals:source(3),emitterHeight:-1});
    light(emission,{strength:0});
    light(emission,{radius:1});
    light(emission,{normals:z});
    light(emission,{height:z,heightScale:1e6});
    light(emission,{radius:0});
    for(const heightScale of [1,2])check('operations.fx%2Erelight.run',{emission,options:{heightScale},
      height:{format:original.KIT.procedural.graphImages.format,raster:z}});
    for(const options of [{},{artifacts:.8,phase:.3,phaseRate:-1.35,time:1.5},{lumaBandwidth:1,chromaBandwidth:1},
      {unknown:true},{phase:NaN},{time:Infinity}]){
      check('compositeVideo',emission,options);
      check('operations.fx%2EcompositeVideo.run',{source:emission,options},{time:.9});
    }
  }
}
const invalid={width:1,height:1,channels:1,data:[5000],colorSpace:'srgb-linear'};
light(invalid);light(invalid,{strength:0});light(invalid,{height:invalid,heightScale:4096});
light({width:91,height:91,channels:1,data:new Uint8Array(91*91).fill(255)},{radius:256});
assert.equal(seen.size,4);
report();
