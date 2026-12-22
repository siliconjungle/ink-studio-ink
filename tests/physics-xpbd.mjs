import assert from 'node:assert/strict';
import {KIT,suite,benchmark} from './physics-reference.mjs';
import {functions} from '../build/physics/xpbd.mjs';
import {xpbd} from '../web/physics-xpbd.mjs';

const {near,calls,report,vec,number}=suite('physics-xpbd');
const engines=[KIT.xpbd,xpbd(functions)],compare=calls(...engines);
for(const bend of [0,1e-4])for(const guard of [false,true])for(const n of [2,3,9,96])
  compare('ropeLinks',n,.005,1.7,bend,guard);
for(const [nu,nv] of [[2,3],[17,19],[25,25]])
  compare('clothGrid',{nu,nv,at:vec(),u:vec(),v:vec(),tear:(x,y)=>1.2+x*.23+y*.07});
const field=engines.map(k=>k.contactField((x,y,z,t)=>Math.hypot(x,y-t,z)-1,{friction:.32,tolerance:.01,fallback:[0,1,0]}));
const gusts=engines.map(k=>k.gust([1,.7,-1.4],{turn:.21}));
const flows=engines.map(k=>k.fromFlow((x,y,z,t,out)=>{out[2]+=x+t;}));
for(let i=0;i<100;i++){
  const p=i?vec():[0,0,0],previous=vec(),t=i*.007;
  near(...gusts.map(g=>g(...p,t)),'wind');
  near(...flows.map(g=>g(...p,t)),'flow');
  near(...field.map(f=>f.hit(p,t,.27)),'hit');
  near(...field.map(f=>f.project(0,p,previous,.27,t)),'project');
}

function build(k,cloth,pins=false){
  const api=engines[k],tears=[];
  const grid=cloth?api.clothGrid({nu:6,nv:4,at:[-.5,.7,0],u:[1,-.2,.1],v:[0,.1,.68]}):
    {points:Array.from({length:17},(_,i)=>[i*.1,.6-i*.024,.03]),links:api.ropeLinks(17,.001,1.7,.003,true),faces:[]};
  const sim=api.sim({damp:.31,substeps:4,wind:gusts[k],sdf:(_,y)=>y,
    spheres:[{c:[.28,.25,.11],r:.29}],substepPins:pins,fixedStep:pins,
    acceleration:(i,t)=>i%3?[.13,t*.05,-.14]:null,onTear:(i,ratio)=>tears.push([i,ratio]),
    projectBatch(X,P,W,t){if(t>.27)X[8]=Math.max(-.04,X[8]);},project:field[k].project});
  grid.points.forEach((p,i)=>{sim.point(p,1+i*.13);if(i%2)sim.drag(i,.61);});
  for(const {a,b,compliance,ratio,guards} of grid.links)sim.link(a,b,compliance,ratio,guards);
  for(const {nodes,diagonal} of grid.faces)sim.face(...nodes,1,[diagonal]);
  sim.link(0,1,.005,1.25,[],t=>.14+.1*Math.sin(3*t));
  sim.tie(3,t=>[.45,.75,.34*Math.cos(t)],.0015);
  sim.pin(0,t=>[-.4,.77,.3*Math.cos(2*t)]);
  return {sim,tears};
}
for(const cloth of [false,true])for(const pins of [false,true]){
  const runs=engines.map((_,k)=>build(k,cloth,pins));
  const step=(r,i)=>r.sim.step(i%13?1/60:1/20,i/60);
  for(let i=0;i<61;i++){
    for(const run of runs){
      step(run,i);
      if(i===12)run.sim.restoreMotion(JSON.parse(JSON.stringify(run.sim.motion())));
      if(i===30)run.sim.cut(Array.from(run.sim.X.slice(9,12)),.035);
    }
    near(...runs.map(r=>[r.sim.motion(),r.sim.torn,r.tears]),'step '+cloth+'/'+pins+'/'+i,0);
  }
}
for(const engine of engines){
  const sim=engine.sim({spheres:Array.from({length:16},(_,i)=>({c:[0,i,0],r:.1}))});
  for(let i=0;i<270;i++)sim.point([i*.03,.1,0]);
  sim.step(1/60,0);
  assert.equal(sim.n,270);assert.equal(sim.X.length,1536);
  assert.throws(()=>sim.step(.1,1,0),/positive integer/);
  assert.throws(()=>sim.resetPose([1,2,3]),/XYZ/);
  assert.throws(()=>sim.restoreMotion({...sim.motion(),broken:[false]}),/motion/);
}
report();
for(const cloth of [false,true])benchmark(cloth?'cloth':'rope',k=>build(k,cloth),
  ({sim},i)=>sim.step(1/60,i/60),24);
