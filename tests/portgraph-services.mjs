import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/services.mjs';
import {functions as N} from '../build/portgraph/nodes.mjs';
import {functions as A} from '../build/portagents/signals.mjs';
import {functions as B} from '../build/portagents/input.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {installSignals,installInput} from '../web/portagents.mjs';
import {installServices} from '../web/portgraph-services.mjs';
import {functions as G} from '../build/geometry/paths.mjs';
import {functions as S} from '../build/portfield/sample.mjs';
import {functions as D} from '../build/portfield/poisson.mjs';
import {indexedPaths} from '../web/geometry-paths.mjs';
import {installSurface} from '../web/portfield-surface.mjs';

const {near,report}=suite('portgraph-services');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const W=original.KIT.world,P=original.KIT.procedural,linked=timecode(T,get);
const old=P.takeTime.create({fps:24}).at(9),fresh=linked.create({fps:24}).at(9);
const nodes=new Map(),registered=new Map(),used=new Set(),calls=new Map(),invoked=new Map();
const services={ink:name=>({portagents_signals:A,portagents_input:B})[name],
  load:get,original:get,provide:(path,fn)=>registered.set(path,fn)};
installSignals(services);
installInput(services);
registered.set('KIT.procedural.geometry.meshPaths',indexedPaths(G,get).meshPaths);
installSurface({ink:name=>({portfield_sample:S,portfield_poisson:D})[name],provide:services.provide});
function load(path){
  calls.set(path,(calls.get(path)??0)+1);
  if(path.startsWith('KIT.procedural.takeTime.'))return linked[path.split('.').at(-1)];
  return registered.get(path)??get(path);
}
const tracked=Object.fromEntries(Object.entries(I).map(([key,fn])=>[key,(...args)=>{
  invoked.set(key,(invoked.get(key)??0)+1);
  return fn(...args);
}]));
installServices({ink:name=>({portgraph_services:tracked,portgraph_nodes:N})[name],load,
  provide(path,fn,{partial}){
    const key=path.split('.')[4].replaceAll('%2E','.');
    assert.equal(typeof get(path),'function',path);
    assert.equal(partial,key!=='densityPoints');
    assert(!nodes.has(key));
    nodes.set(key,[get(path),fn]);
  }});
assert.equal(invoked.size,0);
assert.equal(calls.size,0);
function test(key,run,fail=false){
  const [ref,ink]=nodes.get(key);
  if(fail){
    assert.throws(()=>run(ref,false),e=>{
      assert.throws(()=>run(ink,true),{name:e.name,message:e.message},key);
      return true;
    },key);
    return;
  }
  const expected=run(ref,false),actual=run(ink,true);
  assert.deepEqual(actual,expected,key);
  near(expected,actual,key,0);
  used.add(key);
  return actual;
}
const key='audio.physicalSignal',samples=Float32Array.of(.25,-.5,.375,.1);
const wave={version:1,start:2,end:6,format:W.waveNetworks.traceFormat,info:{sampleRate:8000},pressure:{probe:samples}};
const modal={...wave,format:W.resonantModes.traceFormat,pickups:{probe:samples}};
const pressure=test(key,fn=>{
  const result=fn({trace:wave,selection:{name:'probe'}});
  assert.equal(result.value.samples,samples);
  return result.value;
});
const pickup=test(key,fn=>fn({trace:modal,selection:{name:'probe',metersPerUnit:.25,previous:0,beforePrevious:.2}})).value;
test(key,fn=>fn({trace:modal,selection:{name:'probe'}}),true);
test(key,fn=>fn({trace:wave,selection:{name:'no'}}),true);
const plan={format:W.physicalAudio.format,version:1,id:'speaker',sampleRate:8000,frames:22,
  sources:{left:{signal:'pressure',pcmPerUnit:.5,pan:-.4},
    right:{signal:'pickup',pickup:'acceleration',pcmPerUnit:1e-9,offsetSamples:1}},
  paths:{echo:{source:'left',gain:.5,delaySamples:1.25,pan:.3},silent:{source:'right',acoustic:{audible:false}}},
  mix:{dry:.5,wet:.25}};
const signals={pressure,pickup};
for(const sampleRate of [8000,12000,6000])for(const channels of [1,2])
  test('audio.physical',fn=>{
    const output=fn({plan:{...plan,sampleRate,channels},signals});
    assert.equal(output.value,output.mix);
    return output;
  });
for(const changes of [{frames:0},{monitorGain:1e8}])
  test('audio.physical',fn=>fn({plan:{...plan,...changes},signals}),true);
const template={a:[0,null],b:{'k/c':1}},controls={x:.75,y:2},targets=[{control:'x',path:'/a/1'},{control:'y',path:['b','k/c']}];
test('scene.bindControls',fn=>fn({template,controls,targets}));
assert.equal(template.a[1],null);
test('scene.bindControls',fn=>fn({template,controls,targets:[...targets,targets[0]]}),true);
const input={format:'ink-studio/input-compile-plan',version:1,id:'take',sources:{
  stage:{kind:'cues',items:[{id:'a',time:0,end:2,controls:{speed:1}},{id:'b',time:1,end:3,controls:{speed:2}}]}}};
test('input.compile',fn=>{
  const result=fn({plan:input});
  assert(Object.isFrozen(result.value));
  return result;
});
test('input.compile',fn=>fn({plan:{...input,sources:{}}}),true);
for(const method of ['physicalSignals.fromTrace','physicalAudio.render','pictureSignals.bind','inputScoreData.compile','inputCompilers.prepare']){
  const path='KIT.world.'+method;
  assert(registered.has(path)&&calls.has(path),path);
}
const cast={left:{actor:{id:'driver'},label:'Jo'}};
const story=W.actorPerformance.project({format:W.presentationCues.format,version:1,id:'story',cues:[
  {kind:'dialogue',target:'left',detail:{text:'Ready?',duration:1},time:0,id:'line'}]},
  {format:W.actorPerformance.planFormat,version:1,id:'story',cast});
const log={format:'ink-studio/story-events',version:1,id:'town',dt:.1,from:0,to:4,coverage:'complete',dropped:0,
  events:[{id:'2.1',tick:2,kind:'hit',system:'wall',contact:{point:[1,2,3],normal:[0,1,0],heading:[1,1,0]}}]};
const rules=Object.fromEntries(['one','two'].map((k,i)=>[k,{on:{kind:'hit'},cue:{kind:'shader',target:'main',detail:{value:.5+i*.2}}}]));
const fx=W.eventVisualEffects.project(log,{format:W.eventVisualEffects.planFormat,id:'splash',version:1,rules});
for(const [key,sheet,options,service] of [['scene.actorPerformance',story,{actor:'left'},'actorPerformance'],
  ['scene.eventEffects',fx,{channel:'main',branch:''},'eventVisualEffects']]){
  const method='KIT.world.'+service+'.open';
  test(key,(make,port)=>{
    const play=make(),before=calls.get(method)??0;
    const call=(context,extra={})=>play({sheet,...options,...extra},context);
    const first=call({time:.4}),second=call({take:old}),third=call({take:port?fresh:old});
    if(port)assert.equal(calls.get(method)-before,1);
    if(options.actor){
      assert.equal(first.pose,first.cast.left.pose);
      assert.equal(first.cast,first.value.cast);
    }else{
      assert.equal(first.active,first.value.active);
      assert.equal(first.shader,first.active.at(-1));
      assert.equal(first.position,first.shader.at);
    }
    const other=call({time:.4},options.actor?{actor:''}:{branch:'other'});
    play.clear();
    const cleared=call({time:5});
    const replaced=call({time:.4},{sheet:{...sheet}});
    if(port)assert.equal(calls.get(method)-before,3);
    return [first,second,third,other,cleared,replaced];
  });
  test(key,make=>make()({sheet,...options},{take:{}}),true);
  test(key,make=>make()({sheet:{},...options},{time:0}),true);
}
test('scene.actorPerformance',make=>make()({sheet:story,actor:'unknown'},{time:0}),true);
const measure='sim.measure';
const readings=Array.from({length:4100},(_,i)=>({time:i,value:i===4098?-99:(i%10)-3}));
const diagnostics={format:W.diagnostics.format,version:1,metrics:[
  {code:'network-energy-balance',value:-2,threshold:4,severity:'low',time:.5},
  {code:'zero',value:3,threshold:0}]};
const touch={version:1,start:3,end:6,format:W.contactExciters.traceFormat,info:{sampleRate:8000},
  tracks:{floor:{active:[1,0,1],force:Float64Array.of(3,4,0,1,2,3,-5,1,2)}}};
const sources={wave,log:{readings},diagnostics,touch};
const steady={kind:'steady-state',source:'log',rows:'/readings',fromTime:1,toTime:4100,unit:'m',target:1};
const balance={kind:'conservation',source:'diagnostics',metric:'network-energy-balance'};
const measurement=(measurements,assertions={})=>({sources,plan:{format:W.simulationMeasurements.format,version:1,id:'test',measurements,assertions}});
function checkMeasure(data){
  return test(measure,fn=>{
    const result=fn(data);
    assert.equal(result.assertions,result.value.assertions);
    assert.equal(result.measurements,result.value.measurements);
    return result;
  });
}
for(const mode of ['bias','peak','rms','mean-absolute']){
  const out=checkMeasure(measurement({a:{...steady,mode},b:{kind:'steady-state',source:'wave',target:.2,mode},
    c:{kind:'arrival',source:'wave',threshold:.1},d:{...steady,fromTime:5000,toTime:5100}},
    {a:{measurement:'a',min:0,max:10},b:{measurement:'b',expected:.5,absolute:.25,relative:.3},
      c:{measurement:'d',min:-1}}));
  assert.equal(out.measurements.a.evidence.worst.row,4098);
}
for(const mode of ['absolute','signed','ratio'])
  checkMeasure(measurement({a:{...balance,mode},b:{...balance,metric:'missing'},c:{...balance,mode,metric:'zero'}}));
const countBefore=calls.get('KIT.world.outputAdapters.trace');
checkMeasure(measurement({
  pitch:{source:'wave',kind:'signal-compare',metric:'pitch',band:[100,2000]},
  decay:{source:'wave',kind:'decay',blockSamples:2},
  frequency:{source:'wave',kind:'frequency'}
}));
assert.equal(calls.get('KIT.world.outputAdapters.trace')-countBefore,1,'one trace per source, path and option set');
const extreme=measurement({overflow:{kind:'steady-state',source:'wave',target:-Number.MAX_VALUE}});
checkMeasure({...extreme,sources:{wave:{...wave,pressure:{probe:[Number.MAX_VALUE,0,1,2]}}}});
const inactive=measurement({quiet:{kind:'contact-force',source:'touch',track:'floor'}});
checkMeasure({...inactive,sources:{touch:{...touch,tracks:{floor:{...touch.tracks.floor,active:[0,0,0]}}}}});
test(measure,fn=>fn({...inactive,sources:{touch:{...touch,tracks:{floor:{...touch.tracks.floor,active:[0,3,0]}}}}}),true);
for(const project of ['magnitude',1,[1,2,0]])for(const mode of ['rms','peak','mean'])
  checkMeasure(measurement({force:{kind:'contact-force',source:'touch',track:'floor',mode,project}}));
for(const data of [measurement({a:{...steady,target:NaN}}),measurement({a:{...balance,mode:'bad'}}),
  measurement({a:balance},{b:{measurement:'a',expected:1e308,relative:1e308}}),measurement({a:balance},{b:{measurement:'a',min:3,max:-1}}),
  measurement({a:{...steady,source:'missing'}}),measurement({a:{...steady,kind:'invalid'}})])
  test(measure,fn=>fn(data),true);
const mesh={points:[[0,0,0],[1,0,0],[1,1,0],[0,1,0],[0,0,2]],faces:[[0,1,2],[2,3,0]]};
for(const maxCost of [1,Infinity])test('meshPaths',fn=>{
  const edges=[];
  const options={maxCost,sources:[1],edgeCost(edge){edges.push(edge);return edge.length;}};
  const {value,curves,distance}=fn({mesh,sources:[0],targets:[1,2,3,4],options});
  const points=[[.25,.1,0],[.8,.9,0]];
  const distances=points.map(distance);
  const token={};
  value.distanceAt=p=>p;
  assert.equal(distance(token),token);
  return [curves,edges,distances,value.path(2),value.origin,value.predecessor,value.distances];
});
test('meshPaths',fn=>fn({mesh,sources:[6],targets:[],options:{}}),true);
test('meshPaths',fn=>fn({mesh,sources:[0],targets:[8]}),true);
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const field={bounds,sample(x,y,z,t){return 1-Math.hypot(x,y,z)+t;}};
for(const seed of [0,71]){
  test('densityPoints',fn=>{
    const calls=[];
    const options={time:.1,radius:.35,minDensity:.2,maxPoints:16,attempts:5,mask:p=>{calls.push(p.slice());return p[0]>=0;}};
    const result=fn({source:field,options},{seed});
    assert(result.value.length>0);
    return {result,calls};
  });
}
for(const options of [{time:.1,resolution:.3},{iso:.4,resolution:.38}])
  test('densityMesh',fn=>fn({source:field,options}));
for(const key of ['densityPoints','densityMesh'])for(const [source,options] of [[{},{}],[field,{iso:0,minDensity:0}],
  [{...field,bounds:{min:[0,0],max:[1,1]}},{}],[field,{time:NaN}]])
  test(key,fn=>fn({source,options},{seed:5}),true);
const controller={format:'ink-studio/controller',version:1,id:'pilot',revision:1,mode:'follow',settings:{timeConstant:.2}};
const world={format:'ink-studio/world',version:1,id:'world',dt:.1,seed:1,systems:{pilot:{kind:'feedback-controller',config:{controller}}}};
const evaluator={kind:'world',world,inputs:{drive:'pilot/target'},outputs:{
  late:{port:'pilot/value',tick:4},early:{port:'pilot/value',tick:2},check:{port:'pilot/error',tick:2}}};
const fit={format:'ink-studio/inverse-target-plan',version:1,id:'fit',parameters:{drive:{min:0,max:2}},
  targets:{late:{value:1,tolerance:.2},early:{value:.5,tolerance:.2},check:{value:0,tolerance:1}},
  settings:{maxEvaluations:8},evaluator};
test('sim.fit-targets',fn=>{
  const {value}=fn({plan:fit});
  assert(Object.isFrozen(value));
  return value;
});
for(const patch of [{settings:{maxEvaluations:5000}},{evaluator:{...evaluator,inputs:{drive:'pilot/unknown'}}},
  {evaluator:{...evaluator,outputs:{...evaluator.outputs,late:{port:'pilot/value',tick:0}}}}])
  test('sim.fit-targets',fn=>fn({plan:{...fit,...patch}}),true);
for(const name of Object.keys(I).filter(name=>name.startsWith('graph_route__')))assert.equal(invoked.get(name),1);
assert.equal(nodes.size,11);
assert.deepEqual(used,new Set(nodes.keys()));
report();
