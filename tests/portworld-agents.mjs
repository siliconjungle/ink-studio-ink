import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/agents.mjs';
import {installAgents} from '../web/portworld-agents.mjs';

const {near,report}=suite('portworld-agents');
const lookup=path=>path.split('.').reduce((obj,key)=>obj[key],original);
const methods=new Map(),tested=new Set(),partial=new Set();
let installing=true;
installAgents({ink:key=>{
  assert.equal(key,'portworld_agents');
  return new Proxy({...I},{get(obj,key){assert(!installing);return obj[key]}});
},provide(path,method,opts){
  assert.equal(typeof lookup(path),'function');
  assert(!methods.has(path));
  methods.set(path,method);
  if(opts?.partial)partial.add(path);
},load:path=>{assert(!installing);return lookup(path)}});
installing=false;
function compare(key,run,invalid=false){
  const path='KIT.world.'+key;
  tested.add(path);
  assert(methods.has(path));
  let expected;
  try{expected=run(lookup(path));}catch(error){
    if(!invalid)throw error;
    assert.throws(()=>run(methods.get(path)),{name:error.name,message:error.message});
    return;
  }
  const actual=run(methods.get(path));
  near(expected,actual,key,0);
  return actual;
}
const zero=[0,0,0],agent={id:'a',entity:'me',generation:1,species:'human',position:zero,radius:.25,height:1.7,active:true,task:'walk'};
const rows=[agent,{...agent,id:'b',position:[1,0,0]}];
const symbol=Symbol('key'),hidden=Object.defineProperty({[symbol]:9},'priorTask',{value:undefined});
for(const value of [null,undefined,NaN,-0,Infinity,false,true,0n,9n,symbol,()=>{},'', '🦋',[],hidden,
  Object.create({priorTask:1}),{valueOf(){throw Error('do not coerce')}}]){
  compare('data.check',f=>f(value,'condition'),true);
  compare('agentOrders.holding',f=>f(value));
  for(const key of [symbol,'priorTask','length',-0,0n,'0','-0','01',1,2,'1.1',{},'__proto__'])
    compare('data.own',f=>f(value,key));
}
for(const path of [[],['a',0,'x'],['a',0,'x',1],['a','length'],['a','map'],['a',0,'missing'],['b',symbol],'a',null])
  compare('data.read',f=>f({a:[{x:'abc'}],b:hidden},path),path===null);
compare('data.read',f=>f({get a(){throw RangeError('getter')}},['a']),true);
compare('data.own',f=>f('str',{toString(){throw Error('key')}}),true);
const context=events=>({tick:5,emit:(...args)=>events.push(args),query:{target:point=>({point})}});
for(const value of [null,undefined,false,0,'x',[],{},Object.create(null),new Uint16Array(2),new DataView(new ArrayBuffer(3)),()=>0]){
  compare('data.record',f=>f(value));
  compare('directSolvers.array',f=>f(value));
}
for(const [a,b] of [[null,undefined],[[],[]],[[,1],[4,1]],['x','y'],[null,null],[[3],[3,1]],
  ...[0,-0,1,NaN,Infinity].map(n=>[new Float64Array([n,0]),new Float32Array([n,-0])])])
  compare('acousticPropagation.same',f=>f(a,b),true);

compare('agentOrders.create',create=>{
  const orders=create({tasks:{rest:{steps:[{op:'wait',ticks:2}]}},historyLimit:2});
  const events=[],ctx=context(events),books=[];
  let book;
  for(const mode of ['append','append','interrupt','replace']){
    book=orders.issue({...agent,orders:book},{mode,order:{id:'task'+books.length,task:'rest'}},ctx);
    books.push(book);
    orders.validate(book);
  }
  const cancelled=[1,2,'task2',undefined].map(key=>orders.cancel(books[2],key,agent,ctx));
  assert.throws(()=>orders.cancel(book,999,agent,ctx),/Unknown pending order 999/);
  return {books,events,cancelled};
});
compare('agentDecisions.create',create=>{
  const events=[],ctx=context(events);
  const activity=priority=>({priority,destinations:{x:{at:[2,0,0]},y:{at:[1,0,0]}}});
  const api=create({activities:{rest:activity(-1),work:activity(8),walk:activity(8)},members:{a:['rest','walk','work']}},{a:agent});
  const chosen=api.select(api.initial.a,agent,ctx,{fit:p=>p,plan:p=>({status:'ok',points:[p]})});
  assert.equal(chosen.next.choice.activity,'walk');
  return {chosen,events,initial:api.initial};
});
compare('actionWindows.create',create=>{
  const api=create({recipes:{jump:{phases:[{id:'up',duration:.2,flags:['fast']},{id:'down',duration:.3}]}},
    assign:{a:{actions:['jump']}}});
  const first=api.step(api.initial(-1),{to:-.3,commands:[{at:-.6,op:'start',entity:'a',action:'jump'}]});
  const second=api.step(first.state,{to:0});
  assert.equal(first.state.active.a.phase,1);
  assert.deepEqual(second.state.active,{});
  return {first,second};
});
compare('actionWindows.create',create=>{
  const api=create({recipes:{wave:{phases:[{id:'lift',until:'peak'},{id:'fall',duration:.125}]}},
    assign:{a:{actions:['wave']},b:{actions:['wave']}}});
  const commands=['b','a'].flatMap(entity=>[{op:'start',entity,action:'wave',at:0},{op:'marker',entity,name:'peak',at:.25}]);
  const result=api.step(api.initial(),{to:1,commands});
  assert.equal(result.events.filter(row=>row.type==='action-end').length,2);
  return result;
});
compare('formations.create',create=>{
  const api=create({groups:{crew:{members:['a','b']}}},{human:{mode:'walk'}});
  const read=id=>rows.find(row=>row.id===id);
  const state=api.initial(read),events=[];
  api.validate(state,read);
  return {state,observed:api.describe(state.crew,read),edited:api.edit(state,'group-disband',{group:'crew'},read,context(events)),events};
});
compare('bottlenecks.create',create=>{
  const gate=create({bridge:{from:zero,to:[4,0,0],width:1.5}});
  return {inputs:gate.inputs,initial:gate.initial,report:gate.report(gate.initial),
    samples:[-1,0,1.5,4,5].flatMap(x=>[-1,0,2,4].map(y=>gate.blocks([x,y,-2],[x,y,2],.25)))};
});
compare('crowd.create',create=>{
  const api=create({}),run=api.begin(api.initial,rows,context([]));
  assert.equal(run.move(agent,zero,zero).crowd,original.KIT.world.crowd.clear);
  return [-1,0,.5,1,1.5,2].flatMap(x=>[-1,0,1,2].map(z=>run.canTransfer(agent,zero,[x,0,z])));
});
compare('characters.create',create=>{
  const api=create(),state=api.state({position:[0,2,0]});
  const world={supports:()=>[],clearance:()=>100};
  return {state,tuning:api.tuning,step:api.step(state,{move:[1,0]},.02,world)};
});
const plan={format:'ink-studio/discretization-plan',version:1,id:'grid',revision:1};
for(const size of [[1,1],[3,2],[2,3,2],[1,1,1]]){
  const source={kind:'grid',size,spacing:.5,origin:[-.5,0,0]};
  compare('discretization.compile',f=>f({...plan,source}));
}
for(const [name,config] of Object.entries({characters:{tuning:{radius:-1}},formations:{retryTicks:0},
  crowd:{spacing:-1},bottlenecks:{door:{}},actionWindows:{},agentDecisions:{},agentOrders:{}}))
  compare(name+'.create',create=>create(config),true);
compare('discretization.compile',f=>f({...plan,source:{kind:'bad'}}),true);
assert.equal(tested.size,methods.size);
console.log('Compared agent paths',tested.size,'partial',partial.size);
report();
