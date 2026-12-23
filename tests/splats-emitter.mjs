import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/effects.mjs';
import {functions as F} from '../build/splats/fields.mjs';
import {splatFields} from '../web/splats-fields.mjs';
import {installEffects} from '../web/splats-effects.mjs';

const {near,report}=suite('Surface emission, packed stage rows, particle retirement and rebinding');
const A=original.KIT.splatEffects,B=splatFields(original.KIT,F);
installEffects({ink:name=>name==='splats_fields'?F:I,provide:(p,f)=>B[p.split('.').pop()]=f,
  load:p=>p==='KIT.splatEffects.births'?B.births:p.split('.').reduce((v,k)=>v[k],original)});
const stride=original.SurfaceLook.STRIDE;
const world={count:4,data:new Float32Array(64),surfaceData:new Float32Array(4*stride),
  surfaces:[{settings:{name:'ground'}},{settings:{name:'metal'}}]};
for(let i=0;i<4;i++){
  world.data.set([i,.5,-1,i?.7:0,0,0,0,0x589926,0,0,0,i===2?21:0,0,.31],16*i);
  world.surfaceData.set([1+i%2,1,0,0,.7],i*stride);
}
for(const spec of [{},{eye:[5,1,2],grazing:.97},{material:'ground',weight:hit=>hit.luma},{indices:[2],minLuma:.1}]){
  const run=api=>{
    const sample=api.surfaceSource(world,spec);
    const random=original.KIT.grow.dice(17);
    return Array.from({length:64},(_,i)=>sample(i/20,i,random));
  };
  near(run(A),run(B));
}
function run(api,color){
  const builder=original.makeBuilder(1,[0,0xffffff,0x003355],{initialCapacity:32});
  const system=api.emitter(builder,{source:api.surfaceSource(world),rate:15,end:1.1,
    lifetime:[.2,1.4],gravity:[.1,-1,0],drift:[0,.5,.1],color});
  const W=builder.finish({id:'fx'}),D=W.data;
  const st={W,D,N:W.count,base:D.slice(),rows:new Uint8Array(1),physicsOwned:{2:true}};
  assert.throws(()=>system.update(.1,0,st));
  system.bind(st);
  assert.throws(()=>system.bind(st));
  const frames=[];
  for(const t of [0,.2,.71,.84,1.36,2.1,5,.4]){
    system.update(.01,t,st);
    frames.push([D.slice(),st.base.slice(),st.rows.slice()]);
  }
  return {frames,particles:W.effectParticles};
}
for(const color of [undefined,1,(hit,random)=>random()>.5?2:1])near(run(A,color),run(B,color));
report();
