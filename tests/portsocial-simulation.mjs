import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/simulation.mjs';
import {simulationServices} from '../web/portsocial-simulation.mjs';
const W=original.KIT.world,port=simulationServices(I,original.KIT,key=>original[key]),s=suite('simulation representations, chunks and clocks');
function run(fn){
  try{return fn();}catch(e){return {error:[e.name,e.message]};}
}
function compare(label,fn){
  const expected=run(()=>fn(W)),actual=run(()=>fn(port));
  assert.deepStrictEqual(actual,expected,label);
  s.near(expected,actual,label,0);
  return actual;
}
const spec={model:'sum',preserve:['mass']};
function provider(delta=0){
  return {
    step:state=>state,output:state=>state.mass,
    fields:{mass:{read:ctx=>ctx.state.mass},direct:{read:()=>-1}},
    simulationAggregate(){
      return {quantities:{mass:{units:'kg',tolerance:1e-6}},
        expand:data=>({mass:data.sum}),reduce:state=>({sum:state.mass+delta}),
        step:(data,ctx)=>ctx.idle?data:{sum:data.sum+1},output:data=>data.sum,
        measure:(value,aggregate)=>({mass:aggregate?value.sum:value.mass}),validate(){},
        fields:{direct:ctx=>ctx.state.sum}};
    }
  };
}
function transitions(api,delta){
  const A=api.simulationAggregate,base=provider(delta),systems={tank:base},adapter=A.define(base,spec,'tank');
  const models=new Map([['far',adapter],['mid',adapter]]);
  const chunks={managed:new Map([['tank',{chunk:'site',models}]])};
  const bound=A.bind(systems,chunks),state={tank:{mass:4}},events=[],result=[];
  for(const level of ['near','far','far','mid','near']){
    const selected={entries:{site:{level,sleeping:false}}};
    const change=bound.transition(state,selected,(...args)=>events.push(args));
    bound.validate(state,selected);
    const value=state.tank,ctx={state:value},view=bound.view(Object.freeze({...state}));
    const stepped=systems.tank.step(value,{idle:true});
    const data={change,state:value,isAggregate:A.isAggregate(value),spec:A.modelSpec(value,models),
      read:bound.readState('tank',value),view:view.tank,same:view.tank===bound.readState('tank',value),
      mass:systems.tank.fields.mass.read(ctx),direct:systems.tank.fields.direct.read(ctx),
      representation:systems.tank.simulationRepresentation(value),idle:stepped===value};
    if(A.isAggregate(value)){
      data.advanced=A.advance(adapter,value,{});
      data.retained=bound.retainDetail('tank',value,{mass:5});
      data.invalid=run(()=>bound.validate(state,{entries:{site:{level:'near'}}}));
    }
    result.push(data);
  }
  return {result,events};
}
const switched=compare('reduce, relabel, expand',api=>transitions(api,0));
assert.equal(switched.events.length,2);
for(const delta of [1e-7,.01,Infinity])compare('preservation',api=>transitions(api,delta));
for(const raw of [null,{}, {model:'x',preserve:[]},{model:'sum',preserve:['bad']}]){
  compare('aggregate definition',api=>api.simulationAggregate.define(provider(),raw,'tank'));
}
compare('no managed members',api=>api.simulationAggregate.bind({},null));
for(const value of [null,{},undefined,{format:'other'},{format:'ink-studio/aggregate-state',level:'far'}]){
  compare('marker',api=>api.simulationAggregate.isAggregate(value));
  compare('modelSpec',api=>api.simulationAggregate.modelSpec(value,new Map([['far',{spec}]])));
}
const bounds={axes:'xz',min:[-3,2],max:[4,5]},entry={writer:'p',field:'q',bounds,reason:'one'};
for(const rhs of [bounds,null,{...bounds,axes:'xy'},{axes:'xz',min:[-4,3],max:[3,7]}]){
  compare('merge writes',api=>{
    const rows=api.simulationChunks.mergeWrites([entry],[{...entry,bounds:rhs},{...entry,writer:'b'}]);
    return {rows,same:rows[0]===entry};
  });
}
function simulate(api,dimensions){
  const world={id:'yard',dt:.1,systems:{tank:{kind:'store'}},simulationChunks:{
    grid:{dimensions,size:10},hysteresis:1,levels:[
      {id:'near',within:2,substeps:2},{id:'far',within:10,every:2,systems:{store:{aggregate:spec}}},{id:'sleep',sleep:true}],
    chunks:{site:{index:Array(dimensions).fill(0),systems:['tank'],wake:{holdTicks:2,spatial:true}}},
    focus:{eye:{at:[0,0,0]}}}};
  const plan=api.simulationChunks.compile(world,{tank:provider()});
  let state=plan.blank();
  const results=[],events=[];
  for(const [tick,distance] of [0,11,13,15,18,34,34,34,34,34,34,34,34,34,34,34,1].entries()){
    const focus={id:'eye',at:distance?[distance,1,1]:null};
    plan.checkAction('chunk-focus',focus);
    state=plan.action(state,'chunk-focus',focus,tick);
    if(tick===12){
      const args={chunk:'site',level:'far',ticks:2};
      plan.checkAction('chunk-level',args);
      state=plan.action(state,'chunk-level',args,tick);
    }
    const next=plan.select(state,()=>undefined,tick,{commanded:new Set(tick===6?['tank']:[]),
      hasEvents:()=>tick===9,affected:()=>tick===14,emit:(...args)=>events.push(args)});
    state=next.state;
    plan.validate(state,tick);
    results.push({state,active:[...next.active],due:[...next.due]});
  }
  return {rates:plan.rates('tank'),results,events,
    invalid:run(()=>plan.validate({...state,clocks:{tank:{...state.clocks.tank,pending:100}}},16))};
}
for(const n of [2,3]){
  const output=compare('chunk residency '+n,api=>simulate(api,n));
  assert.ok(output.events.length>1);
  assert.ok(output.invalid.error);
}
for(const simulationChunks of [undefined,null,{}, {levels:[],chunks:{}}])compare('invalid config',api=>api.simulationChunks.compile({simulationChunks},{}));
const cuts=[{id:'end',frame:7},{id:'start',frame:2}],clock={at:frame=>({frame,tick:frame*2})};
for(const loop of [undefined,{from:3,to:10,state:'restore'},{from:3,to:10,state:'carry'},{from:2,to:2,state:'carry'}]){
  for(const rules of [{},{start:{state:'reset',warmup:2}},{end:{state:'reset'}},{x:{state:'carry'}}]){
    compare('transport',api=>{
      const plan=api.simulationTransport.compile({loop,warmup:1,cuts:rules},clock,cuts);
      return [0,1,2,3,6,7,8,9,10].flatMap(frame=>[0,1,5,10000000].map(i=>
        ({next:plan.next(frame,i),single:plan.next(frame),at:run(()=>plan.locate(clock.at(frame),i))})));
    });
  }
}
for(let n=0;n<39;n++){
  const cuts=Array.from({length:n},(_,i)=>({id:'cut'+i,frame:Math.floor(s.random()*10)}));
  const rules=Object.fromEntries(cuts.map((cut,i)=>[cut.id,i%3?{state:'reset',warmup:i}:{state:'carry'}]));
  compare('stable cut order '+n,api=>{
    const calls=[];
    const plan=api.simulationTransport.compile({cuts:rules},{at:frame=>{calls.push(frame);return clock.at(frame);}},cuts);
    return {calls,locations:Array.from({length:12},(_,frame)=>plan.locate(clock.at(frame)))};
  });
}
async function place(api){
  const source={id:'clock',dt:.1};
  const site=api.simulationPlace({id:'port',source,visual:false,canArrive:()=>true});
  const first=await site.prepare({id:'port',time:1});
  const same=first===await site.prepare({previous:first,id:'port',time:1});
  const ticks=[];
  for(const time of [1,1.1,1.3,1.55,1.2,2]){
    first.step({time});ticks.push(first.view().tick);
  }
  const saved=first.checkpoint();
  const restored=await site.prepare({id:'port',time:2,state:saved});
  restored.step({time:2.5});
  return {ticks,same,id:site.id,identical:first.checkpoint()===saved,after:restored.view().tick,arrive:first.canArrive(),
    invalid:run(()=>first.step({time:.99})),aborted:await site.prepare({signal:{aborted:true}})};
}
const expected=await place(W),actual=await place(port);
assert.deepStrictEqual(actual,expected);s.near(expected,actual,'simulation place',0);
compare('invalid place',api=>api.simulationPlace({}));
s.report();
