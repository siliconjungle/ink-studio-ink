import assert from 'node:assert/strict';
import {install} from '../web/portsocial.mjs';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/core.mjs';

const W=original.KIT.world, s=suite('world timing');
// Inspect the actual installer without loading the other compiled modules.
const registered=new Map();
install({
  ink:name=>name==='portsocial_core'?I:{},
  original:key=>original[key],
  provide(path,fn,{partial}){
    assert.ok(!registered.has(path));
    assert.equal(typeof path.split('.').reduce((obj,key)=>obj[key],original),'function');
    assert.equal(typeof fn,'function');
    registered.set(path,{fn,partial});
  }
});
assert.equal(registered.size,230);
const prior=[...registered].filter(([key])=>key.startsWith('KIT.world.')&&!/^KIT\.world\.(surfaceState\.|sensorSources\.|waveTopology\.|waveDistributed|waveDelay|waveNetworks\.|waterBoundaries\.|story|query\.|runtime\.|runRecords\.|stepDebug\.|simulation|soundEvents\.|transfers\.|transferCoupling\.|stickSlip\.|sediment\.)/.test(key));
assert.equal(prior.length,57);
assert.equal(prior.filter(([,entry])=>entry.partial).length,9);
assert.equal([...registered.values()].filter(entry=>entry.partial).length,123);
for(const name of Object.keys(W.surfaceState)){
  const entry=registered.get('KIT.world.surfaceState.'+name);
  assert.equal(entry.partial,!['frame','isFace','prune'].includes(name));
}
for(const name of ['create','distribution','correlated','isStream','from','spatial']){
  const entry=registered.get('KIT.random.'+name);
  assert.equal(entry.partial,true);
  assert.equal(registered.get('KIT.procedural.random.'+name).fn,entry.fn);
  if(name!=='spatial')assert.equal(registered.get('Randomness.'+name).fn,entry.fn);
}
for(const name of ['prepare','missing','value'])assert.equal(registered.get('KIT.world.sensorSources.'+name).partial,name==='prepare');
for(const key of ['waveDelay','waveDistributed','waveNetworks.prepare','waterBoundaries.create'])
  assert.equal(registered.get('KIT.world.'+key).partial,true);
for(const name of ['unit','assertLink','normalize','converter','equalRate','rateText','rateValue']){
  const entry=registered.get('KIT.quantities.'+name);
  assert.equal(entry.fn,registered.get('KIT.procedural.quantities.'+name).fn);
  assert.equal(entry.partial,name!=='rateText');
}
for(const name of ['lattice','continuous','domain','open','validate','create','tracks'])
  assert.equal(registered.get('KIT.simulationInputs.'+name).partial,!['lattice','domain','continuous'].includes(name));
assert.ok(!registered.has('KIT.world.waveTopology.integer'));
assert.equal(registered.get('KIT.world.waveTopology.compile').partial,true);
assert.equal(registered.get('KIT.world.stepDebug.firstDivergence').fn,registered.get('KIT.world.runtime.firstDivergence').fn);
for(const key of ['query.projection','query.keyedChanges','simulationPlace','runtime.replay','storyEvents.timeline'])
  assert.equal(registered.get('KIT.world.'+key).partial,true);
assert.equal(registered.get('KIT.world.sparseSolver').fn,registered.get('KIT.world.solvers.sparse').fn);
for(const path of ['spatialFields.define','signalCrossings.bind'])assert.ok(registered.get('KIT.world.'+path).partial);
const added=[...registered].filter(([path])=>/^KIT\.world\.(runtime\.|stepDebug\.|runRecords\.|simulation|storyEvents\.|query\.keyedChanges$)/.test(path));
assert.equal(added.length,30);
assert.deepEqual(added.filter(([,item])=>!item.partial).map(([name])=>name).sort(),
  ['KIT.world.runRecords.difference','KIT.world.simulationAggregate.isAggregate','KIT.world.simulationAggregate.modelSpec',
    'KIT.world.stepDebug.actionSystem']);
for(const path of ['sediment.create','transfers.bind','transferCoupling.create','transferCoupling.registerLaw','stickSlip.contact',
  'storyBudgets.create','storyBudgets.unrelated','storyCleanup.compile','soundEvents.describe'])
  assert.equal(registered.get('KIT.world.'+path).partial,true);
for(const path of ['transfers.balanceOf','transfers.shape','transfers.components','stickSlip.compile',
  'query.condition','storyCommitments.validCallbacks','storyChildren.capture','storyChildren.inspect',
  'storyBudgets.validate','storyCleanup.advance','storyCleanup.begin','storyCleanup.valid','soundEvents.validate','soundEvents.detailsOK',
  'solvers.root','traceMeasurements.frequency','traceMeasurements.spectrum','spatialFields.grid'])
  assert.equal(registered.get('KIT.world.'+path).partial,false);
const seen=new Set();
function outcome(fn,args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message]};}
}
function test(group){
  return (name,...args)=>{
    const before=outcome(W[group][name],args), after=outcome(registered.get('KIT.world.'+group+'.'+name).fn,args);
    assert.deepStrictEqual(after,before,group+'.'+name+' '+JSON.stringify(args).slice(0,180));
    s.near(before,after,name,0);
    seen.add(group+'.'+name);
    return after.value;
  };
}
const t=test('timedEvents'), r=test('rates'), c=test('signalCrossings');
const input={kind:'pulse',nested:{x:1}};
const a=t('at',1,input,{sample:3,fraction:0}),b=t('within',1,3,.5,input,{fraction:1});
assert.ok(Object.isFrozen(a)&&Object.isFrozen(a.nested)&&!Object.isFrozen(input.nested));
assert.notEqual(a.nested,input.nested);
const delayed=t('select',[a,input,b],1.5,.5);
assert.equal(delayed.pending[0],b);
assert.equal(delayed.ready[1],input);
assert.ok(Object.isFrozen(delayed.ready[0].timing));
for(const event of [a,b,delayed.ready[0],input,null,{timing:{format:'foreign'}},
  ...[{time:-1},{fraction:1.1},{sample:.5},{deliveryTime:.1},{deliveryTime:Infinity}].map(x=>({timing:{...a.timing,...x}}))]){
  t('delivery',event);t('timeOf',event);t('select',[event],1);
}
for(const x of [NaN,Infinity,-1,-0,1,.25,1.01,null,'1',undefined,2**53]){
  t('at',x,input);t('at',2,input,{sample:x});t('withinTime',-0,Infinity,x);
  t('within',1,3,x,input);
}
t('withinTime','2',4,.25);
t('at',1,[]);
const close=t('at',1+Number.EPSILON,input);
t('select',[close],1);
t('boundaries',['x','y'],{x:[input,b,a],y:[close,b]},.5,1.8);
t('boundaries',['x'],{x:Array.from({length:257},(_,i)=>W.timedEvents.at(i,{}))},0,300);
for(const sample of [undefined,null,'sum','interpolate','decimate','fractional-delay','events','average','hold','?',{}]){
  c('isAdvanced',sample);r('buffered',{sample});
  for(const type of ['event','number','vec3','flag'])for(const active of [true,false]){
    for(const signal of [undefined,null,'instantaneous','event','accumulated'])r('policy',{sample,signal,to:'dest'},type,active);
    r('policy',{sample,filter:{}},type,active);
  }
}
for(const type of ['event','number','vec3',undefined])r('zero',type);
const list=[a];
assert.equal(r('add',list,[],'event'),list);
r('add',list,[b],'event');r('add',Array(10000),list,'event');
for(const x of [-0,1,Infinity,NaN,Number.MAX_VALUE,-7]){
  r('scale',x,-2,'number');r('scale',[x,3,4],.3,'vec3');
  r('add',x,x,'number');r('add',[x,1,2],[3,4,5],'vec3');
  r('add',new Float32Array([x,2]),[3,4],'vec3');
}
for(const [x,y] of [[1,0],[0,-0],[42,18],[-8,12],[4.5,3],[NaN,2],[14,Infinity],[4,NaN],[1,Number.MIN_VALUE],[1.25,Number.EPSILON],[Number.MAX_SAFE_INTEGER,1234567],["12","8"]])r('gcd',x,y);
for(const schedule of [undefined,null,{}, {every:3600},{every:0},{every:'1'},{every:3,substeps:2},{substeps:64},{substeps:65},{substeps:3},{bad:true}]){
  const world={connections:[],systems:{a:{schedule},b:{schedule:{substeps:4}}}};
  r('schedules',world,{a:{step:true},b:{output:true}});
  r('schedules',world,{a:{}});
  r('schedules',world,{a:{requestTransfers:true}},{managed:new Set(['a']),rates:()=>[{substeps:5},{substeps:14}]},true);
}
assert.equal(seen.size,15);
s.report();
