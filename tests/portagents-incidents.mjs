import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/incidents.mjs';
import {installIncidents} from '../web/portagents.mjs';

const {near,report}=suite('incident decisions');
const W=original.KIT.world,bindings={},pending=new Set();
installIncidents({
  ink(name){assert.equal(name,'portagents_incidents');return I;},
  original(path){assert.equal(path,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,!['draw','before','active','publish'].includes(key));
    assert(!pending.has(path));
    pending.add(path);
    (bindings[group]??={})[key]=fn;
  }
});
function outcome(fn,args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message]};}
}
const check=group=>(key,...args)=>{
  const path='KIT.world.'+group+'.'+key;
  const expected=outcome(W[group][key],args),actual=outcome(bindings[group][key],args);
  assert.deepEqual(actual,expected,path);
  near(expected,actual,path,0);
  if(!actual.error)pending.delete(path);
  return actual.value;
};
const select=check('incidentSelection'),cool=check('incidentCooldowns'),variety=check('incidentVariety');
let rejected=false;
for(const weight of [0,1,7,2**31+1,2**32,2**32+1])
  for(let seed=-2;seed<20;seed++){
    const draw=select('draw',seed,'storm',123,weight,seed%2?'中文😀':undefined);
    if(draw?.attempt)rejected=true;
  }
assert(rejected);
const candidates=['doc/red','doc/blue','doc/gray','doc/white','doc/black'];
const rows=candidates.map((candidate,i)=>({candidate,queuedAt:i%2,status:i===3?'pending':'ready',expiresAt:20,
  report:{tick:10,ready:i!==3}}));
const policyFor=key=>({pool:'sky',weight:[1,3,0,1,1][candidates.indexOf(key)]});
const allowed=key=>key!==candidates[4];
for(const row of rows)select('before',row,rows[0]);
select('select',0,10,rows,()=>undefined,allowed);
select('select',1,10,rows,policyFor,()=>false);
select('select',1,10,rows.slice(0,1),policyFor,allowed);
select('select',1,10,rows,()=>({pool:'sky',weight:2**32}),allowed);
const result=select('select',1,10,rows,policyFor,allowed);
const [[winner,selection]]=result;
assert(Object.isFrozen(selection)&&Object.isFrozen(selection.candidates));
const state=Object.fromEntries(rows.map(row=>[row.candidate,row.candidate===winner?
  {...row,selection,status:'dispatched',terminal:{tick:10,reason:selection.reason}}:row]));
for(const seed of [1,2])select('validate',state,seed,policyFor,()=>null,allowed);
const tampered=structuredClone(state);
tampered[winner].selection.draw.word++;
select('validate',tampered,1,policyFor,()=>null,allowed);
for(const filters of [{},{winner},{pool:'sky'},{pool:'other'},{winner:'bad'},{extra:1}])select('inspect',state,11,filters);

const story=(world,character)=>({lifecycle:{cooldown:{scopes:{character:['b','a']},for:{world,character}}}});
const docs=[{id:'doc',stories:{red:story(.3,.6),blue:story(.1,.9),gray:{}}}];
cool('compile',[],.1);
cool('compile',docs,0);
cool('compile',docs,1e-12);
const policies=cool('compile',docs,.1);
assert.equal(policies['doc/red'].ticks.world,3);
const lifecycle={'doc/red':{transitions:[{tick:2,to:'completed'}]},'doc/blue':{transitions:[{tick:3,to:'failed'}]}};
for(const tick of [1,2,3,4,5,6,9,13]){
  const live=cool('active',policies,lifecycle,tick);
  for(const key of ['doc/red','doc/absent'])cool('assess',policies,live,key,tick);
  const events=[];
  W.incidentCooldowns.publish(policies,lifecycle,tick,(...args)=>events.push(args));
  const actual=[];
  bindings.incidentCooldowns.publish(policies,lifecycle,tick,(...args)=>actual.push(args));
  assert.deepEqual(actual,events);
  cool('publish',policies,lifecycle,tick,()=>{});
  for(const filters of [{},{scope:'character',id:'b'},{scope:'world'},{id:'a/b'},{scope:'world',id:'a'}])
    cool('inspect',policies,lifecycle,tick,filters);
}
cool('inspect',null,{},1,{});

for(const value of [undefined,{}, {family:0},{location:33},{cast:1.5},{unknown:1},{situation:32}])
  variety('policy',value,'settings');
const settings=variety('policy',{situation:3,cast:1},'settings');
const identity={cast:['a'],situation:{source:'authored',id:'red'}};
const model={identities:{'doc/red':identity,'doc/old':identity,'doc/blue':{cast:['b']}}};
const prior={candidate:'doc/old',queuedAt:1,status:'dispatched',terminal:{tick:8}};
const queued={'doc/old':prior,'doc/red':rows[0],'doc/blue':rows[1]};
const receipt=variety('rank',settings,model,queued,candidates.slice(0,2),10);
assert.deepEqual(receipt.preferred,['doc/blue']);
variety('rank',settings,null,queued,[],10);
variety('rank',settings,model,{...queued,'doc/old':{...prior,storyteller:{mode:'manual'}}},['doc/red'],8);
const chosen={...rows[1],status:'dispatched',terminal:{tick:10},storyteller:{mode:'automatic'},variety:receipt};
const saved={...queued,'doc/blue':chosen};
const decisions=variety('validate',settings,model,saved,policyFor,allowed,()=>null);
assert.deepEqual(decisions.get(10),new Set(['doc/red']));
variety('validate',settings,model,saved,policyFor,()=>false,()=>null);
variety('inspect',model,settings,saved,12);
variety('inspect',null,null,null,5);
assert.deepEqual([...pending],[]);
report();
