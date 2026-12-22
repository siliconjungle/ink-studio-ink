import assert from 'node:assert/strict';
import {KIT,suite,benchmark,referencePackage} from './physics-reference.mjs';
import {createStudio} from '../build/studio.mjs';

const {near,report}=suite('physics-stage');
const bound=createStudio(referencePackage()),engines=[KIT,bound.studio.load().KIT];
const roots=[{p:[0,1,0],n:[0,1,0]},{p:[.48,1,-.3],n:[.1,.9,-.1]}];
function scene(k,kind){
  const kit=engines[k];
  let count=0;
  const B={count:()=>count,iso:()=>count++,P:[[0,0,0],[.3,.1,.2],[.6,.4,.5],[.8,.9,.7]]};
  const wind=(x,y,z,t)=>[.26*Math.cos(x+t),.1+.31*z,.23*y];
  const opt={substeps:3,n:9,roots,seed:11,wind,nu:6,nv:5,from:[-.3,1,0],to:[1,1.1,.4],
    kind:kind==='chain'?'chain':undefined,tear:kind==='torn'?1.4:0};
  const system=(kind==='hair'?kit.hair:kind==='blades'?kit.xpbd.blades:
    ['rope','chain'].includes(kind)?kit.xpbd.rope:kit.cloth)(B,opt);
  const stage={time:0,D:new Float32Array(16*count),base:new Float32Array(16*count),rows:new Uint8Array(1+count/512)};
  system.bind?.(stage);
  if(kind==='cloth')system.drawPose(stage,system.restPose());
  function tick(i){
    stage.time=i/48;
    if(kind==='torn'&&i===5)system.sim.cut([.8,1.35,0],.24);
    system.update(1/48,stage.time,stage);
  }
  return {stage,system,count,tick};
}
for(const kind of ['cloth','torn','rope','chain','hair','blades']){
  const runs=engines.map((_,k)=>scene(k,kind));
  assert.ok(runs[0].count>0);
  if(kind==='cloth')near(...runs.map(r=>[r.system.splatBinding(),r.system.makeProxy().motion()]),'bindings');
  for(let i=1;i<=20;i++){
    for(const r of runs)r.tick(i);
    near(...runs.map(r=>[r.stage,r.system.sim.motion()]),kind+'/'+i,1e-8);
  }
  if(kind==='torn')assert.ok(runs[1].system.sim.torn>0);
}
for(const points of [[0,1],[0,1,2],{at:0,x:1,z:2}]){
  const states=engines.map(k=>{
    const sim=k.xpbd.sim();
    for(const p of [[0,1,0],[1,1,0],[1,1,1]])sim.point(p);
    const st={D:new Float32Array([.1,.3,-.2,1,.62,.04,.01,0,.5,.02,.42,0,0,0,0,0]),rows:new Uint8Array(1)};
    const job=k.xpbd.carry(st,[0],sim,points);
    sim.X[1]=1.18;sim.X[7]=.84;
    job.update(1/60,.4);return st;
  });
  near(...states,'suspended prop',1e-8);
}
report();
benchmark('splat cloth pose',k=>scene(k,'cloth'),(r,i)=>r.tick(i),12);
benchmark('splat hair pose',k=>scene(k,'hair'),(r,i)=>r.tick(i),12);
