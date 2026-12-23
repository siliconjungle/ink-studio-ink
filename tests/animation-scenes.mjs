import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as raised} from '../build/animation/raised.mjs';
import {bindKernel} from '../web/animation-parameters.mjs';
import {signatures} from '../web/animation-signatures.mjs';

const {near,number,vec,report}=suite('Generated body, impact, steering, flight and contact calculations');
const A=original.KIT.acts,B={};
const settings={P:A.PERFORMANCE,get F(){return A.FEEL;}};
for(const [path,signature] of Object.entries(signatures))B[path.split('.')[1]]=bindKernel(raised,signature,settings);

const options=[undefined,null,{}, {k:0,rate:0,phase:0}, {k:-.08,rate:1.2,phase:-3.8}, {k:NaN,rate:NaN}];
for(const time of [-1,-.1,0,.02,.045,.1,.18,.25,.42,.45,.495,1,1.3,2.4,3.4,10,NaN,Infinity]){
  for(const o of options)near(A.breathe(time,o),B.breathe(time,o),'breathing');
  for(const k of [undefined,0,-0,1,-1,.315,NaN,Infinity]){
    near(A.envelope(time,k),B.envelope(time,k),'envelope');
    near(A.fell(time,k),B.fell(time,k),'tree fall');
    for(const kind of ['tree','building','stone','wood',undefined]){
      near(A.hit(time,kind,k),B.hit(time,kind,k),'strike '+kind);
    }
  }
  for(const kind of ['work','fight','chop','mine',undefined,'custom',''])
    near(A.swingFollow(time,kind),B.swingFollow(time,kind),'follow '+kind);
}
const altered={P:structuredClone(A.PERFORMANCE),F:structuredClone(A.FEEL)};
const swing=bindKernel(raised,signatures['acts.swingFollow'],altered);
near(swing(.63,'custom'),A.swingFollow(.63,'custom'),'empty map slot');
altered.P.follow.custom=altered.P.follow.work;
near(A.swingFollow(.63,'work'),swing(.63,'custom'),'live map slot');
const envelope=bindKernel(raised,signatures['acts.envelope'],altered);
altered.F={...altered.F,rise:1.75};
assert.equal(envelope(4).rise,1.75);
for(const leg of [0,1,2,-1,.5]){
  for(const cycle of [-100,-Math.PI,0,.5,Math.PI,Math.PI*2,15.5,1e11,...Array.from({length:50},()=>number(25))])
    near(A.gait(cycle,leg),B.gait(cycle,leg),'gait');
}

function sample(action,time,duration,scratch){
  const times=[],buffer=[0,0];
  const result=action.smear(time,t=>{
    times.push(t);
    const p=scratch?buffer:new Float64Array(2);
    p[0]=Math.sin(t*62)*22;
    p[1]=Math.cos(t*28)*160;
    return p;
  },duration);
  return {times,result};
}
for(const p of [.3,.44,.44001,.45,.475,.499,.503,.51499,.515,1,NaN]){
  for(const duration of [0,1,2.5,3,NaN]){
    for(const scratch of [true,false])near(sample(A,p,duration,scratch),sample(B,p,duration,scratch),'callback '+p);
  }
}
near(A.smear(0),B.smear(0),'unused callback');
assert.throws(()=>B.smear(.49,()=>{throw Error('fixture');},2.5),/fixture/);
const pt=()=>({x:number(4),y:number(2),z:number(4)});
for(let i=0;i<30;i++){
  const flight={from:pt(),to:pt(),at:number(3),duration:number(3),arc:number(4)};
  if(i%3)flight.takeoffDuration=number();
  for(const offset of [-1,0,.01,.3,.7,1.2,1.8,3]){
    const t=flight.at+offset;
    near(A.bird(flight,t),B.bird(flight,t),'flight');
  }
  const origin=vec(),a=A.newLeaf(origin,number(),i),b=structuredClone(a);
  for(const t of [-1,0,.001,.18,.45,.69,.95,1.24,1.72,2.4,3.2,3.8,5,0]){
    const floor=i%3?number(.24):undefined;
    near(A.leaf(a,t,floor),B.leaf(b,t,floor),'fall');
    near(a,b,'landing time and persisted state');
  }
}
const leaf=Object.freeze(A.newLeaf([1,2,3],1,4));
near(A.leaf(leaf,.05),B.leaf(leaf,.05),'read-only airborne state');
assert.throws(()=>B.leaf(leaf,5),TypeError);
for(const age of [-1,0,1,5,12,34,48,60]){
  for(const count of [undefined,0,-3,-.5,1,2.9,6,11,NaN]){
    const patch=age%2?{x:1,z:2}:{x:-4,z:0,floor:.5};
    near(A.butterflies(patch,age,count),B.butterflies(patch,age,count),'patch');
    near(A.butterflies(patch,age,count,12),B.butterflies(patch,age,count,12),'short visit');
  }
}
const patch={x:-.75,z:.4};
near(A.butterflies(patch,2,4097),B.butterflies(patch,2,4097),'batch boundary');
near(A.butterflies(null,-1,Infinity),B.butterflies(null,-1,Infinity),'inactive patch');
report();
