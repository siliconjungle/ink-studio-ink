import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/supply.mjs';
import {installSupply} from '../web/portagents.mjs';

const W=original.KIT.world,{near,report}=suite('logistics supply');
const layout=W.logisticsLayout.compile({
  resources:{ore:{units:'kg'},metal:{units:'t'}},
  containers:{a:{stocks:{ore:{},metal:{max:5}}},b:{stocks:{ore:{},metal:{}}}},
  recipes:{smelt:{duration:2,inputs:{ore:2},outputs:{metal:1}}},
  processes:{mill:{recipe:'smelt',inputs:{ore:'a'},outputs:{metal:'a'}}},
  links:{haul:{resource:'ore',from:'b',to:'a',amount:1},sell:{resource:'metal',from:'a',to:'b',amount:1},
    cycle:{resource:'metal',from:'b',to:'a',amount:1}}
});
let api;
installSupply({ink(key){assert.equal(key,'portagents_supply');return I;},provide(path,fn,{partial}){
  assert.equal(path,'KIT.world.logisticsQuery.create');assert(!partial);api=fn(layout,'plant');
}});
const ref=W.logisticsQuery.create(layout,'plant');
for(const i of layout.accounts.keys())assert.equal(api.pin(i),ref.pin(i));
const state={stocks:[0,0,0,0],time:4,links:layout.routes.map(()=>({status:'idle',reason:null})),
  shipments:layout.routes.map(()=>[{amount:.1},{amount:.2}]),jobs:[null],complete:[0],process:[{status:'idle',blocked:[]}]};
function compare(args,source=state,target){
  const ctx={args,state:source,target};
  const expected=ref.supply(ctx),actual=api.supply(ctx);
  assert.deepEqual(actual,expected);near(expected,actual,'supply',0);
}
for(const args of [{},{account:'a.metal'},{account:'plant/a.metal'},{container:'a',resource:'metal'},
  {link:'haul'},{link:'sell'},{process:'mill'},{account:'unknown'},{link:'unknown'},{container:'b',resource:'missing'}])
  for(const limit of [1,2,4,512])compare({...args,limit});
compare({},state,{entity:'mill'});
for(const args of [{process:'sell',link:'haul'},{process:'plant/a.metal',account:'other'},
  {account:null},{link:null},{account:4},{process:3},{account:'a.metal',link:'unknown'},
  {container:'a',resource:'metal',process:'mill'},{account:'other/a.metal'}])compare(args,state,{entity:'mill'});
compare({process:'mill'},{...state,jobs:[.3]});
for(const status of ['paused','disabled','batch-limit','blocked']){
  const blocked=[{reason:'missing-stock',account:1,amount:2,available:0},
    {reason:'output-full',account:0,amount:1,available:0},{reason:'missing-stock',account:1,amount:3,available:0}];
  compare({account:'a.metal'},{...state,process:[{status,blocked}]});
}
for(const reason of ['destination-full','route-closed','source-empty',null]){
  const links=state.links.map(()=>({status:'disabled',reason,obstruction:{at:5,kind:'wall'}}));
  compare({link:'haul'},{...state,links});
}
for(const limit of [0,513,'1',.1,Infinity]){
  const capture=q=>{try{q.supply({state,args:{process:'mill',limit}});}catch(e){return [e.name,e.message];}assert.fail();};
  assert.deepEqual(capture(api),capture(ref));
}
report();
