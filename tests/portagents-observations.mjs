import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/observations.mjs';
import {installObservations} from '../web/portagents.mjs';

const {near,report}=suite('observation sweeps'),ref=original.KIT.world.observations,api={};
installObservations({ink(key){assert.equal(key,'portagents_observations');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    const group=['queries','frameOf'].includes(key)?'graphPorts':'observations';
    assert.equal(path,'KIT.world.'+group+'.'+key);assert.equal(partial,!['schedule','sampleId','measurements'].includes(key));api[key]=fn;
  }});
function check(name,run){
  const expected=run(ref),actual=run(api);
  assert.deepEqual(actual,expected,name);near(expected,actual,name,0);
  return actual;
}
function fail(run){try{run();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
for(const ticks of [[4,1,2,1,0,4],[-0,1],{from:2,to:12,every:4},{from:3,to:3},{from:0,to:10,every:1e12}])
  check('schedule',o=>o.schedule(ticks));
for(const ticks of [null,{},[],[1.2],[1,'2'],[1e10],{from:1,to:0},{from:1,to:10,every:0},{from:0,to:1e6}])
  check('schedule errors',o=>fail(()=>o.schedule(ticks)));
for(const params of [{b:3,a:[1,2]},{a:[1,2],b:3},{x:'🌍',z:{b:true,a:null}},{n:1e308},{'🌍':0,'😀':1,'\ud800':2,'\ue000':3,'aa':4,'a':5,'':6,'b':7,'11':8,'2':9}])
  check('sampleId',o=>o.sampleId('case',-1,params));
const inputs={ticks:[2,0,2],observations:{first:{field:'speed'},second:{field:'reading',path:'/data/0',ticks:[1,2]},third:{field:'off'}}};
check('measurements',o=>{
  const {observations,slots,reader}=o.measurements(inputs),calls=[];
  const query={field(key){calls.push(key);return {units:'m/s'};},
    probe(field,at,args){calls.push([field,at,args]);return field==='off'?{status:'missing'}:
      {status:'ok',value:field==='speed'?3:{data:[4]}};}};
  const read=reader(query);
  for(const slot of slots)assert(observations.includes(slot.observation));
  assert.equal(observations[0].ticks,observations[2].ticks);
  return {observations,slots,rows:slots.map(slot=>read(query,slot,.03)),calls};
});
const parameters={mass:{path:'/m',range:{min:-1,max:1,steps:4}},
  speed:{port:'motor/speed',values:[-1,0,1],tick:1}};
const cases=[{id:'one'},{id:'two'}],seeds=[1,2];
for(const op of ['eq','ne','lt','lte','gt','gte'])
  check('matrix',o=>o.matrix({parameters,cases,seeds,constraints:[{left:'mass',op,right:{parameter:'speed'}}]}));
check('scene',o=>o.matrix({parameters:{x:{values:[{a:1},{a:2}]}},
  constraints:[{left:'x',op:'eq',right:{value:{a:1}}}]},{scene:true}));
check('random',o=>o.matrix({parameters:{...parameters,f:{path:'/f',range:{min:0,max:1}}},
  sampling:{seed:42,count:10},constraints:[{left:'f',op:'gt',right:{value:.3}}]}));
for(const bad of [{parameters,runBudget:1},{seeds:[1,1]},{sampling:{seed:0,count:2}},
  {parameters:{x:{path:'/x',values:[1]}},sampling:{seed:0,count:2}},
  {parameters:{x:{path:'/x',range:{min:0,max:0,steps:2}}}}])
  check('invalid matrix',o=>fail(()=>o.matrix(bad)));
const world={id:'tiny',dt:.25,entities:{box:{position:[1e308,0,0]}}};
const spec={ticks:{from:0,to:2},seeds:[1,2],observations:{
  x:{field:'world/entity',args:{entity:'box'},path:'/position/0',units:'m'},
  missing:{field:'world/entity',args:{entity:'unknown'}}}};
check('prepare and run',o=>{
  const plan=o.prepare(spec),captures=[];
  assert(Object.isFrozen(plan)&&Object.isFrozen(plan.observations));
  const result=plan.run(world,{capture:{ticks:[0,2],frame(view,query,info){captures.push([view.tick,info]);}}});
  assert(Object.isFrozen(result)&&Object.isFrozen(result.runs));
  assert.equal(result.groups[0].summary[0].numeric.mean,1e308);
  const direct=o.run(world,spec);
  assert.deepEqual(direct,result);
  return {result,captures};
});
check('visual only',o=>{
  const plan=o.prepare({},{visual:true}),frames=[];
  const result=plan.run(world,{capture:{ticks:[1,0],frame(view){frames.push(view.tick);}}});
  return {frames,result,missing:fail(()=>plan.run(world))};
});
const graph=original.KIT.world.graphPorts;
function compareFrames(run){
  const expected=run(graph),actual=run(api);
  assert.deepEqual(actual,expected);near(expected,actual,'graph ports',0);
}
for(const bad of [null,[],{a:{}},{a:{field:'sensor',select:'/bad~'}},{a:{field:'probe',select:['constructor']}},
  {a:{field:'ok',when:{op:'bad'}}},{a:{field:'ok',when:{all:false}}}])
  compareFrames(g=>fail(()=>g.queries(bad)));
for(const when of [undefined,{all:[]},{not:{op:'exists'}},{any:[{path:'/ok',value:true},{op:'ne',value:2}]},
  {path:'/v',op:'in',value:[-1,2]},{all:[{path:'/v',op:'gt',value:1},{path:'/v',op:'lte',value:2}]}]){
  compareFrames(g=>{
    const rows=g.queries({selected:{field:'sample',at:[1,2,3],args:{x:1},select:'/a~1b/~0',when},
      full:{field:'sample'},missing:{field:'sample',select:['none']},off:{field:'off'}});
    const log=[],events=[{tick:3}],live={status:'ok',value:{'a/b':{'~':42},v:2,ok:false}};
    const query={probe(...args){log.push(args);return args[0]==='off'?{status:'unavailable'}:live;}};
    const view={world:{id:'w',seed:17,dt:.2,takeClock:{simulationRate:5}},tick:3,
      eventStream:{lineage:[{branch:'main',fromTick:0},{branch:'west',fromTick:3},{branch:'east',fromTick:4}]}};
    const frame=g.frameOf(view,query,rows,{events,eventFrom:1});
    assert(Object.isFrozen(frame.samples)&&Object.isFrozen(events));
    assert.equal(frame.samples.full,live);assert.equal(frame.events,events);
    return [g.queries(),rows,frame,log,g.frameOf({...view,eventStream:undefined},query,[])];
  });
}
report();
