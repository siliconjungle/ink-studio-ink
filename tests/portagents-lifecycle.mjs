import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/lifecycle.mjs';
import {installLifecycle} from '../web/portagents.mjs';

const W=original.KIT.world,{near,report}=suite('incident lifecycle'),api={},pending=new Set();
installLifecycle({ink(key){assert.equal(key,'portagents_lifecycle');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,!['begin','validate','reservation','deferred'].includes(key));
    assert(!pending.has(path));pending.add(path);(api[group]??={})[key]=fn;
  }});
function attempt(call){try{return {value:call()};}catch(e){return {error:[e.name,e.message]};}}
function compare(group,key,call){
  const before=attempt(()=>call(W[group][key])),after=attempt(()=>call(api[group][key]));
  const path='KIT.world.'+group+'.'+key;
  assert.deepEqual(after,before,path);near(before,after,path,0);
  if(!before.error)pending.delete(path);
  return after.value;
}
const group=name=>(key,...args)=>compare(name,key,fn=>fn(...args));
const pressure=group('incidentPressure'),anchor=group('incidentAnchors');
const policies={a:{pressure:{risk:2,news:1}},b:{pressure:{risk:4,noise:3}},c:{}};
const live={a:{transitions:[{to:'active'}]},b:{transitions:[{to:'withdrawn'}]}};
for(const config of [null,{commitments:257},{limits:{foo:-1}},{commitments:null},{limits:{'bad/id':0}}])
  pressure('compile',config,policies);
pressure('compile',undefined,{});
pressure('inspect',null,{},0);
pressure('validReport',null,'a',undefined,1);
for(const config of [undefined,{commitments:2,limits:{risk:4,noise:1}},{commitments:0,limits:{risk:0}},{limits:{risk:6}}]){
  const policy=pressure('compile',config,policies);
  const saved=compare('incidentPressure','begin',fn=>{
    const session=fn(policy,live);
    const start=session.snapshot(),receipt=session.assess('b',3);
    session.reserve('b');
    return {start,receipt,after:session.snapshot(),next:session.assess('c',3),repeat:attempt(()=>session.reserve('a'))};
  });
  assert(saved);
  pressure('validReport',policy,'b',saved.receipt,3);
  pressure('validReport',policy,'b',{...saved.receipt,ready:!saved.receipt.ready},3);
  pressure('validReport',policy,'b',{...saved.receipt,dimensions:{}},3);
  pressure('validate',policy,live);
  pressure('inspect',policy,live,3);
}
for(const [from,until,deadline] of [[.3,.7,20],[0,.5,1],[1,1,11],[.01,.02,3],[-1,2,3],[2,1,3],[1e12,2e12,5]]){
  compare('incidentAnchors','compiler',fn=>fn({dt:.1},{} )({window:{from,until}},deadline,'doc/a'));
}
const windows={a:{window:{opensAt:3,closesBefore:7},queueAt:3},b:{window:{opensAt:2,closesBefore:6}},
  c:{state:{field:'wind',when:{op:'gt',value:1}}},d:{window:{opensAt:3,closesBefore:6},queueAt:3}};
const rows={a:{candidate:'a',queuedAt:3,expiresAt:8,status:'blocked',anchor:{ready:false,reason:'early'},
  cooldown:{ready:false},pressure:{ready:false},report:{ready:false}},
  b:{candidate:'b',queuedAt:2,expiresAt:4,status:'ready'},c:{candidate:'c',queuedAt:1,status:'dispatched',terminal:{tick:2}}};
for(const tick of [0,1,2,3,5,6,7,8]){
  anchor('reservation',windows,rows,tick,6);
  anchor('reservation',windows,{},tick,3);
  anchor('inspect',windows,rows,tick);
  for(const policy of [windows.a,windows.c,{...windows.c,...windows.b}]){
    for(const value of [0,2]){
      const receipt=anchor('gate',policy,tick,()=>({probe:()=>({status:'ok',value})}));
      assert(receipt);
      anchor('valid',policy,receipt,tick);
      anchor('valid',policy,{...receipt,reason:'wrong'},tick);
    }
  }
}
anchor('inspect',null,null,0);
anchor('reservation',null,{},1,2);
for(const args of [{},{incident:'a'},{incident:'missing'},{extra:1}])
  group('incidentCandidates')('inspect',policies,rows,10,args);
for(const preferred of [[],['a'],['b','c']])
  group('incidentVariety')('deferred',{preferred,considered:Object.values(rows)});
const entries=['a','b','c','d'].map((id,i)=>({id:'doc/'+id,title:'Cloud '+id,tags:i%2?['wet']:[],
  category:i%2?'visitor':null,intensity:i===0?null:i,triggers:{},lifecycle:i===2?{}:null}));
const snapshot={candidates:{'doc/b':rows.b},lifecycle:{'doc/a':live.a},triggers:{'doc/d':{start:{tick:4}}}};
for(const filter of [{},{category:'visitor'},{tags:['wet']},{text:' CLOud '},{minIntensity:0,maxIntensity:2},
  {status:'registered'},{status:'pending'},{status:'started'},{incident:'doc/a'},{minIntensity:7},{tags:['x','x']}]){
  group('incidentCatalog')('find',entries,filter,snapshot);
  group('incidentCatalog')('find',entries,filter);
}
assert.deepEqual([...pending],[]);
report();
