import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/effects.mjs';
import {installEffects} from '../web/splats-effects.mjs';

const A=original.SplatEffects,B={},paths={};
installEffects({ink:()=>I,provide:(p,fn)=>paths[p]=fn,load:p=>p.split('.').reduce((v,k)=>v[k],original)});
for(const key of Object.keys(A))B[key]=paths['SplatEffects.'+key];
const {near,vec,number,report}=suite('Projection and spatial masks');
for(const key of ['project','prepareMask'])assert.equal(B[key],paths['KIT.splatEffects.'+key]);
for(const v of [[],[1,,2],[0,1,2],[1,Infinity,3],new Float32Array(3)])near(A.vector(v,3),B.vector(v,3));
for(const type of ['plane','cylinder','ribbon']){
  for(let i=0;i<15;i++){
    const spec={type,points:Array.from({length:2+i},()=>vec()),along:vec(),across:vec(),up:vec(),origin:vec(),radius:1.5};
    const a=A.project(spec),b=B.project(spec);
    for(const p of [...spec.points,...Array.from({length:60},()=>vec(3,4))])near(a(p),b(p),type);
  }
}
for(const spec of [{along:[0,0,0]},{across:[1,0,0]},{type:'cylinder',radius:-1},{type:'ribbon',points:[[0,1,0],[0,2,0]]},{type:'other'}]){
  assert.throws(()=>A.project(spec),e=>{assert.throws(()=>B.project(spec),{name:e.name,message:e.message});return true;});
}
const field={channels:['wet'],revision:0,frame:t=>({sample:(k,u,v)=>u-v+t})};
const context={fields:{water:field},query:{probe:(id,[x])=>({status:'ok',value:[{v:x}]})}};
const defs=[{type:'axis',axis:[2,3,4],origin:[.1,-.1,.2]},
  {type:'query',field:'water',path:[0,'v']},
  {type:'field',field:'water',channel:'wet'},
  {type:'indexed',raster:{width:2,height:2,slots:[0,null,1,2],alpha:[0,255,77,111],wrap:true}}];
for(const channels of [3,4])for(const wrap of [true,false])
  for(const channel of ['red','green','blue','alpha','luminance']){
    const frames=Array.from({length:3},(_,i)=>Uint8Array.from({length:6*channels},(_,k)=>i*23+k*37));
    defs.push({type:'texture',channel,offset:[-.1,.03],scale:[.8,1.2],raster:{width:2,height:3,frames,channels,fps:4,wrap,repeat:wrap}});
  }
for(const def of defs)for(const interpolation of ['linear','smooth','step'])for(const invert of [true,false]){
  const settings={...def,range:[-.2,.6],interpolation,invert,space:invert?'rest':'world'};
  for(const method of def.type==='field'?['fieldMask','prepareMask']:['prepareMask']){
    const a=A[method](settings,context),b=B[method](settings,context);
    for(let i=0;i<64;i++){
      const s={position:vec(),worldPosition:vec(),time:number(3)};
      if(i%8===0)field.revision++;
      near(a(s),b(s),def.type);
    }
  }
}
report();
