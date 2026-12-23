import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/nodes.mjs';
import {functions as M} from '../build/portagents/motion.mjs';
import {functions as S} from '../build/portagents/stream.mjs';
import {stream} from '../web/portagents-stream.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {installNodes} from '../web/portgraph-nodes.mjs';
const {near,report}=suite('portgraph-nodes');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const linked=timecode(T,get),P=original.KIT.procedural;
const old=P.takeTime.create({fps:60}).at(2),fresh=linked.create({fps:60}).at(2);
let sessions=0;
const liveSnapshots=stream(S,original.KIT).liveSnapshots;
const load=path=>{
  if(path==='KIT.world.liveSnapshots.receiver')return liveSnapshots.receiver;
  if(path.startsWith('KIT.procedural.takeTime.'))return linked[path.split('.').at(-1)];
  if(path==='KIT.world.models.session')sessions++;
  return get(path);
};
const api=new Map(),used=new Set();
const invoked=new Map();
const tracked=module=>Object.fromEntries(Object.entries(module).map(([key,fn])=>[key,(...args)=>{
  invoked.set(key,(invoked.get(key)??0)+1);
  return fn(...args);
}]));
installNodes({ink:key=>tracked({portgraph_nodes:I,portagents_motion:M}[key]),original:get,load,
  provide(path,fn,{partial}){
    const key=path.split('.')[4].replaceAll('%2E','.');
    assert.equal(partial,!['attributeTable','attributeTransfer','attributeRemap','audio.soundMeasurements'].includes(key),key);
    assert.equal(typeof get(path),'function',path);
    assert(!api.has(key));
    api.set(key,[get(path),fn]);
  }});
assert.equal(invoked.size,0,'graph node installation must not call Ink');
function compare(key,invoke,fail=false){
  const [ref,port]=api.get(key);
  if(fail){
    assert.throws(()=>invoke(ref,false),e=>{
      assert.throws(()=>invoke(port,true),{name:e.name,message:e.message},key);
      return true;
    },key);
    return;
  }
  const expected=invoke(ref,false),actual=invoke(port,true);
  assert.deepEqual(actual,expected,key);
  near(expected,actual,key,0);
  used.add(key);
  return actual;
}
const points=[[0,0,0],[1,0,0],[0,1,0]],mesh={points,faces:[[0,1,2]]};
const entities=points.map((point,i)=>({point,id:'p'+i})),domain='point';
const channels={t:{type:'number',values:[0,.1,.9]}};
for(const d of ['vertex','edge','face','corner'])compare('attributeElements',fn=>fn({geometry:mesh,domain:d}));
const source=compare('attributeTable',fn=>{
  const {value,field}=fn({domain,entities,channels});
  return {value,samples:points.map(p=>field.sample(p))};
}).value;
const field=P.attributes.nearest(P.attributes.open(source));
compare('attributeTransfer',fn=>fn({source:field,entities,domain:'vertex',options:{maxDistance:.5}}));
compare('attributeRemap',fn=>{
  const lineage=[{id:'p0',from:[{id:'p0',weight:.2},{id:'p1',weight:.8}]}];
  const {value,report,field}=fn({source,entities,domain,lineage,options:{retain:true}});
  return {value,report,sample:field.sample([.1,0,0])};
});
compare('attributeMesh',fn=>fn({mesh,options:{vertex:{}},vertex:channels,face:null}).value.sample([.1,.2,.3]));
compare('attributeLineage',fn=>fn({domain:'curve-control',evidence:{operations:[{controls:[{id:'x',from:[{id:'y',weight:1}]}]}]}}));
compare('attributeLineage',fn=>fn({domain:'splat',evidence:{operations:[{op:'split',id:1,children:[{id:2},{id:3}]}]}}));
for(const key of api.keys())if(key.startsWith('attribute'))compare(key,fn=>fn({domain:'bogus'}),true);

for(const key of api.keys())if(key.startsWith('kernel.')){
  const example=P.graph.operations[key].example.project.nodes.example.inputs;
  const input={config:{},commands:[],checkpoint:{},...example};
  compare(key,(make,port)=>{
    const run=make(),before=sessions;
    const call=(clock,ctx={},extra={})=>run({...input,...extra,clock},{time:0,...ctx});
    const clock={...input.clock,tick:undefined};
    const a=call({...clock,tick:0}),b=call(clock,{take:old}),c=call(clock,{take:port?fresh:old});
    const d=call(clock,{time:1/60});
    if(port)assert.equal(sessions-before,1);
    const e=call({...clock,tick:0},{},{checkpoint:a.checkpoint});
    const f=call(clock,{},{commands:input.commands.slice()});
    const g=call(clock,{},{config:{...input.config}});
    if(port)assert.equal(sessions-before,4);
    return [a,b,c,d,e,f,g];
  });
  compare(key,make=>make()({...input,clock:{bad:true}},{}),true);
  compare(key,make=>make()({...input,clock:{}},{take:{}}),true);
}
const rows=[355,5,90,42,null,3,60].map((value,i)=>({at:{numerator:i,denominator:60},value,cut:i===2,detail:{i}}));
const telemetry='audio.soundMeasurements';
const track=compare(telemetry,fn=>fn({rows,options:{unit:'degrees',rate:true,wrap:360}})).value;
for(const project of ['magnitude',1,[1,2,-3],'scalar']){
  const vectors=rows.map((row,i)=>({...row,'a/b':{x:i?new Float32Array([1,i,3]):[NaN,2,3]}}));
  compare(telemetry,fn=>fn({rows:vectors,options:{unit:'u',project,path:'/a~1b/x'}}));
}
for(const options of [{unit:''},{unit:'m',project:[0,0]},{unit:'m',path:'/constructor'},{unit:'m',wrap:5}])
  compare(telemetry,fn=>fn({rows,options}),true);
compare(telemetry,fn=>fn({rows:rows.slice().reverse(),options:{unit:'u'}}),true);
const plan={format:'ink-studio/motion-sound-plan',version:1,id:'motion',sampleRate:8000,
  lanes:{volume:{source:'meter',input:[0,1000],output:[1,0],attack:.01,release:.03,unit:'volume',fallback:.25}}};
const controls=compare('audio.motionControls',fn=>{
  const out=fn({plan,measurements:{meter:track}});
  assert.equal(out.lanes,out.value.lanes);
  assert.equal(out.report,out.value.report);
  return out.value;
});
compare('audio.motionControls',fn=>fn({plan,measurements:{meter:{...track,points:[]}}}),true);
for(const options of [{},{sample:0},{at:.04}])for(const take of [null,old,fresh])
  compare('audio.sampleMotionControls',(fn,port)=>{
    const out=fn({source:controls,options},{time:.01,take:port||!take?take:old});
    assert.equal(out.values,out.value.values);
    return out;
  });
compare('audio.sampleMotionControls',fn=>fn({source:controls,options:{}},{take:{}}),true);
const rig={format:'ink-studio/sensor-rig',version:1,id:'meter',revision:1,sensors:{
  mic:{kind:'microphone',source:{kind:'wave',probe:'left'}},
  tap:{kind:'pressure-tap',source:{kind:'wave',probe:'left'},responseTime:.001}}};
const trace={format:original.KIT.world.waveNetworks.traceFormat,version:1,start:0,end:6,
  info:{sampleRate:48000},pressure:{left:new Float64Array([0,-1,2,.5,-.1,0])}};
const wave='sim.wave-sensors';
const first=compare(wave,fn=>{
  const out=fn({rig,trace,checkpoint:{}});
  assert.equal(out.value.checkpoint,out.checkpoint);
  return out;
});
compare(wave,fn=>fn({rig,trace:{...trace,start:6,end:12},checkpoint:first.checkpoint}));
compare(wave,fn=>fn({rig,trace,checkpoint:first.checkpoint}),true);
compare(wave,fn=>fn({rig,trace:{...trace,pressure:{}},checkpoint:{}}),true);
compare(wave,fn=>fn({rig,trace:{...trace,pressure:{left:[0,NaN,1,2,3,4]}},checkpoint:{}}),true);
const passes={w:3,h:2,coverage:[1,0,.5,1,1,1],depth:[1,2,3,Infinity,2,1],
  motion:new Float32Array([3,4,-1,2,4,5,0,6,7,2,0,0]),motionValid:[1,1,0,1,1,1],
  normal:[1,2,3,1,-2,0,0,0,0,1,2,1,0,0,0,1,-3,0],partId:[1,2,1,1,2,1],parts:[null,{part:'a'},{part:'b'}]};
const render='audio.measureRender';
for(const reduce of ['mean','min','max','fraction','peak','rms']){
  for(const opts of [{channel:'depth'},{channel:'motion',perSecond:true,part:'a'},{channel:'normal',project:[1,2,3]},
    {channel:'normal',project:1,part:2},{channel:'coverage',region:[1,0,2,2]},{channel:'motion',project:'scalar'}]){
    const options={reduce,...opts,weight:'coverage'};
    compare(render,(fn,port)=>fn({frame:{passes},options,timing:{interval:.125,cut:false}},{take:port?fresh:old}));
  }
}
for(const timing of [{},{cut:true},{at:.5,interval:1}])
  compare(render,fn=>fn({frame:{passes},options:{channel:'motion',perSecond:true},timing},{time:0}));
for(const options of [{},{channel:'normal',region:[1,0,3,2]},{channel:'motion',material:1},{channel:'position'},
  {channel:'depth',project:[0,0]},{channel:'normal',weight:'mask'}])
  compare(render,fn=>fn({frame:{passes},options,timing:{}},{time:0}),true);
const controller={format:'ink-studio/controller',version:1,id:'pilot',revision:1,mode:'follow',settings:{timeConstant:.2}};
const replay={controller,samples:[0,1,2,1].map(target=>({target})),options:{dt:.1},checkpoint:{}};
const snapshot=compare('sim.controller',fn=>{
  const out=fn(replay);
  assert.equal(out.checkpoint,out.value.checkpoint);
  return out;
});
compare('sim.controller',fn=>fn({...replay,checkpoint:snapshot.checkpoint,options:{},samples:[{dt:.2,target:-2}]}));
for(const patch of [{options:{unknown:1}},{samples:[]},{options:{dt:NaN}},{samples:[{bad:1}]}])
  compare('sim.controller',fn=>fn({...replay,...patch}),true);
const score={format:'ink-studio/gesture-score',version:1,id:'score',revision:1,rate:60,
  channels:{x:{type:'number',base:0,limits:{maxSpeed:2}}},gestures:[{id:'g',channel:'x',start:0,end:1,target:2}]};
const gesture='sim.gesture-score',request={score,options:{},checkpoint:{}};
const playback=compare(gesture,(make,port)=>{
  const play=make();
  return [play(request,{time:.1}),play(request,{take:old}),play(request,{take:port?fresh:old}),
    play({...request,options:{tick:3}},{}),play({...request,score:{...score}},{time:.2})];
});
compare(gesture,make=>make()({...request,checkpoint:playback[0].checkpoint},{time:0}),true);
compare(gesture,make=>make()({...request,options:{tick:'late'}},{}),true);
compare(gesture,make=>make()(request,{take:{}}),true);
const frame=(tick,events=[])=>({format:'ink-studio/world-graph-frame',version:1,
  world:'a',branch:'main',tick,seed:4,dt:.1,eventFrom:events.length?tick:tick+1,events,samples:{}});
const publisher=original.KIT.world.liveSnapshots.create({stream:'s'});
const start=publisher.publish(frame(2)),join=publisher.pull();
const next=publisher.publish(frame(3,[{world:'a',branch:'main',id:'3.2',tick:3,version:1,kind:'hit',system:'game',payload:{x:2}}]));
const update=publisher.pull(start),idle=publisher.pull(next);
compare('sim.liveWorld',make=>{
  const apply=make(),missing=apply({packet:null}),a=apply({packet:join}),waiting=apply({packet:null});
  assert.equal(a.value,waiting.value);
  const b=apply({packet:update}),c=apply({packet:update});
  assert.notEqual(b.value,c.value);
  assert.equal(c.value.events.length,0);
  assert(Object.isFrozen(c.value));
  const d=apply({packet:idle});
  assert.equal(d.value,c.value);
  apply.clear();
  return [missing,a,waiting,b,c,d,apply({packet:null}),apply({packet:update})];
});
compare('sim.liveWorld',make=>make()({packet:{}}),true);
assert.equal(api.size,17);
for(const name of ['Elements','Transfer','Remap','Table','Mesh'])
  assert.equal(invoked.get('graph_attribute'+name),1,'cached attribute plan '+name);
assert.deepEqual(used,new Set(api.keys()));
report();
