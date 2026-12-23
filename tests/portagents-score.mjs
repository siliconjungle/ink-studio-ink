import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/score.mjs';
import {installScore} from '../web/portagents.mjs';

const {near,report}=suite('gesture score and player'),W=original.KIT.world,api={};
installScore({ink(key){assert.equal(key,'portagents_score');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,['compile','prepare'].includes(key));
    assert(!api[group]?.[key]);(api[group]??={})[key]=fn;
  }});
function check(key,run){
  const expected=run(W),actual=run(api);
  assert.deepEqual(actual,expected,key);near(expected,actual,key,0);return actual;
}
function fail(run){try{run();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const asset={format:'ink-studio/gesture-score',version:1,id:'sweep',revision:1,rate:20,
  channels:{hand:{type:'vec3',base:[0,1,-1],limits:{min:-2,max:3,maxSpeed:[3,2,4],maxAcceleration:6}},
    weight:{type:'number',base:0,limits:{maxSpeed:5}},open:{type:'number',base:2,limits:{max:2}}},
  gestures:[
    {id:'wide',start:.5,end:2,leadIn:.5,release:.5,weight:.7,targets:{hand:{keys:[
      {at:0,value:[2,1,8]},{at:.25,value:[-1,0,2]},{at:1,value:[4,2,0]}]},weight:2,open:4}},
    {id:'wide2',channel:'hand',start:1,end:2,leadIn:.2,release:.1,weight:.6,target:[3,2,1]},
    {id:'add',channel:'hand',start:.5,end:1.5,priority:1,blend:'add',curve:'linear',target:[.25,.75,-2]},
    {id:'a',channel:'hand',start:0,end:1,priority:0,target:[1,2,3]},
    {id:'step',channel:'weight',start:0,end:3,curve:'linear',target:{interpolation:'step',keys:[{at:.1,value:1},{at:.4,value:4}]}},
    {id:'zero',channel:'weight',start:0,end:5,weight:0,target:10}
  ]};
check('workspace',w=>{
  const D=w.gestureScoreData,a=D.workspace(),b=D.workspace();
  assert.notEqual(a.value,b.value);assert.notEqual(a.mean,a.value);a.value[0]=7;
  return [a,b];
});
for(const at of [0,2,4,-2,-4,1e12,1.75,NaN])for(const size of [1,3])
  check('pack',w=>w.gestureScoreData.pack({size},Float64Array.of(1,2,3,4,5),at));
check('compiled data, workspace and contributors',w=>{
  const D=w.gestureScoreData,s=D.compile(asset),work=D.workspace(),out=[];
  assert(Object.isFrozen(s.info));
  assert.equal(s.limited[0],s.tracks[0]);
  for(const time of [0,.1,.25,.5,.6,.8,.95,1,1.125,1.2,1.5,2,2.05,2.25,2.5,3,9]){
    for(const track of s.tracks){
      const contributors=[],result=D.evaluate(track,time,work,contributors);
      assert.equal(result,work.value);
      out.push([structuredClone(work),contributors,D.pack(track,result)]);
    }
  }
  return {spec:JSON.parse(JSON.stringify(s)),out};
});
check('callback-visible priority change',w=>{
  const data=w.gestureScoreData,track=data.compile(asset).tracks[0],work=data.workspace(),calls=[];
  const window=track.rows.find(row=>row.time===.5);
  for(const item of window.active){
    const read=item.read;
    item.read=(u,buffer)=>{
      assert.equal(buffer,work.key);
      calls.push([item.id,u,structuredClone(work)]);
      return read(u,buffer);
    };
  }
  data.evaluate(track,.6,work);
  return {calls,work};
});
check('player checkpoint and trace',w=>{
  const plan=w.gestureScores.prepare(asset),p=plan.open(),out=[plan.info,p.snapshot()];
  assert(Object.isFrozen(plan)&&Object.isFrozen(p));
  for(const seconds of [0,.1,.3-.1,.6,.8,1.23,2.75,3.01]){
    const tick=plan.tickAt(seconds);
    out.push(plan.requested(seconds),tick,p.advance(tick),p.position(),p.view(),p.values());
    const saved=p.snapshot(),resumed=plan.open(saved);
    assert.deepEqual(resumed.snapshot(),saved);
    saved.position[0]=100;
    assert.deepEqual(p.snapshot(),resumed.snapshot());
    out.push(fail(()=>p.restore(saved)));
    assert.deepEqual(p.snapshot(),resumed.snapshot());
    resumed.advance(tick+4);
    const direct=plan.open();direct.advance(tick+4);
    assert.deepEqual(direct.snapshot(),resumed.snapshot());
  }
  const start=plan.trace({fromTick:0,toTick:17,every:5});
  out.push(start,plan.trace({checkpoint:start.checkpoint,toTick:60,every:7}),plan.trace(),
    fail(()=>p.advance(1)),fail(()=>p.advance(1e12)),fail(()=>plan.trace({fromTick:0,toTick:5000})),
    fail(()=>plan.tickAt(-1)),fail(()=>plan.requested(Infinity)),fail(()=>plan.open({})));
  return out;
});
check('unlimited',w=>{
  const plan=w.gestureScores.prepare({...asset,channels:{open:asset.channels.open},gestures:[]});
  const p=plan.open();p.advance(1e12);return [p.snapshot(),p.view(),p.values()];
});
for(const mutate of [a=>a.version=0,a=>a.rate=0,a=>a.id='constructor',a=>a.channels.hand.base=[1],
  a=>a.channels.weight.limits.maxSpeed=0,a=>a.channels.open.limits.maxAcceleration=3,a=>a.gestures[0].release=-.1,
  a=>a.gestures[1].id='wide',a=>a.gestures[1].channel='bad',a=>a.gestures[1].priority=1025,
  a=>a.gestures[0].targets.hand.keys[1].at=0,a=>a.gestures[4].target.interpolation='spline',
  a=>a.gestures=Array.from({length:65},(_,i)=>({...a.gestures[1],id:'g'+i}))]){
  const bad=structuredClone(asset);mutate(bad);
  check('invalid score',w=>fail(()=>w.gestureScoreData.compile(bad)));
}
check('overflow rollback',w=>{
  const plan=w.gestureScores.prepare({...asset,channels:{weight:asset.channels.weight},
    gestures:['a','b'].map(id=>({id,channel:'weight',start:.25,end:1,blend:'add',target:1e308}))});
  const p=plan.open();p.advance(2);
  const checkpoint=p.snapshot(),error=fail(()=>p.advance(10));
  assert.deepEqual(p.snapshot(),checkpoint);return [error,checkpoint];
});
report();
