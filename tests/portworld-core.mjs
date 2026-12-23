import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/core.mjs';
import {installCore as install} from '../web/portworld.mjs';
import {checkStorage} from './portworld-storage.mjs';
import {checkCausal} from './portworld-causal.mjs';

const {near:compareValues,report,vec}=suite('portworld-core'),methods=new Map(),tested=new Set();
const near=(expected,actual,name)=>compareValues(expected,actual,name,0);
const lookup=path=>path.split('.').reduce((o,k)=>o[k],original);
const partialPaths=new Set();
install({ink:name=>{assert.equal(name,'portworld_core');return I},
  original(path){assert(['KIT.procedural.data.freeze','KIT.world.agentStorage.empty'].includes(path));return lookup(path)},
  provide(path,fn,{partial=false}={}){
    assert(!methods.has(path));
    methods.set(path,fn);
    if(partial)partialPaths.add(path.slice('KIT.world.'.length));
  }});
function compare(name,...args){
  const path='KIT.world.'+name,fn=methods.get(path);
  assert(fn,path);
  tested.add(path);
  let expected;
  try{expected=lookup(path)(...args)}catch(error){
    assert.throws(()=>fn(...args),{name:error.name,message:error.message},name);
    return;
  }
  const actual=fn(...args);
  if(expected instanceof Map)near([...expected],[...actual],name);
  else if(name==='acousticPropagation.compile'){
    const {locate,...data}=expected,{locate:find,...out}=actual;
    near(data,out);
    for(const at of [[0,0,0],[1,1,1],[2,0,0],[3,2,1],[4,2,1],[-1,0,0]])for(const hint of [undefined,'a','b','outside','bad'])
      near(locate(at,hint),find(at,hint));
  }else if(name==='directSolvers.controls'){
    near(expected.threshold,actual.threshold);
    for(const n of [0,2,5,100,1,4,250000000]){
      near(expected.fits(n),actual.fits(n));
      near(expected.take(n),actual.take(n));
      near(expected.evidence(),actual.evidence());
      near(expected.residual(n,2,-n),actual.residual(n,2,-n));
    }
  }else if(name==='boundarySignals.tape'){
    for(const a of [-2,0,.1,.5,1,1.1,2,2.5,3,4,6,12]){
      near(expected.value(a),actual.value(a),'value');
      for(const b of [-1,0,.25,1,1.5,2,2.75,4,12])near(expected.integral(a,b),actual.integral(a,b),'integral');
    }
  }else near(expected,actual,name);
  return actual;
}
for(const v of [-1,-0,0,.5,Infinity,-Infinity,NaN,null,undefined,'2',{},true,1n]){
  for(const key of ['finite','nonnegative','positive'])compare('boundarySignals.'+key,v);
  compare('boundarySignals.interval',v,1);
  compare('boundarySignals.interval',0,v);
  compare('data.vector',[1,2,v]);
}
compare('boundarySignals.interval',1e30,1);
compare('boundarySignals.interval',1e308,1e308);
for(const d of [1,0,-3,null,{},[],{keys:[]},{keys:[{time:1,value:1},{time:1,value:2}]},
  {keys:[{time:0,value:1e308},{time:10,value:1e308}]},{kind:'pulse',at:1,duration:0,amplitude:1},
  ...['hann','box',undefined,'invalid'].map(shape=>({kind:'pulse',at:.5,duration:2,amplitude:-3,shape}))])
  compare('boundarySignals.tape',d);
for(const outside of ['hold','zero'])for(const interpolation of ['step','linear'])
  for(const n of [1,2,4])compare('boundarySignals.tape',{outside,interpolation,
    keys:[3,-1,4,0].slice(0,n).map((value,i)=>({time:i+1,value}))});
const box={min:[0,-1],max:[1,1]},rows=[{bounds:box,value:5},{bounds:{min:[1,0],max:[2,3]},value:6}];
assert.equal(compare('fields.bounds',box,2),box);
assert.equal(compare('fields.patchList',rows,2),rows);
compare('fields.patchList',[{bounds:box,value:NaN}],2);
compare('fields.bounds',{min:[1,0,0],max:[0,0,0]});
compare('fields.bounds',box);
compare('data.vector',[1,2],2);
compare('data.vector',new Float64Array(3));
for(const p of [[1,0],[0,-1],[2,3],[.5,1],[3,4],[NaN,0]]){
  compare('fields.zone',p,box);
  compare('fields.zone',p);
  compare('fields.regions',rows,p);
  compare('fields.regions',[{value:10},...rows],p,-1);
}
for(const p of [[0,0,0],[1e6,-1e6,1],[1e7,0,0],[],null,[0,1,Infinity]]){
  compare('acousticPropagation.point',p);
  compare('acousticPropagation.openingStyle',{at:p},'gate');
}
for(const spec of [{},{sealed:true},{openLossDb:[1,2,3],closedLossDb:[2,2,4]},{closedLossDb:[0,0,0]},{bad:true}])
  compare('acousticPropagation.openingStyle',spec,'door');
for(const catalog of [{},{air:{speed:333},custom:{blocked:true}},{water:{loss:[1,2,3]}},{'bad key':{}},{a:{speed:0}},null])
  compare('acousticPropagation.materials',catalog);
for(let i=0;i<10;i++)compare('contactSamples.tangent',vec(),vec());
const hit={kind:'impact',point:[1,2,3],normal:[3,4,1],slip:[1,2,3],interval:.25,force:[4,8,12]};
const saved=compare('contactSamples.sample',hit,{time:2,sample:5,fraction:.4});
assert(Object.isFrozen(saved));
assert(original.KIT.procedural.data.isImmutable(saved));
assert.notEqual(saved.point,hit.point);
assert(!Object.isFrozen(hit.point));
for(const coords of [{sample:-1},{fraction:1.1},{fraction:null},{sample:2.5},{sample:0,fraction:0}]){
  compare('contactSamples.sample',hit,{time:0,...coords});
  compare('contactSamples.sample',{...hit,timing:{format:'ink-studio/event-time',time:1,...coords}});
}
compare('contactSamples.sample',{...hit,timing:{format:'ink-studio/event-time',time:2,deliveryTime:1}});
compare('contactSamples.sample',{...hit,point:[1,,3]},{time:0});
compare('contactSamples.sample',saved);
compare('contactSamples.sample',hit);
compare('contactSamples.impactTrack',saved);
compare('contactSamples.impactTrack',saved,{duration:.2});
compare('contactSamples.impactTrack',saved,{duration:-1});
for(const patch of [{normal:[0,0,0]},{force:undefined,impulse:[1,2,3]},{impulse:[1,2,4]},{interval:0},
  {kind:'bow',phase:'onset',track:'one',source:'s',target:'t'},{normal:[1e200,2e200,0]}])
  compare('contactSamples.sample',{...hit,...patch},{time:1});
for(const x of [-Infinity,-1,-0,0,.5,1,1.1,Infinity,NaN,null,'1']){
  compare('directSolvers.tolerance',x);
  compare('directSolvers.unitTolerance',x);
}
for(const v of [[],[1,-5,3],new Float32Array([1,2]),[NaN],[Infinity],[-0]]){
  compare('directSolvers.norm',v);
  compare('directSolvers.vector',v,v.length,'input');
  compare('directSolvers.controls',{},v);
}
compare('directSolvers.vector',[],1,'short');
compare('directSolvers.vector',new DataView(new ArrayBuffer(4)),1,'data');
for(const options of [{maxWork:7,absoluteTolerance:.25},{maxWork:0},{relativeTolerance:2},{absoluteTolerance:-1}])
  compare('directSolvers.controls',options,[1,3]);
const rooms=[1,2,3,4].map(area=>({area,capacity:area*3,floor:0,ceiling:3}));
const door=(from,to,sill)=>({from,to,inlet:{sill,crown:2.5},outlet:{sill:0,crown:2.5},k:3,maxFlow:2});
const layout={rooms,doors:[door(0,1,1),door(0,2,1),door(0,3,.5),door(3,1,0)],
  vents:[{room:1,height:2},{room:2,height:3}],ambient:101325,specificWeight:9810};
for(const w of [-1,0,1,2,3,4]){
  for(const key of ['level','airSpace','empty'])compare('enclosedFlow.'+key,rooms[0],w);
  for(const h of [1,3])compare('enclosedFlow.dryVent',rooms[0],h,w);
  for(const open of [false,true])compare('enclosedFlow.hydraulic',layout,0,[w],[1.2],[open],layout.doors[0].inlet);
}
for(const water of [[0,0,0,0],[3,6,9,12],[2,1,3,0],[.1,5,8,10],new Float64Array([2,0,1,1])]){
  const state={water,gas:[1,3,2,4],airExchange:1};
  for(const opening of [[0,0,0,0],[1,.5,1,1]])for(const vent of [[false,false],[true,true]]){
    compare('enclosedFlow.air',layout,water,state.gas,opening,vent);
    for(const dt of [0,.03,.12])compare('enclosedFlow.exchange',layout,state,opening,vent,dt);
  }
}
compare('enclosedFlow.exchange',layout,{water:[2,1,0,1],gas:[1,1,1,1],airExchange:0},[1,1,1,1],[true,false],7);
const d=(key,...args)=>compare('durability.'+key,...args);
const fatigue={endurance:1,life:5,exponent:2.5},plastic={yield:.1,creep:2,limit:.5};
for(const spec of [{},{sections:1},{axis:3},{fatigue:{}},{plastic},{fatigue},{fatigue:{...fatigue,life:1e-5}},
  {plastic:{...plastic,limit:4.1}},{plastic:{...plastic,creep:{wet:0,dry:1}}},{fatigue:{...fatigue,extra:2}}])
  d('checkStructure',spec);
for(const spec of [{},{sectionModulus:0},{travelRate:-1},{fatigue:{}},{fatigue}])d('checkWear',spec);
for(const material of [null,{fatigue}]){
  const spec=d('checkWear',{maxPlay:1,travelRate:.03});
  let old=d('jointInitial',-1);
  for(const value of [1,1,2,-3,4,-1,0]){
    const next=d('joint',old,spec,material,{before:old.actual,value,load:Math.abs(value)*4});
    d('jointValidate',next);
    old=next;
  }
  d('jointValidate',{...old,play:-1});
}
for(const channels of [[],[{damage:1.1}],[{damage:.2},{damage:.4}]])d('damage',{channels});
const body={rotation:[0,-1,0,1,0,0,0,0,1],position:[1,2,3],half:[1,1.5,2]};
const child={...body,half:[.5,.5,.5],angular:[1,-2,3],velocity:[4,0,2]};
const v=[-1,2,3];
assert.equal(d('bendPoint',body,v),v);
assert.equal(d('unbendPoint',body,v),v);
assert.equal(d('unbendNormal',body,v,v),v);
assert.equal(d('fragment',body,child,0,v),child);
d('validateBend',{axis:0,offsets:[v,v,v]});
for(const axis of [0,1,2])for(const bearings of ['fixed-start','ends']){
  const spec=d('checkStructure',{axis,bearings,sections:4,plastic,fatigue});
  let row=d('beamInitial',spec);
  d('beamValidate',row,spec);
  d('beamValidate',{...row,loads:-1},spec);
  d('beam',row,body,spec,null,[],.1);
  for(const sign of [1,-1,1]){
    const loads=[{point:body.position,force:[sign*50,sign*80,sign*90]},{point:[4,3,2],force:[-2,4,8]}];
    const result=d('beam',row,body,spec,null,loads,.01);
    row=result.next;
    d('beamValidate',row,spec);
    d('validateBend',result.bend);
    const bent={...body,bend:result.bend};
    for(const u of [-1,0,.25,.5,1,2]){
      const p=[u,u,u];
      d('physicalAt',bent,axis,u);
      d('bendPoint',bent,p);
      d('unbendPoint',bent,p);
      d('unbendNormal',bent,p,v);
    }
    d('unbendNormal',bent,v,null);
    d('fragment',bent,child,axis,[.2,.1,.3]);
    assert.equal(d('fragment',bent,child,(axis+1)%3,v),child);
  }
}
for(const key of [null,undefined,1,'','__proto__','prototype','constructor','_','-x','.x','A.b-9','a'.repeat(96),
  'a'.repeat(97),'é','x y','a\\n','a/','🌱','0']){
  compare('data.safeKey',key);
  compare('data.id',key);
}
for(const item of [null,{},[],{a:1},{z:1},{a:1,b:1}])for(const keys of [['a','b'],['a',2],[],'abc'])
  compare('boundarySignals.fields',item,keys);
const geometry={rooms:[{id:'a',bounds:{min:[0,0,0],max:[1,2,3]}},{id:'b',bounds:{min:[2,0,0],max:[4,2,1]}}],
  exterior:['outside'],openings:[{id:'door',from:'a',to:'b',fromPort:{sill:0,crown:.5}},{id:'vent',from:'outside',to:'a'}]};
for(const styles of [new Map(),new Map([['door',{at:[2,3,4],fromAt:[2,2,2]}]]),new Map([['bad',{}]])])
  compare('acousticPropagation.compile',geometry,styles);
for(const patch of [{rooms:[]},{exterior:['a']},{openings:[{id:'a',from:'b',to:'b'}]},
  {openings:[{id:'x',from:'a',to:'b',toPort:{sill:2,crown:3}}]}])
  compare('acousticPropagation.compile',{...geometry,...patch},new Map());
function solves(matrix,b,options){
  const dense=matrix.map(row=>Float64Array.from(row)),rhs=Float64Array.from(b);
  const band={lower:dense.slice(1).map((r,i)=>r[i]),diagonal:dense.map((r,i)=>r[i]),upper:dense.slice(0,-1).map((r,i)=>r[i+1])};
  compare('directSolvers.dense',dense,rhs,options);
  compare('directSolvers.tridiagonal',band,rhs,options);
  assert.deepEqual(dense,matrix.map(row=>Float64Array.from(row)));
  assert.deepEqual(rhs,Float64Array.from(b));
}
for(const [m,b] of [[[[2]],[0]],[[[0]],[1]],[[[1e-320]],[1e20]],[[[0,1],[1,0]],[1,2]],
  [[[1,2],[2,4]],[1,3]],[[[1,0],[0,1]],[1e308,-1e308]],[[[0,2,3],[1,0,1],[0,1,4]],[1,2,3]]]){
  solves(m,b);
  for(let maxWork=1;maxWork<=48;maxWork++)solves(m,b,{maxWork});
}
for(let n=1;n<=9;n++)for(let k=0;k<6;k++){
  const matrix=Array.from({length:n},()=>vec(n,5));
  solves(matrix,vec(n),{pivotTolerance:k===0?1:0,relativeTolerance:0});
}
for(const options of [{maxWork:0},{pivotTolerance:2},{relativeTolerance:NaN},{absoluteTolerance:-1}])solves([[1]],[1],options);
for(const key of ['dense','tridiagonal']){
  compare('directSolvers.'+key,[],[]);
  compare('directSolvers.'+key,[[1]],[NaN]);
  compare('directSolvers.'+key,[[1,2]],[1]);
}
const acoustic=original.KIT.world.acousticPropagation;
const path='KIT.world.acousticPropagation.propagation';
const engine=methods.get(path);
tested.add(path);
const topology={...geometry,openings:[...geometry.openings,{id:'return',from:'b',to:'outside',at:[3,1,.1]}]};
const liquid=[{geometry:{rooms:[{bounds:{min:[.1,0,.2],max:[.7,2,.9]}}]},levels:[.8]}];
const tuning={metersPerWorld:1.5,mediumStep:.5,routeDistanceDb:.11,mediaProfiles:acoustic.materials({}),
  compile:g=>acoustic.compile(g,new Map(g.openings.map(o=>[o.id,acoustic.openingStyle({sealed:o.id!=='return'},o.id)])))};
for(const patch of [{fractions:[1]},{fractions:[0,1,1],levels:[0]},{fractions:[1,-1,0]}])
  compare('acousticPropagation.propagation',{geometry:topology,...patch},[],null,tuning);
for(const mode of ['dry','wet','liquid','sampled','vacuum','sealed']){
  const layout={geometry:topology,fractions:mode==='sealed'?[0,0,1]:[1,.4,.75],
    levels:mode==='wet'?[1,.4]:undefined};
  const extra=mode==='liquid'||mode==='sampled'?liquid:[];
  const calls=[[],[]];
  const reader=i=>mode==='sampled'||mode==='vacuum'?p=>{
    calls[i].push(p.slice());
    return p[0]>1?(mode==='vacuum'?'vacuum':'water'):undefined;
  }:null;
  let before,after;
  for(let pass=0;pass<2;pass++){
    before=acoustic.propagation(layout,extra,reader(0),{...tuning,reuse:before?.mediaGraph});
    after=engine(layout,extra,reader(1),{...tuning,reuse:after?.mediaGraph});
    for(const band of [0,1,2,0])for(const args of [
      [[.1,.2,.3],[.7,1.5,.7],0,0],[[.1,.5,.4],[2.5,.3,.5],0,1],[[3,1,.7],[-1,.3,.1],1,2],
      [[1,1,1],[1,1,1],0,0],[[3,1,.4],[.2,.5,.1],1,0]]){
      const expected=before.route(...args,band),actual=after.route(...args,band);
      near(expected,actual,mode+' route');
      if(expected.links)near(before.blockedOpenings(expected.links),after.blockedOpenings(actual.links),mode+' blocked');
    }
    near(before.mediaGraph.edges,after.mediaGraph.edges,mode+' edges');
    near([...before.mediaGraph.initialized],[...after.mediaGraph.initialized],mode+' rooms');
    near([...before.mediaGraph.portalMedia],[...after.mediaGraph.portalMedia],mode+' portals');
    near(calls[0],calls[1],mode+' samples');
  }
}
const event=(name,...args)=>compare('committedEvents.'+name,...args);
for(const key of ['0.0','01.002','12345678.1234','123456789.1','1.12345','1.2.3','.2','1.','-1.0','1e3.1','9','bad','',null,2]){
  event('eventId',key);
  event('tickOf',key);
}
const base=event('stream',undefined,0);
assert.equal(event('stream',base,1,'main'),base);
const other=event('stream',base,2,'other');
const latest=event('stream',other,2,'latest');
assert(original.KIT.procedural.data.isImmutable(latest));
event('stream',latest,0,'early');
event('stream',base,2,'bad id');
event('stream',{version:1,lineage:[{branch:'a',fromTick:1}]},2);
for(const stamp of [-1,0,2,3,100])for(const stream of [undefined,base,latest])event('branchAt',stream,stamp);
const details={tick:5,id:'5.2',kind:'transfer',system:'orders',story:'doc/story',agent:'some/agent',from:'a',to:'b',
  evidence:{kind:'event',events:['1.0','1.0','5.1','5.2','5.3','6.0','bad']},causes:[{id:'3.1'},'2.1'],
  fact:{subjects:{agent:{kind:'agent',id:'some/agent'}},at:{entity:'e',place:'p'},causes:[{id:'2.1'}]},
  subjects:[{kind:'site',id:'here'},{kind:'site',id:'here'}],order:{agent:'some/agent'},learning:{via:{x:'2.2'}}};
event('context',details,'world',latest,{command:{index:1,action:'move',source:'2.3',id:'cmd'},
  causalParents:['omitted','c.2.1','c.3.0','bad','omitted'],lifecycle:{'doc/story':{flow:{current:{stage:'work',visit:5}}}}});
event('context',{...details,kind:'event-action-scheduled',trigger:'4.0',story:'s',document:'d',stage:'go',visit:1},'world');
event('context',{tick:0,id:'0.0'},'world',base);
const committed=event('read',details,'world',latest);
assert(original.KIT.procedural.data.isImmutable(committed));
event('read',{...details,eventContext:{version:1,story:'saved'}},'world',latest);
checkStorage({original,methods,tested,near,compare});
checkCausal({original,methods,tested,near,compare});
const forecast={startTick:1,endTick:5,firstObserved:{tick:2,at:[1,2,3]},firstVisible:{tick:3,pixel:[50,80],viewport:[100,120]},
  samples:[1,2,3,4,5].map(tick=>{
    const frame={tracks:[{at:tick===2?null:[tick,0,0]},{at:[1,1,1]}],flows:[{at:[0,0,0],to:[1,2,3]}]};
    return {tick,baseline:frame,proposal:frame};
  })};
for(const key of ['forecast.commands','forecast.layer']){
  for(const options of [undefined,{tick:1},{branches:[]},{branches:['proposal'],ghosts:0},{tick:4,colors:{first:'#ff0000'}},
    {screenMarker:[100,120]},{ghosts:2,markers:false},{tick:6},{branches:['baseline','baseline']},{colors:{first:'bad'}}])
    for(const viewCompared of [false,true])compare(key,{...forecast,viewCompared},options);
}
const drawing=methods.get('KIT.world.forecast.commands')(forecast);
assert.equal(drawing[0].from,forecast.samples.at(-1).baseline.flows[0].at);
assert.equal(drawing.find(item=>item.type==='path'&&!item.closed).points[0],forecast.samples[2].baseline.tracks[0].at);
for(const offset of [0,.125,-.25,Infinity])compare('actionWindows.markers','actor',
  [null,{type:'animation',time:1,name:'hit'},{type:'other'},{type:'animation',time:0,name:'go'}],offset);
compare('actionWindows.markers','bad id',[]);
const active=[{kind:'fog',amount:.3},{kind:'fog',amount:0},{kind:'light',amount:1}];
for(const limit of [0,1,24])compare('eventVisualEffects.visible',{active},'fog',limit);
assert.equal(compare('eventVisualEffects.visible',{active},'light')[0],active[2]);
for(const species of [[],['red'],['red','blue','green'],['blue','blue','red']]){
  compare('aggregatePopulation.population',{pages:[]},species);
  compare('aggregatePopulation.population',{pages:[{ids:['a','b','c'],details:['blue','red','blue'].map(species=>({species}))}]},species);
}
assert.deepEqual(partialPaths,new Set(['committedEvents.stream','committedEvents.read','committedEvents.context',
  'data.copy','data.equal','agentStorage.rows','agentStorage.edit','agentStorage.get','agentStorage.view','agentStorage.legacyState',
  'causality.begin','causality.initial','causality.trace',
  'acousticPropagation.compile','acousticPropagation.propagation','contactSamples.sample','contactSamples.impactTrack',
  'enclosedFlow.air','enclosedFlow.exchange','durability.beam']));
const large={keys:Array.from({length:4096},(_,time)=>({time,value:time%7}))};
const expectedSignal=original.KIT.world.boundarySignals.tape(large);
const actualSignal=methods.get('KIT.world.boundarySignals.tape')(large);
for(const t of [0,1,2047.5,4094.25,4095,4096]){
  near(expectedSignal.value(t),actualSignal.value(t),'large signal');
  near(expectedSignal.integral(1.25,t),actualSignal.integral(1.25,t),'large integral');
}
assert.equal(tested.size,methods.size);
console.log('Compared paths',tested.size,'partial',partialPaths.size);
report();
