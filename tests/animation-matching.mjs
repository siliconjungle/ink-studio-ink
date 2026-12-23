import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/matching.mjs';
import {motionMatching} from '../web/animation-matching.mjs';
const {near,number,vec,report}=suite('Motion-matched locomotion');
const J=original.KIT.motionMatching,K=motionMatching(I);
for(const count of [2,4,8]){
  const feet=Array.from({length:count},(_,i)=>({home:[i%2?.3:-.3,.42*(Math.floor(i/2)-.5)],group:i%2}));
  const indices=[J,K].map(kit=>kit.bake({feet}));
  near(indices[0].size,indices[1].size);
  for(let i=0;i<112;i++){
    const input={phase:i%5*.162,feet:feet.map(()=>vec()),eligible:i%2?[0]:[0,1],
      velocity:vec(2,3),goal:vec(2,3),heading:number(4)};
    const [expected,actual]=indices.map(index=>index.search(input));
    near(expected,actual,'search');
  }
  const events=[[],[]];
  const walkers=[J,K].map((kit,j)=>kit.bind({feet,motionMatching:true,ground:(x,z)=>.1*Math.sin(x+z),
    lifted:f=>events[j].push(['lift',f.index]),planted:f=>events[j].push(['plant',f.index])}));
  const reasons=new Set();
  for(let i=0;i<290;i++){
    const body={p:[.03*i,.14,.67*Math.cos(i*.05)],v:[1.8,.13],yaw:.018*i,
      intent:{v:i%8>=5?[1,2]:[1,-1]}};
    const [a,b]=walkers.map(g=>[g.update(1/60,body),g.match,g.height,g.steps]);
    near(a,b,'steer '+i);near(events[0],events[1]);
    if(a[1])reasons.add(a[1].reason);
  }
  assert.deepEqual([...reasons],['step','steer']);
}
for(const kit of [J,K]){
  assert.throws(()=>kit.bake({feet:[]}),/feet/);
  assert.throws(()=>kit.bind({motionMatching:{intentSpeed:-1}}),/steering/);
}
for(const scale of [1,1e-200]){
  const feet=[{home:[.1,0]},{home:[-.1,0]}];
  const goal=[.3*scale,.4*scale];
  const walkers=[J,K].map(kit=>kit.bind({feet,motionMatching:{intentSpeed:Math.hypot(...goal)}}));
  for(const [x,v] of [[0,[0,0]],[.15,goal]]){
    const [a,b]=walkers.map(w=>w.update(1/60,{p:[x,0,0],yaw:0,intent:{yaw:0,v}}));
    near(a,b,'steering threshold');
  }
  assert.equal(walkers[1].steps,1);
}
for(const [speeds,headings,phaseSamples] of [
  [[0,.05,3.4,17,20],[-170,90,0,85,135],16],
  [[0,1],Array.from({length:24},(_,i)=>15*(i-12)),3]
]){
  const feet=[{home:[0,0]},{home:[0,0]}];
  const [js,ink]=[J,K].map(kit=>kit.bake({speeds,headings,phaseSamples,feet}));
  near(js.size,ink.size);
  speeds.fill(0);headings.fill(0);feet[1].home[0]=1; // The baked index owns its inputs.
  const tie={feet:[[0,0,0],[0,0,0]],eligible:[1,0,1],velocity:[0,0],goal:[0,0],heading:0};
  near(js.search(tie),ink.search(tie),'first eligible tie');
  assert.equal(ink.search(tie).foot,1);
  for(const phase of [0,Number.MIN_VALUE,.5,1-Number.EPSILON]){
    for(let i=0;i<12;i++){
      const q={...tie,phase,velocity:vec(2,15),goal:vec(2,19),heading:number(9),feet:[vec(),vec()]};
      near(js.search(q),ink.search(q),'custom bands '+phase);
    }
  }
  const overflow={...tie,goal:[Number.MAX_VALUE,0]};
  near(js.search(overflow),ink.search(overflow),'distance overflow');
  assert.throws(()=>ink.search({...tie,phase:1}),/entry-pose/);
}
// Repeat the steering workload in short, alternating batches. Each batch spans
// both intent switches. Timing is diagnostic only, replay parity is required.
const updates=[J,K].map(kit=>{
  const gait=kit.bind({feet:[{home:[.2,0]},{home:[-.2,0],group:1}],
    motionMatching:true,ground:(x,z)=>.07*Math.sin(x+z)});
  return i=>{
    gait.update(1/60,{p:[.03*i,.15,.3*Math.sin(i*.05)],v:[1.8,.13],yaw:.018*i,
      intent:{v:i%8>=5?[1,2]:[1,-1]}});
    return gait.height+gait.steps;
  };
});
const timings=[[],[]];
for(let batch=0;batch<40;batch++){
  const sums=[0,0];
  for(const which of batch%2?[0,1]:[1,0]){
    const step=updates[which],start=performance.now();
    let sum=0;
    for(let i=batch*8;i<batch*8+8;i++)sum+=step(i);
    const milliseconds=performance.now()-start;
    if(batch>=8)timings[which].push(milliseconds);
    sums[which]=sum;
  }
  near(sums[0],sums[1],'contact replay '+batch);
}
function times(samples){
  samples.sort((a,b)=>a-b);
  const perUpdate=ms=>Math.round(ms*1000/8);
  const quantile=p=>perUpdate(samples[Math.ceil(samples.length*p)-1]);
  return {mean:perUpdate(samples.reduce((a,b)=>a+b,0)/samples.length),median:quantile(.5),
    p95:quantile(.95),p99:quantile(.99),max:quantile(1),batchesOver50ms:samples.filter(t=>t>50).length};
}
console.log(JSON.stringify({contactUpdateUs:{js:times(timings[0]),ink:times(timings[1])}}));
report();
