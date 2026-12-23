import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/story.mjs';
import {stories} from '../web/portsocial-story.mjs';

const W=original.KIT.world, port=stories(I,original.KIT), s=suite('story assignments'),seen=new Set();
function run(fn,args){
  try{return {value:fn(...args)};}catch(error){return {error:[error.name,error.message]};}
}
function test(group){
  return (name,...args)=>{
    const a=run(W[group][name],args),b=run(port[group][name],args);
    assert.deepStrictEqual(b,a,group+'.'+name);
    s.near(a,b,name,0);
    seen.add(group+'.'+name);
    return b.value;
  };
}
const c=test('storyCommitments'),h=test('storyHandoffs');
const actor={system:'fleet',agent:'B',generation:2},prior={system:'fleet',agent:'A',generation:1};
const spec={actor,order:{task:'repair',id:'bay'}},from={...prior,sequence:4},order={...actor,sequence:5};
const row={commitment:{order:from,tick:2},transitions:[{to:'active',tick:2}],flow:{current:{stage:'work',visit:1,objectives:{}}}};
const args={proposal:'help',revision:0,reason:'rotate'},proposal={commitment:spec};
const requested=h('request',row,args,proposal,3);
assert.equal(requested.from,from);
const release={status:'cancelled',work:null};
const actual={actor,orderAvailable:true,activity:'patrol',needs:{fuel:1},phase:'waiting'};
const query={probe:()=>({status:'ok',value:actual})};
const dispatch=()=>({order,release});
const report=h('attempt',row,requested,proposal,4,query,dispatch);
assert.equal(report.decision,'accepted');
assert.equal(report.release,release);
const updated=h('update',row,report);
assert.equal(updated.handoffs.last,report);
assert.equal(h('assignment',updated),order);
assert.equal(h('creditAt',updated,4),from);
assert.equal(h('creditAt',updated,5),order);
assert.equal(h('valid',{help:proposal},updated,5,Boolean),true);
for(const bad of [{revision:2},{tick:1},{order:from},{checks:[]},{release:{}},{stage:{stage:'x',visit:-1}},{requestedAt:6}]){
  const entry={...report,...bad};
  h('valid',{help:proposal},{...updated,handoffs:{last:entry,transfers:[entry]}},5,Boolean);
}
const back={...report,proposal:'back',revision:1,from:order,actor:prior,order:from,requestedAt:4,tick:6};
const swaps={help:proposal,back:{commitment:{...spec,actor:prior}}};
for(const patch of [{},{revision:0},{from},{decision:'deferred'},{tick:4},{requestedAt:3},{tick:9}]){
  const last={...back,...patch};
  assert.equal(h('valid',swaps,{...updated,handoffs:{transfers:[report,last],last}},8,Boolean),!Object.keys(patch).length);
}
const deferred=h('attempt',row,requested,{...proposal,requires:['part','test']},4,query,dispatch);
const pending=h('update',row,deferred);
assert.ok(h('pending',pending));
assert.equal(h('valid',{help:proposal},pending,5,Boolean),true);
for(const state of [null,{},row,updated,pending,{...row,handoffs:{transfers:Array(32).fill(report)}}]){
  h('revision',state);h('assignment',state);h('pending',state);
  if(state){
    h('creditAt',state,7);
    h('request',state,args,proposal,4);
    h('request',state,{...args,revision:W.storyHandoffs.revision(state)},{...proposal,stage:'elsewhere'},4);
  }
}
h('cancel',requested,4,'no-room');
h('attempt',{...row,flow:null},requested,proposal,4,query,dispatch);
h('attempt',{...row,transitions:[{to:'suspended'}]},requested,proposal,4,query,dispatch);
h('attempt',row,requested,{commitment:{...spec,actor:prior}},4,query,dispatch);
h('attempt',row,requested,proposal,4,{probe:()=>({status:'ok',value:{...actual,actor:{...prior,generation:2}}})},dispatch);
for(const state of [deferred,report,{checks:[]},{checks:[{status:'refuse',reason:'no'},{name:'go',status:'pass'}]}]){
  c('reasons',state);h('blockers',state);
}
for(const value of [null,undefined,0,{},'x',false]){
  c('pass','slot',value);c('blocked','seat','defer','full',value);
}
for(const patch of [{},{actor:prior},{available:'resting'},{orderAvailable:false},{available:'busy',orderAvailable:false},
  {activityTerms:{schedule:{open:false},need:{pass:false,when:{}}}},{activityTerms:{schedule:{open:true},need:{pass:true,when:{}}}}]){
  const q={probe:()=>({status:'ok',value:{...actual,...patch}})};
  c('attempt',spec,3,q,dispatch);
  c('attempt',{...spec,activity:'patrol'},3,q,dispatch);
  c('attempt',{...spec,consider:{b:{when:{path:['phase'],value:'idle'},otherwise:'refuse'},
    a:{when:{path:['needs','fuel'],value:1},otherwise:'defer'}}},3,q,dispatch);
}
c('attempt',spec,3,{probe:()=>({status:'missing',reason:'gone'})},dispatch);
const calls=[];
const accepted=c('attempt',spec,3,{probe(...args){calls.push(args);return {status:'ok',value:actual};}},(...args)=>{
  calls.push(args);return {order};
});
assert.equal(calls.length,4);
assert.deepStrictEqual(calls.slice(0,2),calls.slice(2));
const commitment={...accepted,requestedAt:2,requestReason:'help'};
const committed={commitment,transitions:[{from:null,to:'available',tick:1},{from:'available',to:'active',tick:3}]};
assert.equal(c('valid',spec,committed,4),true);
for(const patch of [{tick:0},{actor:prior},{order:from},{checks:[]},{decision:'deferred'},{requestReason:''}]){
  c('valid',spec,{...committed,commitment:{...commitment,...patch}},4);
}
c('valid',undefined,{},0);
const when={path:['phase'],value:'idle'},consider={a:{callback:{id:'x'},when,otherwise:'refuse'}};
for(const status of ['matched','missed','unavailable','?']){
  const callback={status,callback:'x',field:'source'};
  for(const applied of [undefined,true,false])for(const name of ['term/a','availability','actor']){
    const check={name,status:'pass',actual:{callback,when,applied}};
    c('validCallbacks',consider,[check]);
    c('validCallbacks',consider,[check,check]);
    c('validCallbacks',consider,[{...check,status:'defer',reason:'callback-unavailable'}]);
  }
}
const rules={...consider,b:{callback:{id:'other',on:'missed'},when,otherwise:'defer'},c:{}};
const a={name:'term/a',status:'pass',actual:{callback:{status:'matched',callback:'x',field:'from'},applied:true,when}};
const b={name:'term/b',status:'pass',actual:{callback:{status:'matched',callback:'other',field:'to'},applied:false}};
for(const evidence of [[],[a],[b,a],[a,b,b],[b],[{...a,actual:{...a.actual,when:null}},b],
  [a,{...b,actual:{...b.actual,applied:0}}],[a,{...b,actual:{callback:{status:'unavailable',callback:'other'}}}]]){
  c('validCallbacks',rules,evidence);
  c('validCallbacks',rules,[{name:'availability'},...evidence]);
}
const systems={fleet:{fields:{'commitment-terms':true},actions:{'issue-order':true,'cancel-order':true},checkAction(){}}};
const docs=[{id:'doc',stories:{repair:{lifecycle:{commitment:spec,handoffs:{help:proposal}}},empty:{}}}];
for(const roster of [systems,{}, {fleet:{...systems.fleet,checkAction(){throw Error('bad order');}}}]){
  c('checkProposal',spec,roster,'doc/repair',{});
  c('compile',docs,roster,{});h('compile',docs,roster,{});
}
c('checkProposal',{...spec,order:{reservation:{board:'bad'}}},systems,'doc/repair');
assert.ok(Object.isFrozen(c('compile',docs,systems)));
assert.ok(Object.isFrozen(h('compile',docs,systems)));
for(const story of [undefined,'a','?']){
  c('inspect',{b:spec,a:spec},{a:updated},{story});
  h('inspect',{b:{help:proposal},a:{help:proposal}},{a:updated},{story});
}
for(const to of ['completed','expired','withdrawn','failed','active']){
  const ended={...updated,transitions:[{tick:8,to}]};
  for(const tick of [8,9,10])c('releases',{z:spec,a:spec,b:spec},{z:ended,a:ended},tick);
}
// Use each implementation throughout one callback-driven assignment change.
// The recipient must not receive credit for work on the transfer tick.
function lifecycle(api,outcome){
  const calls=[],handoffs=api.storyHandoffs;
  const callback={id:'lastShift'};
  const consideration={callback,when:{path:['phase'],value:'waiting'},otherwise:'refuse'};
  const handoff={commitment:{...spec,consider:{prior:consideration}},stage:'work',requires:['prep']};
  const rules={help:handoff};
  const probe=(field,site,params)=>{
    calls.push([field,site,params]);
    if(field==='world/story-callbacks'){
      if(outcome==='unavailable')return {status:'missing',reason:'no history'};
      return {status:'ok',value:{callback:callback.id,status:outcome,field:'crew/last'}};
    }
    return {status:'ok',value:actual};
  };
  const send=(recipient,task,previous)=>{
    calls.push(['issue',recipient,task,previous]);
    return {order,release};
  };
  const ticket=handoffs.request(row,args,handoff,3);
  const first=handoffs.attempt(row,ticket,handoff,3,{probe},send);
  const waiting=handoffs.update(row,first);
  const staged={...waiting,flow:{current:{...row.flow.current,objectives:{prep:{result:'completed'}}}}};
  const result=handoffs.attempt(staged,ticket,handoff,4,{probe},send);
  const saved=handoffs.update(staged,result);
  const credit=handoffs.creditAt(saved,5);
  const confirmed=api.storyStages.confirm(saved.flow,new Map([['arrived',{event:{kind:'arrival'}}]]),5,
    ()=>[{kind:'arrival',id:'5.1',tick:5,system:'fleet'}],undefined,credit);
  return {ticket,first,result,calls,valid:handoffs.valid(rules,saved,5,Boolean),credit,confirmed,
    atTransfer:handoffs.creditAt(saved,4),pending:handoffs.pending(saved),
    revision:handoffs.revision(saved),summary:handoffs.inspect({job:rules},{job:saved},{story:'job'})};
}
for(const status of ['matched','missed','unavailable']){
  const before=lifecycle(W,status),after=lifecycle(port,status);
  assert.deepStrictEqual(after,before);
  s.near(before,after,'assignment lifecycle',0);
  assert.ok(after.valid);
  assert.equal(after.atTransfer,from);
  assert.equal(after.confirmed.changes.arrived.credit,status==='unavailable'?from:order);
  assert.equal(after.calls.length,status==='unavailable'?2:3);
}
assert.equal(seen.size,22);
s.report();
