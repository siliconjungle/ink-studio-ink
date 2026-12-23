import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/flow.mjs';
import {installFlow} from '../web/portagents.mjs';

const W=original.KIT.world,{near,report}=suite('logistics flow'),api={},pending=new Set();
installFlow({ink(key){assert.equal(key,'portagents_flow');return I;},original(key){assert.equal(key,'KIT.world');return W;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,['work','advance','compile'].includes(key));
    assert(!pending.has(key));pending.add(key);api[key]=fn;
  }});
function check(key,run){
  const expected=run(['point','compile'].includes(key)?W.logisticsLayout[key]:W.logisticsFlow[key]),actual=run(api[key]);
  assert.deepEqual(actual,expected,key);near(expected,actual,key,0);pending.delete(key);
  return actual;
}
for(const p of [null,[],[0,1,2],[0,1,'2'],[NaN,0,0],[1e6,0,-1e6],[0,0,1000001],new Float64Array(3)])
  check('point',fn=>fn(p));
for(const rows of [[],[1,2],['a',null,{}]])check('zeros',fn=>fn(rows));
const resources=[{key:'wood',units:'kg'},{key:'board',units:'ea'}];
const accounts=[
  {resource:0,initial:10,type:'number',max:12},{resource:0,initial:1,type:'number',max:null},
  {resource:1,initial:1,type:'integer',max:7},{resource:1,initial:0,type:'integer',max:4}
];
const mill={key:'mill',duration:.1,inputs:[{account:0,amount:1.5}],outputs:[{account:2,amount:1}]};
const site={...mill,key:'site',work:{minWorkers:2,batches:3}};
const routes=[
  {key:'cart',from:2,to:3,amount:null,rate:1.5,travel:.2,slots:2,exact:false},
  {key:'pump',from:1,to:0,amount:3,rate:null,travel:0,slots:1,exact:false}
];
const layout={resources,accounts,processes:[mill,site],routes,processOrder:[1,0],routeOrder:[1,0],maxBatches:4};
const initial={stocks:[10,1,1,0],time:0,jobs:[null,null],complete:[0,0],credit:[0,0],shipments:[[],[]],
  consumed:[0,0],produced:[0,0],received:[0,0],sent:[0,0],process:[{},{}],workSites:{site:{workers:[],labor:0,reason:null}}};
const input={'enable-process.mill':true,'speed.mill':1,'enable-link.pump':true,'enable-link.cart':true};
const ship=(amount,at)=>({amount,departed:0,at});
function advance(state,dt,overrides={},closed=false,config=layout){
  const before=structuredClone(state);
  const result=check('advance',fn=>{
    const calls=[],ctx={time:state.time+dt,dt,input:{...input,...overrides}};
    const next=fn(config,state,ctx,row=>{calls.push(config.routes.indexOf(row));return closed?{reason:'bridge'}:null;});
    assert.deepEqual(state,before);
    return {next,calls,site:next.process[1]===state.process[1]};
  }).next;
  check('ledger',fn=>fn(config,result));
  return result;
}
let state=initial;
for(const dt of [.03,.07,.3,1,.5,.2,1])state=advance(state,dt);
const queued={...initial,stocks:[12,2,6,3],shipments:[[ship(3,.1),ship(1,.2)],[]]};
for(const speed of [0,1,100,-2]){
  advance(queued,1,{'speed.mill':speed});
  advance(initial,.9,{'speed.mill':speed},true);
}
advance(initial,1,{'enable-process.mill':false,'enable-link.cart':false,'enable-link.pump':false});
advance(queued,.1,{},false,{...layout,routes:routes.map(r=>({...r,exact:true}))});
advance({...initial,jobs:[0,.3],retiredWorksites:{site:5}},.1);
advance({...initial,stocks:[10,1,7,0],jobs:[0,null]},.01);
advance({...initial,stocks:[.3,1,1,0]},.3,{},false,{...layout,
  processes:[{...mill,inputs:[{account:0,amount:.1}]},site]});
advance({...initial,stocks:[1,2,3,0],shipments:[[ship(1,.1+.2)],[]]},.3);
for(const stocks of [[0,0,5,4],[10,0,7,0],[10,1,1,0],[1e20,1,1,0],[11,0,0,0]]){
  for(const job of [null,.01,0]){
    const current={...initial,stocks,jobs:[null,job]};
    check('quoteWork',fn=>fn(layout,current,1));
    check('retireWork',fn=>fn(layout,current,1,7));
  }
}
check('quoteWork',fn=>fn({...layout,processes:[{inputs:[],outputs:[{account:1,amount:1},{account:2,amount:.5}]}]},
  {...initial,stocks:[1,1e20,2,0]},0));
const crew={workers:[{rate:1},{rate:2}],arrived:true,enabled:true,dt:.01,speed:1};
function work(state,options={},reason=null){
  const before=structuredClone(state);
  return check('work',fn=>{
    let effects=0;
    const result=fn(layout,state,1,{...crew,...options},()=>{effects++;return reason;});
    assert.deepEqual(state,before);
    return {result,effects,same:result.state===state,sameStock:result.state.stocks===state.stocks};
  }).result.state;
}
for(const options of [{workers:[]},{arrived:false},{enabled:false},{speed:0},{speed:100}]){
  const paused=work(initial,options);work(paused,options);
}
work({...initial,complete:[0,3]});
work({...initial,retiredWorksites:{site:3}});
work({...initial,stocks:[0,0,0,0]});
work({...initial,stocks:[10,0,7,0]},{dt:1});
const waiting=work(work(initial),{dt:.1},'permit');
const done=work(waiting);
check('ledger',fn=>fn(layout,done));
assert.equal(done.complete[1],1);
const stock={initial:2,max:20,display:{offset:[0,0,0],half:[.1,1,1]}};
const processRow={recipe:'cut',inputs:{wood:'a'},outputs:{board:'a'},priority:3};
const cart={resource:'board',from:'a',to:'b',amount:1};
const config={
  resources:{wood:{units:'kg'},board:{type:'integer',units:'ea',look:[0,255]}},
  containers:{a:{position:[0,0,0],stocks:{board:{},wood:stock}},b:{position:[1,2,3],stocks:{board:{max:2}}}},
  recipes:{cut:{duration:.1,inputs:{wood:.2},outputs:{board:1}}},
  processes:{z:processRow,a:{...processRow,priority:-1},b:{...processRow,work:{at:[0,0,0]}}},
  links:{cart,fast:{...cart,amount:null,rate:.1,priority:2,mode:'exact',guides:[[1,0,0]],route:{trace:'bridge/open'}}}
};
const compiled=check('compile',fn=>fn(config));
assert.deepEqual(compiled.processOrder,[1,2,0]);
assert.deepEqual(compiled.routeOrder,[1,0]);
for(const mutate of [c=>c.resources.board.type='thing',c=>c.resources.board.look=[256],c=>c.resources.wood.units=' ',
  c=>c.containers.a.stocks.board.initial=.1,c=>c.containers.a.stocks.wood.max=1,c=>c.containers.b.position=[Infinity,1,1],
  c=>c.containers.a.stocks.wood.display.half[0]=0,c=>c.containers.a.stocks.board.max=Infinity,
  c=>c.recipes.cut.duration=0,c=>c.recipes.cut.outputs.board=.5,c=>c.processes.a.speed=65,c=>c.processes.a.inputs={},
  c=>c.processes.a.priority=1.2,c=>c.processes.a.work={},c=>c.links.cart.to='a',c=>c.links.cart.rate=1,
  c=>c.links.cart.slots=0,c=>c.links.cart.amount=.2,c=>c.links.cart.mode='other',c=>c.links.fast.route.trace='',
  c=>c.links.cart.guides=[null],c=>c.maxBatches=129,c=>c.resources['bad/key']={} ]){
  const bad=structuredClone(config);mutate(bad);
  check('compile',fn=>{try{fn(bad);}catch(e){return [e.name,e.message];}assert.fail('expected rejection '+mutate);});
}
assert.equal(pending.size,0);
report();
