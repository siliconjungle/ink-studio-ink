import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/policy.mjs';
import {policies} from '../web/portsocial-policy.mjs';
const W=original.KIT.world,port=policies(I,original.KIT),s=suite('world cleanup, budgets and sound events');
function attempt(fn){
  try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}
}
function compare(label,fn){
  const a=attempt(()=>fn(W)),b=attempt(()=>fn(port));
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
  return b.value;
}
const sound={cue:'beep',duration:.2,sourceLevelDb:80,band:'low',at:[0,1,2]};
for(const [key,values] of Object.entries({cue:['','   ','x'.repeat(512),'x'.repeat(513),3,null],
  band:['mid','high','no',undefined],sourceLevelDb:[-201,-200,250,251,NaN,Infinity,-0,'5'],
  duration:[0,.001,3600,3601,Infinity],at:[[],[1,2],[0,2,1e6],[1e7,0,0],[null,2,4],new Array(3)]})){
  for(const value of values){
    const row={...sound,[key]:value};
    compare('detailsOK',api=>api.soundEvents.detailsOK(row));
    const result=compare('describe',api=>api.soundEvents.describe(row));
    assert.equal(result.at,row.at);
    compare('validate',api=>api.soundEvents.validate(row));
  }
}
const systems={jobs:{storyCleanup:{claim:{accepts:t=>t.ok},offer:{},site:{}}}};
const target={system:'jobs'},spec={z:{offer:target,keepOutcomes:['won']},a:{claim:{...target,ok:true}},
  b:{site:target,keepOn:['expired','withdrawn']}};
for(const input of [null,{},spec,{x:{claim:target}},{x:{offer:{system:'no'}}}])
  compare('cleanup compile',api=>api.storyCleanup.compile(input,systems,'demo'));
for(const to of ['available','completed','expired','withdrawn','failed'])for(const outcome of ['won',undefined]){
  const change={to,tick:4,outcome};
  for(const tick of [4,5,6])for(const status of ['applied','skipped','bad']){
    const result=compare('cleanup lifecycle',({storyCleanup:api})=>{
      const rules=api.compile(spec,systems,'demo'),before=api.begin(rules,change),events=[];
      const after=api.advance(before,rules,tick,rule=>({status,reason:rule.id}),event=>events.push(event));
      const valid=api.valid(after,rules,change,tick);
      return {before,after,unchanged:after===before,events,valid};
    });
    if(result&&tick===5)assert.ok(result.valid);
  }
}
const rules=W.storyCleanup.compile(spec,systems,'demo'),end={to:'failed',tick:2};
const pending=W.storyCleanup.begin(rules,end);
for(const patch of [null,{},pending,{...pending,dueTick:4},{...pending,actions:{}},
  ...[null,{status:'kept'},{status:'pending',tick:3},{status:'applied',reason:'__proto__',tick:3}]
    .map(a=>({...pending,actions:{...pending.actions,a}}))]){
  for(const tick of [2,3])compare('receipt validation',api=>api.storyCleanup.valid(patch,rules,end,tick));
}
const budget={baseline:'control',systems:['jobs','world'],probes:{x:{field:'jobs/x',select:'/value',tolerance:.5},y:{field:'jobs/y'}}};
for(const config of [null,{},budget,{systems:[]},{sampleEvery:0},{sampleEvery:1},{sampleEvery:null},{sampleEvery:'1'},
  {...budget,systems:['jobs','jobs']},{...budget,probes:{bad:{field:'x',select:''}}},{...budget,baseline:' '}])
  compare('budget validation',api=>api.storyBudgets.validate(config));
function history(api,count,every){
  const samples=[];
  const tracker=api.storyBudgets.create({sampleEvery:every},{add:r=>samples.push(r),summary:()=>({n:samples.length})});
  for(let tick=0;tick<count;tick++){
    const row={transitions:[{to:'available',tick}],dropped:tick,handoffs:{transfers:[{}],last:{decision:'deferred'}},
      flow:{route:[{}],dropped:2},cleanup:{actions:{one:{status:'pending'},two:{status:'kept'}}}};
    const terminal={dropped:1,transitions:[{to:'expired',tick,reason:'late',deadline:{clock:'world'}}]};
    const storyLifecycle=tick%2?{a:row,b:{...row,commitment:{decision:'deferred'}},c:null,d:terminal}:{};
    const incidentCandidates={a:{status:'blocked'},b:{status:'ready'},c:{status:'expired',terminal:{tick,reason:'late'}}};
    tracker.observe({tick,history:[1],dropped:tick,storyLifecycle,incidentCandidates,storyFeasibility:{c:{report:{ready:false}}},
      storyTriggers:{a:{progress:{x:[1,2],y:1}}}},tick%3?{a:.25,b:.1*tick}:undefined);
  }
  const result=tracker.report();
  if(count>4096){
    assert.equal(result.samples.length,4096);
    assert.equal(result.samples.at(-1).tick,count-1);
    return {first:result.samples[0],last:result.samples.at(-1),omitted:result.omittedSamples};
  }
  return {result,samples};
}
for(const [count,every] of [[1,2],[12,3],[22,1],[4099,1]])assert.ok(compare('history',api=>history(api,count,every)));
function unrelated(api,complete){
  let tick=0;
  const engine=offset=>({view:()=>({tick,world:{id:'a',seed:3,dt:.1,systems:{jobs:{},world:{}}}}),
    profile:()=>({jobs:{calls:20-offset,ms:1+offset}}),
    query:()=>({field:()=>true,probe:field=>field==='jobs/x'?{status:'ok',value:{value:tick*offset}}:
      tick%2?{status:'ok',value:[offset]}:{status:'missing'}})});
  const plan=api.storyBudgets.unrelated(budget,engine(.25),engine(0));
  for(tick=0;tick<6;tick++){plan.sample(tick);plan.sample(tick);}
  return plan.report(6,null,complete);
}
for(const complete of [true,false])assert.ok(compare('unrelated',api=>unrelated(api,complete)));
s.report();
