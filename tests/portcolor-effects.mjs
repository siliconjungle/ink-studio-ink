import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/effects.mjs';
import {effects} from '../web/portcolor-effects.mjs';

const {near,random,report}=suite('art-effects');
const before=original.ArtEffects,after=effects(I);
const palette=[0x112233,0x778899,0xff22bb,0x333333];
function compare(key,fn){near(fn(before),fn(after),key,0);}
function error(key,...args){
  compare(key,api=>{try{api[key](...args);}catch(e){return [e.name,e.message];}assert.fail(key);});
}
const all={glow:{radius:3,bands:2,rate:2},heat:{radius:3,up:2},emitter:{colors:[0,1,2]},
  cycle:[{colors:[0,1,2],rate:3},{colors:[1,2],material:'metal'}],
  reflection:{phase:-.5},trail:{frames:2},smear:{steps:6,duration:.65}};
for(const d of [false,true,null,{},all,{glow:true,trail:true,smear:true,heat:true},
  {cycle:{colors:['#123456','#ff0055']}}])compare('prepare',api=>api.prepare(d,palette));
for(const d of [1,{heat:{radius:13}},{cycle:{colors:[4]}},{trail:{frames:.5}},{glow:{colors:[]}}])error('prepare',d,palette);
error('history',{frames:25});
compare('history',api=>{
  const history=api.history({frames:2}),a={},b={},result=[];
  for(const [time,world,w] of [[1,a,3],[2,a,3],[2,a,3],[3,a,3],[2,a,3],[3,a,2],[4,b,2]]){
    const frame={time,world,w,h:1};
    history.push(frame);
    result.push([history.previous(20,w,1,world).map(f=>f.time),history.previous(time,w,1,world).length,
      history.previous(20,w,1,world).at(-1)===frame]);
  }
  history.clear();
  return [...result,history.previous(20,2,1,b)];
});
for(const size of [0,10,2055]){
  const frame={w:size,h:1,rgb:Uint8Array.from({length:size*3},(_,i)=>i%15)};
  compare('paletteUse',api=>api.paletteUse(frame,[...palette,palette[0]]));
  compare('paletteUse',api=>api.paletteUse({...frame,palette:[]}));
}
const w=9,h=6,n=w*h;
const coverage=Float32Array.from({length:n},random);
const frames=Array.from({length:6},(_,t)=>{
  const depth=new Float32Array(n).fill(4),emissionDepth=new Float32Array(n).fill(Infinity);
  const emission=new Float32Array(3*n),emissionMotion=new Float32Array(2*n);
  for(const p of [0,n-1,12+t,28+t,31+t]){
    emission.set([random(),random(),random()],p*3);
    emissionDepth[p]=p===0?5:3;
    emissionMotion.set([4.1,-1.25],p*2);
  }
  depth[11]=.1;
  const materialId=Uint8Array.from({length:n},(_,i)=>i%2);
  return {w,h,depth,emissionDepth,emission,emissionMotion,materialId,materials:['wood','metal']};
});
for(const time of [-.25,0,.5,1.25])compare('tintReflection',api=>{
  const rgb=new Float32Array(3*n).fill(.22),layer=api.prepare(all,palette).reflection;
  return [api.tintReflection(rgb,coverage,frames[2].emission,w,h,layer,time),rgb];
});
for(const d of [true,all,{heat:true},{trail:true},{smear:true},{cycle:all.cycle},{emitter:true}]){
  compare('apply',api=>{
    const history=api.history(),settings=api.prepare(d,palette),world={};
    return frames.map((passes,i)=>{
      const rgb=Uint8Array.from({length:n*3},(_,j)=>palette[Math.floor(j/3)%3]>>(16-8*(j%3))&255);
      const frame={w,h,rgb,...(i%2?{alpha:new Uint8Array(n)}:{})};
      const out=api.apply(frame,passes,settings,i*.09,{history,world,palette,haloSource:p=>p!==0});
      return [out,out.rgb===rgb,history.previous(1,w,h,world).length];
    });
  });
}
report();
