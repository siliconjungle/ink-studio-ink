import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as E} from '../build/splats/effects.mjs';
import {functions as I} from '../build/splats/layers.mjs';
import {installEffects} from '../web/splats-effects.mjs';
import {installStamps} from '../web/portpixel-stamp.mjs';
import {functions as portpixel_stamp} from '../build/portpixel/stamp.mjs';
import {functions as portpixel_clock} from '../build/portpixel/clock.mjs';
const {near,random,vec,report}=suite('Projected motifs, field bands, raster animation and color transfers');
const A=original.SplatEffects,B={};
const stamps={};
installStamps({ink:k=>({portpixel_stamp,portpixel_clock})[k],
  provide:(p,fn)=>stamps[p.split('.').pop()]=fn});
installEffects({ink:k=>k==='splats_layers'?I:E,load:p=>p==='KIT.pixelStamps'?stamps:p.split('.').reduce((v,k)=>v[k],original),
  provide:(p,fn)=>B[p.split('.').pop()]=fn});
const colors=[[0,0,0],[1,.2,0],[.3,.5,.7],[0,1,1]],resolve=v=>colors[v??1];
const context={fields:{paint:{channels:['mask','u','v'],frame:t=>({sample:(k,u,v)=>k==='mask'?u+v+t:k==='u'?u:v})}}};
const input={field:'paint',maskChannel:'mask',revealChannel:'v',warpChannels:['u','v'],range:[-.3,.6],scale:.43,scroll:[.2,.11],ink:true};
const defs=['solid','stripes','hatch','dots','checker','chevrons','rings','contour'].map(pattern=>({...input,pattern,contourChannel:'u',colors:[1,2,3]}));
defs.push({pattern:'bands',field:'paint',bandChannel:'mask',bands:{stops:[{at:.1,color:1},{at:.6,color:2}],edge:{width:.05,color:3}}},
  {pattern:'raster',raster:{width:2,height:3,frames:[new Uint8Array(24).fill(20),new Uint8Array(24).fill(240)],repeat:true,wrap:true}},
  {pattern:'indexed',raster:{width:2,height:2,slots:[0,1,null,3],alpha:[10,120,255,241],wrap:true},cycles:{ink:{range:[0,3],period:.6,direction:'reverse',phase:-.3}}},
  {pattern:'palette-ramp',paletteRamp:{type:'grayscale',palette:[0,1,2],wrap:true}},
  {pattern:'hue-brightness',hueBrightness:{palette:[0,1,2],wrap:true},axes:{u:{signal:'wind',range:[.1,.95]}}},
  {pattern:'polar-colour',polar:{size:[1.2,.75],palette:[0,1,2,3]}},
  {...input,pattern:({u,x},out)=>{out[0]=u;out[3]=x;out[5]=.2;}});
const signals=new Map([['wind',{weather:true}]]);
const samples=Array.from({length:140},(_,i)=>({position:vec(),time:i/37-2,depth:random(),footprint:random()/4}));
function compare(make,key){
  const a=make(A),b=make(B);
  for(const name of ['palette','detailSize','reveals','boundAxes','weather','depth'])near(a[name],b[name],key);
  for(const s of samples){
    const args=[s,vec(),null,()=>.43];
    near(a.sample(...args),b.sample(...args),key);
  }
}
for(const def of defs)compare(api=>api.layer(def,context,resolve,{},signals),String(def.pattern));
const indexed={type:'indexed',raster:{width:2,height:2,wrap:true,fps:3,frames:[
  {slots:[null,0,2,1],alpha:[100,130,55,255]},{slots:[1,2,0,null]}]}};
const mask=A.prepareMask(indexed,context),inkMask=B.prepareMask(indexed,context);
for(const sample of samples)near(mask(sample),inkMask(sample));
const ramp={stops:[[0,0],[.5,1],[1,2]]};
for(const source of ['height','depth','luminance',{field:'paint',channel:'mask'},s=>s.time>0?1:undefined])
  compare(api=>api.colorCurve({ramp,source},context,resolve),'curve');
compare(api=>api.colorCurve({paletteRamp:{type:'grayscale',palette:[0,1,2]}},context,resolve),'palette');
const lut={size:2,data:Array.from({length:24},random)};
compare(api=>api.colorLut({lut},resolve),'lut');
compare(api=>api.colorStack({stack:{name:'grade',steps:[{type:'lut',lut}]}},resolve),'stack');
assert.throws(()=>B.layer({pattern:'not-a-motif'},context,resolve),RangeError);
report();
