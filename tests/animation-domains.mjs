import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/domains.mjs';
import {functions as R} from '../build/animation/raised.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {timeDomains} from '../web/animation-domains.mjs';

const {near,report}=suite('Time domains, cues, fixed-step budgets, exact takes, checkpoint rollback and async updates');
const A=original.KIT.timeDomains,ref=path=>path.split('.').reduce((obj,key)=>obj[key],original);
const take=timecode(T,ref),B=timeDomains(I,R,take,path=>{
  assert.equal(path,'KIT.procedural.data.freeze');
  return ref(path);
});
assert.deepEqual(Object.keys(B).sort(),Object.keys(A).sort());
assert.equal(B.take,take.create);
const definition={
  domains:{
    animation:{parent:'movement',fps:24},movement:{parent:'simulation',rate:1.2},simulation:{step:1/60,maxSteps:4},
    camera:{fps:30,rate:.75},ui:{parent:'interface',fps:12,start:.015},
    drop:{step:1/90,maxSteps:3,backlog:'drop'},child:{parent:'drop',step:.01,maxSteps:2}
  },
  cues:[
    {id:'ease',type:'slow',time:.015,duration:.15,amount:.2,domain:'movement'},
    {id:'mute',type:'freeze',time:.015,duration:.02,domain:'camera'},
    {id:'chain',type:'slow',time:.05,duration:.3,amount:2,domain:'movement'},
    {id:'frame',type:'freeze',time:.05,duration:.06,domain:'simulation'},
    {id:'disabled',type:'slow',time:0,duration:5,enabled:false},
    {id:'hold.1',type:'freeze',time:.3,duration:.2}
  ]
};
function state(c){
  const ids=c.ids(),rows=ids.map(id=>{
    const value=c.read(id);
    assert.equal(c.read(id),value);
    assert.equal(Object.isFrozen(value),true);
    assert.equal(Object.isFrozen(value.steps),true);
    return value;
  });
  const {timeDomains,...frame}=c.frame({cameraTime:2});
  assert.equal(timeDomains,c);
  return {ids,wall:c.wall,epoch:c.epoch,frameId:c.frameId,rows,saved:c.snapshot(),frame};
}
const a=A.create(definition),b=B.create(definition);
const check=label=>near(state(a),state(b),label,0);
check('initial');
let checkpoint;
for(let i=0;i<61;i++){
  for(const clocks of [a,b]){
    if(i===4)assert.equal(clocks.hold('movement',.03),'hold.2');
    if(i===5)clocks.cancel('chain').cue({id:'shoot',type:'slow',time:clocks.wall,duration:.1});
    if(i===6)clocks.pause('camera');
    if(i===7)clocks.rate('drop',2.5).fps('ui',60);
    if(i===9)clocks.pause('camera',false).fps('camera',null);
    if(i===11)clocks.add('extra',{parent:'animation',rate:1.5});
    if(i===15)clocks.configure('extra',{parent:'interface',fps:7});
    if(i===20)clocks.configure('camera',{fps:23.976});
    if(i===33)clocks.restore(checkpoint);
    if(i===51)clocks.reset();
    const dt=i%6===0?0:i%7===1?.24:.003+i*.00071;
    assert.equal(clocks.advance(dt),clocks);
  }
  if(i===22)checkpoint=structuredClone(a.snapshot());
  check('frame '+i);
}
const restored=A.restore(checkpoint),port=B.restore(checkpoint);
for(const dt of [0,.1,1/120,1/60,.3]){
  restored.advance(dt);port.advance(dt);
  near(state(restored),state(port),'restored playback',0);
}
function outcome(fn){
  try{fn();return 'ok';}catch(e){return [e.name,e.message];}
}
for(const mutate of [
  c=>c.configure('animation',{parent:'animation'}),c=>c.configure('drop',{parent:'missing'}),
  c=>c.configure('simulation',{step:.001}),c=>c.read('missing'),c=>c.advance(-1),c=>c.advance(Infinity),
  c=>c.add('invalid name'),c=>c.fps('interface',0),c=>c.rate('camera',100),
  c=>c.add('a',{step:.1,start:.05}),c=>c.add('bad',{step:.02,fps:24}),
  c=>c.restore({...checkpoint,cues:[{id:'missing'}]}),
  c=>{const copy=c.snapshot();copy.domains.camera.requested=-1;c.restore(copy);},
  c=>{const copy=c.snapshot();copy.domains.simulation.tick+=5;c.restore(copy);},
  c=>{const copy=c.snapshot();copy.domains.simulation.settings.parent='simulation';c.restore(copy);}
]){
  const before=b.snapshot(),expected=outcome(()=>mutate(a)),actual=outcome(()=>mutate(b));
  assert.notEqual(expected,'ok');
  near(expected,actual,'invalid operation',0);
  assert.deepEqual(b.snapshot(),before);
  check('rollback');
}
for(const n of [1,32,33,34]){
  const domains=Object.fromEntries(Array.from({length:n},(_,i)=>['item'+i,{parent:i+1<n?'item'+(i+1):null}]));
  near(outcome(()=>A.create({domains})),outcome(()=>B.create({domains})),'clock depth');
  domains['item'+(n-1)].parent='item0';
  near(outcome(()=>A.create({domains})),outcome(()=>B.create({domains})),'clock cycle');
}
for(const options of [{step:1e-6,start:9e9,rate:64},{step:null,start:1e12,rate:1}]){
  const test=api=>{
    const c=api.create({domains:{failure:options}}),before=c.snapshot(),result=outcome(()=>c.advance(1e6));
    assert.deepEqual(c.snapshot(),before);
    return result;
  };
  near(test(A),test(B),'time precision limits',0);
}
function shots(api,clock){
  const c=api.create({domains:{simulation:{maxSteps:3}}}),frames=[];
  assert.throws(()=>c.frame({take:clock.at(5)}),/advance the time domains/);
  for(const i of [0,1,2,9,9,10,21,30,57,57,57]){
    const snap=clock.at(i);
    c.advanceTake(snap);
    const {timeDomains,...values}=c.frame({take:snap});
    assert.equal(timeDomains,c);
    frames.push([state(c),values,api.frame(null,{take:snap})]);
  }
  assert.throws(()=>c.advanceTake(clock.at(1)),/earlier take/);
  c.pause('simulation');
  assert.throws(()=>c.advanceTake(clock.at(58)),/matching locked root/);
  const options={foo:1};
  assert.equal(api.frame(null,options),options);
  return frames;
}
const options={fps:{numerator:24000,denominator:1001},cuts:[{frame:9,id:'jump'}]};
const expected=shots(A,A.take(options));
near(expected,shots(B,B.take(options)),'native frame registry',0);
near(expected,shots(B,A.take(options)),'pre-existing frame registry',0);
async function simulate(api){
  const c=api.create(),world={dt:1/120};
  let tick=2,fail=false;
  const view=()=>({world,time:tick*world.dt,tick});
  const run={view,step(){tick++;},async stepAsync(){if(fail)throw Error('interrupted');tick++;}};
  const drive=api.simulation(c,run,{maxSteps:2});
  c.advance(.25);
  const log=[drive.status(),drive.update(),drive.status()];
  const pending=drive.updateAsync();
  assert.equal(drive.status().busy,true);
  assert.throws(()=>drive.update(),/already in progress/);
  log.push(await pending);
  fail=true;
  await assert.rejects(drive.updateAsync(),/interrupted/);
  assert.equal(drive.status().busy,false);
  log.push(drive.update(),drive.status());
  world.dt=.01;
  assert.throws(()=>drive.update(),/step changed/);
  return log;
}
near(await simulate(A),await simulate(B),'simulation bridge',0);
report();
