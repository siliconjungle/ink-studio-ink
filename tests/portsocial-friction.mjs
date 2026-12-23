import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/friction.mjs';
import {friction} from '../web/portsocial-friction.mjs';
const ref=original.KIT.world.stickSlip,port=friction(I,original.KIT),s=suite('stick-slip contact histories');
function run(fn){try{return {value:fn()};}catch(error){return {error:[error.name,error.message]};}}
function compare(label,fn){
  const left=run(()=>fn(ref)),right=run(()=>fn(port));
  assert.deepStrictEqual(right,left,label);
  s.near(left,right,label,0);
  return right.value;
}
for(const [key,lo,hi] of [['stiffness',1,1e8],['staticFriction',0,4],['kineticFriction',0,.84],
  ['slipScale',.0001,100],['roughness',0,.8],['minInterval',.008,.2],['gain',0,4],['body',70,1800],
  ['decay',.025,.22],['hardness',0,1]]){
  for(const value of [lo,hi,lo-.00001,hi+.00001,null,'1',NaN,Infinity,undefined])
    compare(key,api=>api.compile({[key]:value}));
}
for(const raw of [null,{},[],{extra:0}])compare('invalid config',api=>api.compile(raw));
const at=[0,1,2],material={id:'metal'};
function lifecycle(api,raw,seed,history){
  const contact=api.contact(api.compile(raw),'wheel',seed,1.5);
  const pulses=history.flatMap(([time,speed,load,frictionState,friction])=>
    contact.update({speed,load,frictionState,friction,at,material,cue:'slide'},time));
  pulses.push(...contact.finish(history.at(-1)[0]+.2),...contact.finish(20));
  for(const pulse of pulses){
    assert.equal(pulse.at,at);assert.equal(pulse.material,material);
  }
  return pulses;
}
const steps=[[0,.5,3,'stick'],[.1,.5,3,'slip'],[.23,.6,5,'slip',.7],[.24,0,5,'stick'],
  [.4,.2,0],[.4,.5,2],[2.5,.5,2,'slip'],[2.7,.1,1,'stick'],[2.8,.11,2,'slip',0]];
const phases=compare('phase transitions',api=>lifecycle(api,{},3,steps)).map(pulse=>pulse.pulse.phase);
for(const phase of ['catch','slip','breakaway'])assert.ok(phases.includes(phase));
for(const raw of [{},{gain:0},{stiffness:4,roughness:0},{minInterval:.2,roughness:.8},
  {staticFriction:.4,kineticFriction:.4},{minInterval:.008}]){
  for(let seed=0;seed<8;seed++){
    const history=Array.from({length:16},(_,i)=>[i*.04,i%6===0?0:s.random()*2,s.random()*5,
      ['stick','slip',undefined][i%3],i%4?s.random():undefined]);
    assert.ok(compare('seed '+seed,api=>lifecycle(api,raw,seed,history)));
  }
}
s.report();
