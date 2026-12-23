import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/events.mjs';
import {animationEvents} from '../web/animation-events.mjs';

const {near,report}=suite('Named animation cues, reverse playback, duplicate times, loop boundaries and event windows');
const A=original.KIT.anim.animationEvents,B=animationEvents(I,path=>path.split('.').reduce((o,k)=>o[k],original));
const events=[
  {time:.27,name:'step',data:{foot:'left',normal:[0,1,0]}},
  {time:.3,name:'finish'},{time:0,name:'start'},{time:.2,id:'b',name:'sound'},
  {time:.2,id:'a',name:'hit',data:[2,3]},{time:.1,name:'release'}
];
const input=structuredClone(events);
const before=A.prepare(events,.3),after=B.prepare(input,.3);
near(before,after,'sorted events');
input[0].data.normal[0]=7;
near(before,after,'detached events');
assert.equal(original.KIT.procedural.data.isImmutable(after),true);
assert.ok(Object.isFrozen(after.find(e=>e.name==='step').data.normal));
for(const invalid of [null,[null],new Array(10001),[{name:' ',time:0}],[{name:'toString',time:0}],
  [{name:'door',time:-1}],[{name:'door',time:.301}],[{name:'door',time:'0'}],
  [{name:'door',time:.2,label:'arbitrary'}],[events[3],events[3]]]){
  assert.throws(()=>A.prepare(invalid,.3));
  assert.throws(()=>B.prepare(invalid,.3));
}
for(const n of [0,1,2,3,11,31,32,33,257]){
  const unsorted=Array.from({length:n},(_,k)=>({name:'event',time:(k*67%31)/100}));
  near(A.prepare(unsorted,.3),B.prepare(unsorted,.3),'stable schedule');
}
for(const x of [-Infinity,-1e140,-1,0,1e-16,.1,.3,.1+.2,1,100,1e140,Infinity,NaN])
  for(const y of [x,x-Number.EPSILON,x+Number.EPSILON*7,.3,-Infinity,Infinity,NaN])
    near(A.due(x,y),B.due(x,y),'precision boundary',0);
const cues=[[0,'begin'],{time:.2,id:'cue'},[.3,'end'],{type:'freeze',time:.1,duration:.3},
  [.31,'outside'],[-1,'early'],null,{name:'disabled',time:.01,enabled:false}];
for(const loop of [true,false,undefined])for(const playback of ['clip','once','loop'])for(const speed of [0,-1,-.6,.8,2]){
  const options={speed,playback},clip={loop,dur:.3,cues,animationEvents:after};
  const a=A.track(clip,options),b=B.track(clip,options);
  near(a.rows,b.rows,'playback ordering',0);
  near(a.span,b.span,'playback span',0);
  near(a.loop,b.loop,'playback loop');
  assert.ok(b.rows.every(row=>row.event.id.startsWith('cue:')||after.includes(row.event)));
  for(const cycle of [0,1,3,4,9007199254740991])
    for(let i=0;i<=a.rows.length;i++)near(a.time(i,cycle),b.time(i,cycle),'cycle',0);
  for(const t of [-1,-.05,0,.1,.2,.3,.1+.2,.6-.0000000000000001,1,2,6]){
    near(a.sample(t),b.sample(t),'playhead',0);
    near(A.between(clip,t,t+.36,options),B.between(clip,t,t+.36,options),'crossed cues',0);
  }
}
const cycle={dur:.3,loop:true,cues};
for(const [start,end,config] of [[2,1],[0,Infinity],[0,5e5],[0,1000],[0,1001],[0,1,{speed:NaN}],[0,2,{speed:Number.MIN_VALUE}]]){
  let expected,failure;
  try{expected=A.between(cycle,start,end,config);}catch(error){failure=error;}
  if(failure)assert.throws(()=>B.between(cycle,start,end,config),{name:failure.name,message:failure.message});
  else assert.deepEqual(B.between(cycle,start,end,config),expected);
}
assert.throws(()=>B.track(cycle).time(0,.5),RangeError);
for(const label of ['','\n','step','🔥'.repeat(64),'🔥'.repeat(65),'constructor','toString','__proto__',null,4])
  near(A.nameOK(label),B.nameOK(label),'event name');
const bindings={step:[{type:'sound',cue:'step'},{type:'contact',contact:'toe',action:'plant'},
  {type:'effect',effect:'shake',settings:{duration:.35,color:[255,44,0],easing:'linear'}}],
  lift:[{type:'sound',cue:'tap',gain:.3,contact:'ankle'},{type:'contact',contact:'toe',action:'release'}]};
const plan=A.responses(bindings),copy=B.responses(bindings);
near([...plan.contacts],[...copy.contacts],'contacts');
near([...plan.routes],[...copy.routes],'response routes');
assert.ok(Object.isFrozen(copy.routes.get('step')[2].settings.color));
assert.notEqual(copy.routes.get('step')[2].settings,bindings.step[2].settings);
for(const value of [null,[],{tap:[]},{a:Array(33).fill({type:'sound',cue:'ok'})},{bad:[null]},
  {step:[{type:'effect',effect:'freeze'}]},{step:[{type:'effect',effect:'shake',settings:{color:[0,-1,2]}}]},
  {step:[{type:'sound',cue:'step',gain:-.2}]},{step:[{type:'contact',contact:'toe',action:'stop'}]}]){
  let failure;
  try{A.responses(value);}catch(e){failure=e;}
  assert.ok(failure);
  assert.throws(()=>B.responses(value),{name:failure.name,message:failure.message});
}
function binding(api){
  const world={anim:{}},events=[],calls=[],pose={};
  const puppet={anim:world.anim,parts:{},pose,solve(){},point(){},setPoseSampler(fn){this.sample=fn;}};
  const machine={
    advance(dt){calls.push(dt);return {contacts:[],presentation:{x:2,y:1,scale:1,overlays:[]},
      events:[{type:'animation',name:'step'},{type:'sound',cue:'step'}]};},
    pose(out){out.body={pos:[1,2,3]};},reset(){calls.push('reset');return 1;}
  };
  const options={world,puppet,onEvent:e=>events.push(e.type),onSound:e=>events.push(e.cue)};
  assert.throws(()=>api.bind(machine,new Set(['toe']),options),/Missing/);
  const player=api.bind(machine,new Set(),options);
  assert.ok(Object.isFrozen(player));
  for(const time of [0,.1,.1,.1-Number.EPSILON,.3])puppet.sample(time,.1,puppet);
  const frame=player.frame();
  assert.throws(()=>puppet.sample(.05,.1,puppet),RangeError);
  assert.equal(player.reset(),1);
  assert.equal(player.frame(),undefined);
  return {world,events,calls,pose,frame};
}
near(binding(A),binding(B),'sampler bridge',0);
report();
