import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/facts.mjs';
import {facts} from '../web/portsocial-facts.mjs';

const s=suite('world facts and interactions'), W=original.KIT.world, groups=facts(I);
const seen=new Set();
function compare(group){
  return (key,...args)=>{
    const expected=W[group][key](...args),actual=groups[group][key](...args);
    assert.deepStrictEqual(actual,expected);
    s.near(expected,actual,key,0);
    seen.add(group+'.'+key);
    return actual;
  };
}
const f=compare('worldFacts'), k=compare('worldKnowledge'), t=compare('targetedInteractions');
for(const x of [null,undefined,0,{},'', 'A_0/zone-3/b.1','_','a.','-x','.x','a/b//c','a/','a/constructor','prototype',
  '__proto__','a/💬','é','a\n','a'.repeat(96),'b'.repeat(97),...Array.from({length:6},(_,i)=>('x'.repeat(79)+'/').repeat(i+1)+'x')]){
  t('validToken',x);f('qualified',x);f('atOK',{place:x});k('holderOK',{kind:'actor',id:x});
}
const ids=['1.0','99999999.9999','123456789.0','1.10000','01.0','0.1','1.01','+1.2','1.','a.2','1.2.3','1.2\n','1',''];
for(const id of ids){
  f('eventId',id);
  f('eventReceiptOK',{id,tick:Number(id.split('.')[0]),kind:'a',system:'world'});
  for(const other of ids)f('compare',id,other);
}
for(const x of [null,{},[],{place:'world/2'},{entity:'x',socket:'y'},{socket:'x'},{point:[0,1,2]},{entity:'x',extra:true}]){
  f('atOK',x);f('eventReceiptOK',x);f('eventId',x);
}
for(const type of ['number','integer','boolean','string','point','id','__proto__','missing']){
  for(const value of [null,undefined,true,'name','x'.repeat(1025),1,2.1,Infinity,NaN,2**53,[0,1,2],[0,NaN,1],Array(3)])f('valueOK',type,value);
}
const holder={kind:'actor',id:'a'}, other={kind:'faction',id:'x/2'};
for(const row of [holder,other,{...holder},{...holder,kind:'other'},{...holder,extra:true},{}, {kind:2,id:null}]){
  k('holderOK',row);k('sameHolder',row,holder);k('keyFor',row,'1.0');
}
const schema={subjects:{who:'actor'},fields:{n:'integer'}},fact={at:{entity:'x'},subjects:{who:holder},data:{n:1}};
for(const field of ['at','subject/who','data/n','other/n','data/bad']){
  const value=k('detail',fact,field);
  if(field==='subject/who')assert.equal(value,holder);
  k('validDetail',schema,field,value);k('validDetail',schema,field,null);
  const base={value,tick:1,event:'1.2',via:'1.0',mode:'witness'};
  for(const extra of [{},{tick:2},{event:'1.0'},{via:'1.1'},{via:'1.1',mode:'report',from:other},
    {via:'1.1',mode:'report',from:holder},{extra:true},{tick:1.5},{event:'1.01'}]){
    k('validReceipt',{...base,...extra},holder,'1.0',schema,field,3);
  }
}
for(const row of [[true],[false,1,1,3,2],[false,0,1,3,3],[false,0,1,0,2],[],[0,'2','10',0,1]])t('capacityBlocker',...row);
const actor={system:'a',id:'me',generation:1};
for(const row of [actor,{}, {...actor,generation:2},{...actor,id:'you'}])t('equalActor',actor,row);
for(const extra of [{},{mode:'dormant'},{generation:0},{position:[1,2]},{id:'other'}]){
  const value={...actor,position:[0,1,2],...extra};
  const calls=[];
  const result=t('actorAt',{probe(...args){calls.push(args);return {status:'ok',value};}},actor);
  assert.deepEqual(calls,[['a/agent',undefined,{agent:'me',generation:1}],['a/agent',undefined,{agent:'me',generation:1}]]);
  if(result)assert.equal(result,value);
}
assert.equal(seen.size,16);
const definitions={m:{initial:1,min:-2,max:2},n:{initial:0}};
function effect(name,...args){
  const run=api=>{
    try{return {value:api[name](...args)};}catch(e){return {error:[e.name,e.message]};}
  };
  const before=run(W.targetedEffects),after=run(groups.targetedEffects);
  assert.deepStrictEqual(after,before);
  s.near(before,after,name,0);
  return after.value;
}
assert.equal(effect('attributes',definitions),definitions);
for(const raw of [null,[],{m:{initial:0,min:1}},{m:{initial:'2'}},{m:{initial:NaN}},{'bad/name':{initial:1}},
  {m:{initial:2,max:2}},{m:{initial:1,max:Infinity}}])effect('attributes',raw);
for(const rule of [{add:1},{add:5},{set:-5,mode:'exact'},{add:-8,mode:'clamp'},{add:1,set:2},{add:NaN},{set:null},{mode:'bad',set:1},{}]){
  const changes={m:rule};
  const valid=effect('changes',changes,definitions);
  if(valid)assert.equal(valid,changes);
  effect('adjust',{m:1,n:3},definitions,changes);
}
effect('adjust',{m:1,n:Number.MAX_VALUE},definitions,{m:{set:-0},n:{add:Number.MAX_VALUE}});
effect('changes',{m:{add:1}},undefined);
effect('changes',{x:{set:2}},definitions);
s.report();
