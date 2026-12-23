import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/occupancy.mjs';
import {installOccupancy} from '../web/portagents.mjs';
const {near,report}=suite('spatial occupancy and interaction clearance'),A=original.KIT.world.occupancy.create;
let B,installed=false;
installOccupancy({ink(name){assert.equal(name,'portagents_occupancy');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){assert.equal(path,'KIT.world.occupancy.create');assert(partial);B=fn;}});
installed=true;
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
function sample(make){
  const origin=[0,0,0],entities={b:{sockets:{handle:{}}},a:{sockets:{latch:{}}},c:{sockets:{lock:{}}}};
  const people=[{id:'b',generation:2,position:[1,0,0],entity:'b',shape:-.125},
    {id:'a',generation:1,position:[-1,0,0],entity:'a',shape:-.25,min:[-1.5,0,0],max:[-.5,0,0]},
    {id:'q',generation:1,position:[0,0,.4],min:null,max:null,shape:Infinity}];
  let calls=0;
  const provider={kind:'agent',rows:s=>{calls++;return s;},distance:x=>x};
  const systems={crowd:{occupancy:provider},walls:{occupancy:{kind:'body',rows:s=>s,distance:x=>x}},
    terrain:{occupancyField:'wall'}};
  const states={crowd:original.KIT.procedural.data.freeze(people),walls:[
    {id:'right',position:[1.1,0,0],shape:.01,entity:'b',min:[.98,0,0],max:[1.2,0,0]}]};
  const api=()=>make({entities,systems,states,frame:({entity})=>({point:entity==='c'?[0,0,2]:entity==='b'?[1,0,0]:[-1,0,0]}),
    target:site=>site?{point:site}:null,condition:(rule,x)=>!rule||x!==false,
    probe:(field,p)=>field==='test'?{status:'ok',value:p.entity!=='a'}:field==='missing'?{status:'missing'}:
      {status:'ok',value:field==='invalid'?NaN:field==='terrain/wall'?-.15:Infinity}});
  const read=api(),base={at:origin,radius:3},query={op:'nearby',...base};
  const results=read({queries:[query,{...query,limit:0},{...query,kinds:['entity','agent','body','socket']},
    {...query,exclude:['a',{kind:'agent',id:'b',generation:2,system:'crowd'}]},
    {...query,at:{agent:{system:'crowd',id:'b',generation:2}}},{...query,at:{agent:{system:'crowd',id:'b',generation:3}}},
    {...base,op:'occupancy'},{...base,op:'occupancy',systems:['walls'],clearance:[{field:'invalid'},{field:'missing'}]},
    {...base,op:'occupancy',kinds:[],clearance:[{field:'open'}]},
    {...base,op:'interactions',require:[{field:'test',when:true}]},
    {...base,op:'interactions',fitRadius:.3,ignoreOwner:false,clearance:[]},
    {...base,op:'interactions',fitRadius:.3,ignoreOwner:true,clearance:[{field:'missing'}]}]});
  results.push(read.anyAgent(origin,2,x=>x.id==='a'),read.anyAgent(origin,.1,()=>true),api()({queries:[query]}),calls);
  for(const patch of [{radius:-1},{id:'?'},{kinds:['body','body']},{op:'other'},{at:{agent:{}}},{systems:['missing']}])
    results.push(fail(()=>read({queries:[{...query,...patch}]})));
  return results;
}
const expected=sample(A),actual=sample(B);
assert.deepEqual(actual,expected);near(expected,actual,'occupancy',0);
report();
