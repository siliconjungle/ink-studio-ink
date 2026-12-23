import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/story.mjs';
import {stories} from '../web/portsocial-story.mjs';
const W=original.KIT.world, port=stories(I,original.KIT), s=suite('story evidence and deadlines'),seen=new Set();
function run(fn,args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message]};}
}
function test(group){
  return (name,...args)=>{
    const a=run(W[group][name],args),b=run(port[group][name],args);
    assert.deepStrictEqual(b,a,group+'.'+name+' '+JSON.stringify(args).slice(0,160));
    s.near(a,b,name,0);
    seen.add(group+'.'+name);
    return b.value;
  };
}
const q=test('query'),t=test('storyTriggers'),e=test('storyEvidence'),d=test('storyDeadlines');
for(const op of ['eq','ne','exists','lt','lte','gt','gte','in','bad',null,undefined]){
  for(const value of [undefined,2,3,4,NaN,null,'3',{x:1}]){
    const rule={op,value:op==='in'?[null,2,{x:1}]:3};
    q('condition',rule,value);
    q('condition',{path:['k'],...rule},{k:value});
    q('condition',{all:[{not:rule},{op:'exists'}]},value);
    q('condition',{any:[rule,{op:'eq',value}]},value);
  }
}
for(const rule of [undefined,{},null,{all:null},{any:[]},{all:[]},{all:Array(129)},{op:'ne',extra:1}])q('condition',rule,1);
const nested={'a/b':{'~':[1,{enabled:true}]}};
for(const path of ['/a~1b/~0/1/enabled',['a/b','~',1,'enabled'],'/constructor','/bad~7','no',[],[''],['a/b','~',1]]){
  for(const op of ['eq','ne','in','exists']){
    const leaf={path,op,value:op==='in'?[true,{enabled:true},2]:true};
    q('condition',{all:[{not:{any:[]}},{any:[leaf,{not:leaf}]}]},nested);
    q('condition',{not:{any:[{all:[leaf,undefined]},leaf]}},nested);
  }
}
for(const expected of [nested,structuredClone(nested),{'a/b':{'~':[1,{enabled:false}]}},{x:undefined},[]]){
  q('condition',{value:expected},nested);
  q('condition',{op:'in',value:[{},expected]},nested);
}
function project(api,posed){
  const calls=[],systems=posed?{rig:{pose:true,poseEntities:state=>state.changed}}:{};
  const projection=api.query.projection(systems);
  const states={rig:{changed:['parent']}},next={rig:{changed:['attached',3]}};
  const points={parent:[0,1,0],attached:[1,1,0],tip:[2,1,0],3:[2,2,2]};
  const rows={parent:{position:points.parent},attached:{parent:'parent',enabled:true},tip:{anchor:{entity:'attached'}},
    3:{position:points[3]},absent:{position:[NaN,0,0]}};
  const read=id=>{calls.push(id);return {point:points[id]};};
  const sample=(data=rows,poses=states)=>[0,1,Math.SQRT2,2,100].flatMap(radius=>
    [undefined,{path:'/enabled',op:'exists'}].map(where=>projection.spatial(data,poses,read,[0,1,0],radius,where)));
  const before=sample();
  const moved={...rows,parent:{position:[20,0,0]}};
  projection.change(rows,moved,['parent']);
  points.parent=[20,0,0];
  const edited=sample(moved),changed=sample(moved,next),historical=sample();
  const empty=projection.spatial({},states,read,[0,0,0],1);
  return {before,edited,changed,historical,empty,calls};
}
for(const posed of [true,false]){
  const a=project(W,posed),b=project(port,posed);
  assert.deepStrictEqual(b,a);s.near(a,b,'projection',0);
}
assert.equal(port.query.projection({rig:{pose:true}}),W.query.projection({rig:{pose:true}}));
const triggers={a:{event:{}},b:{state:{field:'temp'}}};
for(const events of [['1.0'],['00.0'],['00003.0001'],['1.2','3.4'],['7.0'],[null],['1.10000']]){
  t('validEvidence',triggers,{trigger:'a',evidence:{events,kind:'event'}},5);
}
for(const since of [-1,0,3,4,'2',NaN,1.5]){
  t('validEvidence',triggers,{trigger:'b',evidence:{since,ticks:2,field:'temp',kind:'state'}},5);
}
t('validEvidence',undefined,undefined,0);
const event={kind:'on',system:'grid',tick:5,id:'5.1',power:2};
const eventRule={event:{kind:'on',system:'grid',where:{path:['power'],op:'gt',value:1}}};
const batch=[{...event,power:1},{...event,system:'other'},event];
const found=e('observe',eventRule,5,()=>batch);
assert.equal(found.change.receipt.event,event);
assert.ok(e('valid',eventRule,found.change.receipt,5,1,false));
e('observe',eventRule,5,()=>[]);
e('observe',eventRule,5,()=>[{...event,extra:'x'.repeat(17000)}]);
for(const patch of [{id:'4.2'},{tick:4},{system:'?'},{kind:'off'}]){
  e('valid',eventRule,{kind:'event',event:{...event,...patch}},5,1,false);
}
const state={field:'temp',args:{sensor:'k'},select:['value'],when:{op:'gt',value:10}};
for(const duration of [undefined,0,1,3]){
  for(const sample of [{status:'ok',value:{value:12}},{status:'ok',value:{value:1}},{status:'ok',value:{}},{status:'missing'}]){
    for(const previous of [undefined,{since:2,tick:4},{since:2,tick:3}]){
      const rule={state,duration,type:'hold',failOnViolation:true};
      const result=e('observe',rule,5,null,()=>({probe:()=>sample}),previous);
      if(result.change){
        const {receipt}=result.change;
        e('valid',rule,receipt,5,1,result.change.result==='failed');
        e('valid',rule,{...receipt,extra:2},5,1,false);
      }
    }
  }
}
const deadlines={offer:{for:3},world:{at:9},work:{for:2}};
for(const config of [{},{deadlines:{}},{deadlines},{offerFor:1},{deadlines:{offer:{for:0}}},{deadlines:{work:{for:-1}}}]){
  const plan=d('compile',config,1);
  if(plan===undefined)continue;
  const initial=d('transition',plan,undefined,null,'available',1);
  const entered=d('transition',plan,initial,'available','active',2);
  const transitions=[{from:null,to:'available',tick:1}];
  const row={deadlines:initial,transitions};
  d('valid',plan,row,1);d('valid',plan,null,3);
  for(const status of ['available','active','suspended','failed',null]){
    for(const tick of [1,2,4,9,10]){
      const saved=status==='available'?row:{deadlines:entered,transitions:[...transitions,{from:'available',to:status,tick:2}]};
      const next=d('advance',plan,saved,status,tick);
      if(next&&status!=='active')assert.equal(next.row,saved);
      if(saved.deadlines){
        d('inspect',saved.deadlines,{to:status,tick:3},tick);
        d('valid',plan,saved,tick);
      }
    }
  }
}
const plan=d('compile',{deadlines},1);
const offer=d('transition',plan,null,null,'available',1);
assert.equal(d('advance',plan,{deadlines:offer},'available',4).expired.reason,'offer-timeout');
const active=d('transition',plan,offer,'available','active',2);
const transitions=[{from:null,to:'available',tick:1},{from:'available',to:'active',tick:2}];
const charged=d('advance',plan,{deadlines:active,transitions},'active',3);
assert.equal(charged.row.deadlines.work.spentTicks,1);
assert.ok(d('valid',plan,charged.row,3));
const expired=d('advance',plan,charged.row,'active',4);
assert.equal(expired.expired.reason,'work-timeout');
const end={from:'active',to:'expired',tick:4,deadline:expired.expired.receipt,reason:expired.expired.reason};
assert.ok(d('valid',plan,{...expired.row,transitions:[...transitions,end]},4));
d('inspect',expired.row.deadlines,end,7);
d('inspect',d('transition',plan,null,null,'expired',9),{to:'expired',tick:9,deadline:{clock:'world'}},11);
const cb=test('storyCallbacks'),actor={system:'crew',agent:'jan',generation:2},withHolder={kind:'faction',id:'north'};
const definition={field:'world/position',args:{self:{$actor:true},other:[{$with:true}]},
  when:{op:'gt',value:5},select:['distance'],evidence:['trace']};
const world={dt:1,entities:{},systems:{},storyCallbacks:{friend:definition}};
const cbPlan=cb('compile',world,{});
assert.deepEqual(cbPlan.rules.friend.required,['$actor','$with']);
for(const raw of [undefined,null,{}, {a:{...definition,field:'world/story-callbacks'}},
  {a:{...definition,args:{self:{$actor:false}}}},{a:{...definition,field:'unknown/x'}}]){
  cb('compile',{...world,storyCallbacks:raw},{});
}
for(const use of [{id:'missing'},{id:'friend'},{id:'friend',on:'bad'},{id:'friend',on:'matched',with:withHolder},
  {id:'friend',with:{kind:'other'}},null]){
  cb('checkUse',use,cbPlan,'book/chapter');cb('checkUse',use,undefined,'book/chapter');
}
for(const sample of [{status:'unavailable',reason:'absent'},{status:'missing'},{status:'ok',value:{distance:3}},
  {status:'ok',value:{distance:8,trace:'x'.repeat(4200)}},{status:'ok',value:{}}]){
  const calls=[],query={probe(...args){calls.push(args);return sample;}};
  const args={callback:'friend',actor,with:withHolder};
  cb('inspect',cbPlan,args,query);
  assert.deepEqual(calls[0],calls[1]);
  assert.equal(calls[0][2].self.id,'crew/jan/2');
  for(const filter of [{},{callback:'unknown'},{callback:'friend'},{callback:'friend',actor}])cb('inspect',cbPlan,filter,query);
  cb('run',query,{id:'friend',with:withHolder},actor);
  cb('run',query,{id:'friend'},actor);
}
assert.equal(seen.size,13);
s.report();
