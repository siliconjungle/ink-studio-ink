import assert from 'node:assert/strict';
import {KIT,suite,benchmark,referencePackage} from './physics-reference.mjs';
import {createStudio} from '../build/studio.mjs';
const {near,report}=suite('physics-review');
const bound=createStudio(referencePackage()),engines=[KIT,bound.studio.load().KIT];
for(const name of ['clip','create','open','pack'])assert.equal(bound.coverage['KIT.cloth.review.'+name].part,'physics');
function setup(k){
  const K=engines[k],api=K.cloth.review;
  let count=0;
  const B={count:()=>count,iso:()=>count++,P:[[0,0,0],[.3,.1,.2],[.6,.4,.5],[.8,.9,.7]]};
  const panel=K.cloth(B,{nu:4,nv:6,substeps:3});
  const preview=api.create(panel,{fps:60,maxSeconds:2,minimum:.56,quietFor:.17,speed:.6});
  const regions=preview.regions().slice();
  regions[10]='protected';
  preview.setRegions(regions);
  preview.start(panel.restPose(),{sourceTime:1.39,gravity:[0,-.1,.02],
    pinAt:(i,p,t)=>[p[0],p[1]+.004*Math.cos(t*i),p[2]]});
  return {api,panel,preview};
}
const runs=engines.map((_,k)=>setup(k));
for(let i=0;i<=130;i+=3)near(...runs.map(r=>r.preview.advance(i/60)),'settling',1e-12);
const takes=runs.map(r=>r.preview.bake());
near(...takes.map(t=>t.toJSON()),'baked',0);
async function codecs(takes,step){
  const packed=await Promise.all(takes.map((t,k)=>runs[k].api.pack(t,{step})));
  near(...packed,'portable bake stream',0);
  const opened=await Promise.all(packed.map((p,k)=>runs[1-k].api.open(p)));
  near(...opened.map(t=>t.toJSON()),'cross-decoded',0);
  for(let i=-8;i<=190;i+=3){
    near(...takes.map(t=>t.sample(i/71)),'interpolation',0);
    near(...opened.map(t=>t.sample(i/71)),'decoded interpolation',0);
  }
  await assert.rejects(runs[1].api.open({...packed[0],byteLength:1}),/Invalid compressed/);
}
await codecs(takes,.001);
const payload={format:'ink-cloth-bake-v1',nu:2,nv:2,fps:45,regions:['protected','pin','free','free'],
  frames:Array.from({length:92},(_,i)=>[0,i*.03,1,.1,1.2,i*.05,1e4*Math.sin(i),i*.002,i&1?0:-0,0,0,.4-i*.02])};
await codecs(runs.map(r=>r.api.clip(payload)),.002);
for(const {api,panel,preview} of runs){
  assert.equal(preview.discard().phase,'idle');
  assert.throws(()=>preview.advance(.1),/Start a preview/);
  assert.throws(()=>api.create(panel,{regions:['pin']}),/every grid point/);
  assert.throws(()=>api.clip({...payload,frames:[[1e90]]}),/Invalid cloth/);
  await assert.rejects(api.pack(payload,{step:0}),/positive/);
  const job=api.create(panel,{maxSeconds:1,minimum:.2,quietFor:.8,speed:.00000001});
  job.start(panel.restPose(),{gravity:[.1,-1,.3]});
  assert.equal(job.advance(1).phase,'unsettled');
  assert.throws(()=>job.bake(),/settle/);
}
report();
benchmark('sample compressed cloth timeline',k=>takes[k],(t,i)=>t.sample(i%43/47),256);
