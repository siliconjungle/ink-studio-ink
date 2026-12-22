import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as M} from '../build/geometry/math.mjs';
import {functions as I} from '../build/animation/motion.mjs';
import {functions as X} from '../build/physics/xpbd.mjs';
import {xpbd} from '../web/physics-xpbd.mjs';
import {math} from '../web/geometry.mjs';
import {motion} from '../web/animation-motion.mjs';

const {near,vec,number,random,report}=suite('Animation, clips, IK, gait and secondary motion');
const J=original.KIT,K=motion(I,{kf:math(M).kf,xpbd:xpbd(X)});
for(let i=0;i<1200;i++){
  const a=vec(3,4),target=i%5?vec(3,6):a.slice(),pole=i%8?vec():[0,0,0];
  const args=[a,target,.2+random()*5,.2+random()*5,pole];
  const expected=J.ik2(...args),actual=K.ik2(...args);
  near(expected,actual,'ik2');
  assert.equal(actual.tip===target,expected.tip===target);
}
for(const floor of [false,true])for(const stiff of [0,.18,1]){
  const p=Array.from({length:9},(_,i)=>[.12*i,1-.2*i,.31*i]);
  const traces=[[],[]];
  const ropes=[J,K].map((kit,j)=>kit.rope(p,{
    stiff,thick:.16,floor:floor&&((x,z)=>{traces[j].push([x,z]);return .08*Math.sin(x+z);})
  }));
  const pinned=ropes[1].P.slice();
  for(let i=0;i<144;i++){
    const m=J.M.rot([0,1,0],.17*i);
    const frame=i%2?[m.slice(0,3),m.slice(3,6),m.slice(6)]:null;
    const anchor=[Math.sin(i*.1),.5+.33*Math.cos(i*.16),0];
    const values=ropes.map(r=>r.step(i%9?.016:.06,anchor,frame));
    for(let j=0;j<pinned.length;j++)assert.equal(values[1][j],pinned[j]);
    near(values[0],values[1],'rope',1e-8);
    near(traces[0],traces[1],'terrain',1e-8);
    traces.forEach(t=>t.length=0);
  }
}
const events=[[],[]];
const walkers=[J,K].map((kit,j)=>kit.gait({feet:[{home:[.25,0]},{home:[-.25,0],group:1},{home:[.4,.7]}],
  ground:(x,z)=>Math.sin(x)*.1+Math.cos(z)*.22,lifted:f=>events[j].push(['up',f.group]),
  planted:f=>events[j].push(['down',f.group]),lead:.42}));
for(let i=0;i<400;i++){
  const body={p:[i*.02,1,Math.sin(i*.028)],yaw:.008*i,v:[1.2,Math.cos(i*.028)]};
  const [a,b]=walkers.map(g=>[g.update(.016,body),g.steps,g.height]);
  near(a,b,'gait');near(events[0],events[1],'foot events');
}
const machines=[J,K].map((kit,j)=>{
  const idle=kit.clip({dur:1,loop:true,tracks:{angle:[0,0,.48,90,'back',1,0]},cues:[[.43,'tick']]});
  const cast=kit.clip({dur:.4,tracks:{angle:[0,0,.4,-91,'smooth'],scale:[0,1,.4,1.3]},cues:[[.26,'release']]});
  return kit.machine({start:'idle',states:{idle:{clip:idle,on:{go:'cast'}},cast:{clip:cast,then:'idle'}},
    cue:(...args)=>events[j].push(args.slice(0,2)),enter:key=>events[j].push(['enter',key])});
});
for(let i=0;i<380;i++){
  const dt=.016+number(.01);
  if(i%71===20)for(const m of machines)m.fire('go');
  const [a,b]=machines.map(m=>[m.update(dt),m.state,m.fade,m.time,m.from]);
  near(a,b,'machine');near(events[0],events[1],'cues');
}
report();
