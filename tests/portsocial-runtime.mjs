import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/runtime.mjs';
import {runtimeServices} from '../web/portsocial-runtime.mjs';

const W=original.KIT.world,api=runtimeServices(I,original.KIT),s=suite('world recordings and divergence');
const seen=new Set();
function run(fn,...args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message,e.runMismatch]};}
}
function same(a,b,label){
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
}
function test(group){
  return (key,...args)=>{
    const label=group+'.'+key;
    const a=run(W[group][key],...args),b=run(api[group][key],...args);
    same(a,b,label);seen.add(label);
    return b.value;
  };
}
const rr=test('runRecords'),rt=test('runtime'),dbg=test('stepDebug'),q=test('query');
const world={id:'audit',dt:.125,seed:7};
const source=W.runtime.create(world,{recordRun:true,traceSteps:4});
source.advance(3);
const log=source.recording(),{origin,end,evidence}=log;
for(const [left,right] of [[1,2],[null,false],[[],[1]],[[1,2,3,4],[1,2,3,6]],
  [{k:1,x:[0,1,2,3]},{x:[1,1,3,3],z:true}],
  [{a:{p:3},b:{n:1},x:[1,2,3,4]},{a:{p:4},c:{q:4},x:[1,2,3,4]}],
  [origin,end],[end,structuredClone(end)]]){
  for(const limit of [-1,0,1,2,48,Infinity])q('keyedChanges',left,right,{limit});
}
for(let n=1;n<24;n++){
  const left=Array.from({length:n},(_,i)=>({a:i,b:[i,i+1]}));
  const right=structuredClone(left);
  for(let i=0;i<n;i++)if(s.random()<.28)right[i].b[1]++;
  q('keyedChanges',{left},{left:right});
}
assert.deepEqual(rt('diff',end,end).edits,[]);
rt('diff',origin,end);rt('diff',null,end);
const changed={...end,states:{demo:{a:1,b:2,c:[1,2,3]}},manual:{'demo/x':2}};
rt('diff',end,changed);
for(const pair of [[end,end],[end,structuredClone(end)],[origin,end],[changed,end],[end,null],[end,{...end,world:{}}]])rt('checkpointsEqual',...pair);
const typed={...log,commands:[{tick:1},{tick:2},{tick:4}],evidence:{...evidence,submissions:[{tick:0,count:2},{tick:3,count:1}]}};
for(const recording of [log,typed,{...typed,evidence:undefined},null,{}, {...log,version:4},
  {...log,end:{...end,tick:10000001}},{...log,evidence:{}},{...log,evidence:{...evidence,actions:[{tick:9}]}}]){
  const result=rr('playback',recording);
  if(result)same([...W.runRecords.playback(recording)],[...result],'command batches');
}
assert.equal(api.runRecords.playback(log),api.runRecords.playback(log));
for(const submissions of [[],[null],[{tick:0,count:1}],[{tick:0,count:-1}],[{tick:2,count:2}],
  [{tick:0,count:3.5}],[{tick:0,count:4}],[{tick:0,count:1},{tick:0,count:2}],[{tick:0,count:2},{tick:4,count:1}]]){
  rr('playback',{...typed,evidence:{...typed.evidence,submissions}});
}
for(const patch of [{},{scene:{...evidence.scene,id:'x'}},{scene:{...evidence.scene,revisions:[]}},
  {actions:[{tick:2}]},{observations:[{tick:1,observation:'weather'}]},
  {timing:{...evidence.timing,dt:7}},{actions:[{tick:1}],observations:[{tick:1}]}]){
  const mismatch=rr('difference',evidence,{...evidence,...patch});
  if(mismatch)rr('mismatch',mismatch);
}
const samples=Array.from({length:290},(_,i)=>({tick:i,value:{id:i,path:[i,1],enabled:false}}));
const runWith=observations=>({...evidence,observations});
for(const i of [0,1,127,128,129,257,289]){
  for(const value of [null,{},[],{enabled:false,path:[i,1],id:i},{id:i,path:{0:i,1:1},enabled:false},
    {id:i,path:[i,1],enabled:undefined},{id:i,path:[i,1],other:false}]){
    const copy=samples.slice();
    copy[i]={tick:i,value};
    rr('difference',runWith(samples),runWith(copy));
  }
}
for(const v of [null,undefined,NaN,1,'3',-1,Infinity]){
  const row={tick:v,time:1,observation:'field',status:'ok'};
  rr('playback',{...log,evidence:{...evidence,observations:[row]}});
  rr('playback',{...log,evidence:{...evidence,observations:[{...row,tick:0,time:v}]}});
}
rr('difference',null,{});rr('mismatch',{kind:'checkpoint',tick:1});
function record(service){
  const capture=service.capture(true,origin,undefined,()=>null);
  capture.submit(0,1);capture.submit(0,3);capture.submit(2,0);capture.submit(2,4);
  const docs=[];
  for(let tick=1;tick<=3;tick++){
    const sample={...origin,tick,world:tick===3?{...origin.world,seed:40}:origin.world};
    const batch=capture.prepare(sample,()=>null,tick===2?[{action:'x'}]:[],[['x',.25],['x',.5],['y',.5]]);
    capture.publish(batch);docs.push(capture.document(sample));
  }
  return docs;
}
same(record(W.runRecords),record(api.runRecords),'run capture');seen.add('runRecords.capture');
rr('capture',{ticks:[1]},origin);
function observe(service,start){
  const calls=[];
  const query=()=>{calls.push('query');return {field:()=>({units:'seconds'}),
    probe:field=>{calls.push(field);return {status:'ok',value:calls.length};}};};
  const spec={ticks:[4,1,1,0,3],observations:{first:{field:'timer/a'},second:{field:'timer/b',ticks:[1,3]}}};
  const capture=service.capture(spec,{...origin,tick:start},undefined,query);
  for(let tick=start+1;tick<=5;tick++){
    const view={...origin,tick};
    capture.prepare(view,query); // Rejected preparation must not advance the window.
    capture.publish(capture.prepare(view,query));
  }
  return {calls,doc:capture.document({...origin,tick:5})};
}
for(const start of [0,1,2,4,5])same(observe(W.runRecords,start),observe(api.runRecords,start),'observation windows');
const nest=value=>Array.from({length:24}).reduce((child,_,i)=>i%2?[child]:{branch:child},value);
q('keyedChanges',nest({a:1,b:2}),nest({a:3,c:4}));
function trace(service,n){
  const capture=service.capture(n),states=[];
  capture.enter({system:'test'});states.push(capture.attempt());capture.leave();
  capture.enter({system:'reset'});capture.start();states.push(capture.attempt());
  for(let i=0;i<4;i++){
    capture.publish({...origin,tick:i},[],[]);
    states.push(capture.latest(),capture.recording());
  }
  return states;
}
for(const n of [0,1,2,4])same(trace(W.stepDebug,n),trace(api.stepDebug,n),'trace retention');
dbg('capture',4097);dbg('capture',-1);
for(const action of [undefined,{action:'air/step'},{action:'world/patch'},{action:'world/input',args:{port:'valve/a'}},
  {action:'world/transfer',args:{from:'tank/b'}},{action:'bad'},{action:'constructor/input'},{action:'a/b/c'},{action:'world/'},{action:45},
  {action:'world/input'},{action:'world/transfer',args:{from:null}}])dbg('actionSystem',action);
for(const key of ['runtime','stepDebug']){
  const first=test(key);
  for(const [a,b,options] of [[origin,origin],[end,changed,{limit:1}],[origin,end],[log,log],[log,undefined],[log,{...log,version:7}],
    [log,log,{limit:0}],[world,world,{to:2}],[{...world,dt:.25},world,{to:2}],[log,log,{from:3,to:1}]]){
    first('firstDivergence',a,b,options);
  }
}
const step={system:'grid',fraction:.5,substep:1,substeps:2,dt:.1,inputs:{a:1},state:{x:0},outputs:{},events:[]};
function traced(actions,steps){
  const frames=log.trace.frames.map(row=>row.tick!==2?row:{...row,actions,steps});
  return {...log,trace:{...log.trace,frames}};
}
const base=traced([],[step]);
for(const [kind,patch] of [['schedule',{fraction:.1}],['inputs',{inputs:{a:2}}],['state',{state:{x:1}}],
  ['effects',{events:[{kind:'x'}]}],['outputs',{outputs:{y:2}}]]){
  const result=dbg('firstDivergence',base,traced([],[{...step,...patch}]));
  assert.equal(result.first.kind,kind);
}
dbg('firstDivergence',base,traced([{action:'world/transfer',args:{from:'a/x',to:'b/y'}}],[step]));
async function replay(R,key,recording,checkpoint){
  const calls=[];
  try{
    const result=await R[key](recording,{checkpoint,onStart:async run=>{calls.push(['start',run.view().tick]);},
      onTick:async view=>{calls.push(['tick',view.tick]);}});
    return {calls,value:result.checkpoint?.()??result};
  }catch(e){return {calls,error:[e.message,e.runMismatch]};}
}
for(const key of ['openRecording','replay','verify','replayAsync','verifyAsync']){
  for(const recording of [log,{...log,evidence:undefined},{...log,end:changed},
    {...log,evidence:{...evidence,timing:{...evidence.timing,subdivision:92}}},{}]){
    const a=await replay(W.runtime,key,recording),b=await replay(api.runtime,key,recording);
    same(a,b,key);seen.add('runtime.'+key);
    if(recording===log)assert.ok(!b.error);
  }
}
assert.equal((await api.runtime.verifyAsync(log)).status,'verified');
same(await replay(W.runtime,'openRecording',log,changed),await replay(api.runtime,'openRecording',log,changed),'open at checkpoint');
rt('openRecording',log,{checkpoint:{...end,tick:9}});
assert.equal(seen.size,16);
s.report();
