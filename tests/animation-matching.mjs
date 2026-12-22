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
report();
