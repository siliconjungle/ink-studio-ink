import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as gait} from '../build/portlens/gait.mjs';
import {functions as performance} from '../build/portlens/performance.mjs';
import {installGait} from '../web/portlens.mjs';
const {near,report}=suite('Performance motion');
const api={},ref=original.KIT.performanceMotion;
installGait({ink:k=>({gait,performance})[k.slice(9)],provide(path,fn){
  const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');assert(!api[name]);api[name]=fn;
}});
assert.equal(Object.keys(api).length,9);
const call=(key,...args)=>near(ref[key](...args),api[key](...args),key,0);
const limits={max:.6};
call('style',1,2,3,4,5,limits);call('style');
assert.equal(api.style(null,'weight',undefined,false,[],limits).limits,limits);
for(const x of [-2,-.1,0,.01,.5,.57,.8,.99,1,2.4,Infinity,NaN]){
  call('clamp',x);call('clamp',x,-2,.2);call('smooth',x);
  call('pulse',x,0,.3,.7);call('accent',x);call('accent',x,1.2,3);
  for(const duty of [.5,.65,1])call('stride',x,.7,duty,.3,.05);
  call('drop',[x,1,.12],new Float32Array([.1,.2,.3]),1,.5);
}
for(const ratio of [0,.75,1,1.2])for(const hz of [0,3.4]){
  const a=ref.spring(.1),b=api.spring(.1);
  for(const dt of [0,.01,.1,-.1,.3,.015])near(a(3,dt,hz,ratio,.45),b(3,dt,hz,ratio,.45),'spring',0);
  a.reset(.75);b.reset(.75);near(a(-.2,.2,hz),b(-.2,.2,hz),'reset',0);
}
for(const ease of ['smooth','linear','step','bezier','out','in-sine','bounce','elastic']){
  const keys=[[.1,0,ease,[.15,.2,.9,.8]],[.4,2],[.9,0]];
  for(const loop of [true,false]){
    const a=ref.curve(keys,{loop}),b=api.curve(keys,{loop});
    for(const t of [-.9,0,.1,.23,.37,.4,.9,2.45])near(a(t),b(t),ease,0);
    keys[1][1]++;near(a(.3),b(.3),'mutable',0);
  }
}
assert.throws(()=>api.curve([]),TypeError);
assert.throws(()=>api.curve([[0,1],[2,3]],{loop:true}),RangeError);
report();
