import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/timeline.mjs';
import {installTimeline} from '../web/portgraph-timeline.mjs';
const {near,report}=suite('portgraph-timeline');
// A second registry issues structurally identical frames with distinct identities.
// Only the linked requireFrame can recognize these, as with Ink-created takes.
const issued=new WeakMap();
function linkedFrame(frame){
  const copy=Object.freeze({...frame});
  issued.set(copy,frame);
  return copy;
}
const load=path=>path==='KIT.procedural.takeTime.requireFrame'?
  frame=>get(path)(issued.get(frame)??frame):get(path);
const paths=new Map(),used=new Set();
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const P=original.KIT.procedural;
let aliases=0,partials=0;
installTimeline({ink:name=>{assert.equal(name,'portgraph_timeline');return I;},original:get,load,
  provide(path,fn,{partial}){
    const id=path.split('.').at(-2).startsWith('anim%2E')?'op.'+path.split('.').at(-2).slice(7):path.split('.').at(-1);
    if(id.startsWith('op.')){
      const op='anim.'+id.slice(3);
      assert.equal(P.graph.operations[op],P.animationGraph.operations[op]);
      aliases++;
    }
    assert.equal(partial,['clock','compileClock','stagger','frameIndex','op.clock','op.stagger','op.retime','op.frame','op.cueTrack'].includes(id),path);
    partials+=Number(partial);
    assert(!paths.has(id)&&typeof get(path)==='function',id);
    paths.set(id,[get(path),fn]);
  }});
function compare(id,invoke){
  const [before,after]=paths.get(id);
  let expected;
  try{expected=invoke(before);}
  catch(e){assert.throws(()=>invoke(after),{name:e.name,message:e.message},id);return;}
  const actual=invoke(after);
  assert.deepStrictEqual(actual,expected,id);
  near(expected,actual,id);
  used.add(id);
  return actual;
}
const take=P.takeTime.create({fps:24}).at(11),times=[-2,0,.2,.45,.5,1,1.5,2,3.6,5,23.8];
const ratio=(numerator,denominator)=>({numerator,denominator});
const cues=[{time:2,seek:'parent'},{time:.2,rate:0},{time:.5,rate:1.5,seek:ratio(-1,3)}];
const linked=linkedFrame(take);
assert.deepStrictEqual(paths.get('compileClock')[1]({phase:.1}).forTake(linked),
  P.animationGraph.compileClock({phase:.1}).forTake(take));
for(const mode of ['loop','pingpong','hold'])for(const reverse of [true,false])
  for(const extra of [{},{phase:-.1},{cues}]){
    const options={...extra,mode,reverse,range:[-2,1],delay:.1,rate:1.25};
    compare('clock',fn=>times.map(time=>fn(time,options)));
    compare('compileClock',fn=>{
      const clock=fn(options);
      assert(Object.isFrozen(clock));
      return [...times.map(t=>clock.sample(t)),clock.sample(ratio(3,7)),clock.forTake(take)];
    });
    compare('op.clock',fn=>{
      const run=fn();
      return times.map(time=>run({options},{time,take}));
    });
    compare('stagger',fn=>fn(1.6,{...options,count:6,interval:.25,reverseOrder:true}));
    compare('op.stagger',fn=>fn({count:5,options},{time:.2,take}));
    for(const fps of [12,ratio(30000,1001)]){
      const opts={...options,fps,first:1,end:5};
      compare('frameIndex',fn=>times.map(t=>fn(6,t,opts)));
      compare('op.frame',fn=>fn({frames:times,options:opts},{time:.2,take}));
    }
  }
for(const options of [{mode:'bad'},{rate:-1},{range:[1,0]},{cues:[cues[0],cues[0]]},{cues:[{}]},{phase:Infinity}]){
  compare('clock',fn=>fn(0,options));
  compare('compileClock',fn=>fn(options));
  compare('op.clock',fn=>fn()({options},{time:1}));
}
compare('stagger',fn=>fn(1,{count:-2}));
compare('op.stagger',fn=>fn({count:5000,options:{cues:Array(8).fill({})}},{time:1}));
compare('frameIndex',fn=>fn(6,0,{fps:0}));
compare('op.frame',fn=>fn({frames:[],options:{}},{time:1}));
compare('op.retime',fn=>fn({group:'x'},{}));
compare('op.retime',fn=>{
  let cleared=0,previous;
  const group={inputs:{x:'number'},outputs:{y:'number'},system:true,instantiate(){
    const evaluate=({x},ctx,w)=>{
      const same=previous===ctx.sequence;
      previous=ctx.sequence;
      return [same,x,ctx.time,ctx.functionExecution?.system.time,Object.isFrozen(ctx.functionExecution.system),ctx.extra,w];
    };
    return Object.assign(evaluate,{clear(){cleared++;},inspect(){return cleared;}});
  }};
  const spec=fn({group:'x'},{x:group}),run=spec.instantiate(),timing={cues,mode:'loop'};
  const sequence={},ctx={sequence,functionExecution:{system:{}},extra:7};
  const rows=times.map(time=>run({timing,x:4},{...ctx,time},1));
  run.clear();
  return [spec.inputs,spec.outputs,rows,run.inspect(),run({timing,x:3},{...ctx,take,time:3},2)];
});
const identity=[1,0,0,0,1,0,0,0,1],rotated=[0,-1,0,1,0,0,0,0,1];
const channels={x:'number',v:'vector',r:'radians',p:'positive',q:'quaternion',m:'orientation'};
const base={x:0,v:[3,-1],r:-3,p:1,q:[0,0,0,1],m:identity};
const end={x:5,v:[1,4],r:3,p:7,q:[0,0,-1,-2],m:rotated};
for(const angle of [0,1e-7,.753,Math.PI,Math.PI-1e-4]){
  const axis=original.KIT.V.norm([.3,.5,-.9]);
  const other={...end,m:original.KIT.M.rot(axis,angle),q:[1e-5,0,0,-1]};
  const trackKeys=[{time:0,value:base,ease:'linear'},{time:1,value:other}];
  compare('track',fn=>{
    const lane=fn(channels,trackKeys);
    return times.map(time=>lane.sample(time));
  });
}
for(const ease of ['smooth','linear','step','step-start','in-sine','out-sine','in-out-sine',[1,2,0,-1],[.1,.2,.7,.3]]){
  const keys=[{time:2,value:end},{time:0,value:base,ease}];
  compare('track',fn=>{
    const track=fn(channels,keys);
    assert(Object.isFrozen(track)&&Object.isFrozen(track.keys[0].value.v));
    return [track.keys,track.duration,times.map(t=>track.sample(t))];
  });
  compare('op.keyframes',fn=>{
    const run=fn();
    return times.map(time=>run({channels,keys,options:{}},{time}));
  });
  if(typeof ease==='string'){
    const inputs={duration:2,cues:{middle:1},keys:[{at:0,value:1,ease},{cue:'middle',offset:.5,value:4}]};
    compare('cueTrack',fn=>{
      const track=fn(inputs);
      return [track.keys,times.map(t=>track.sample(t))];
    });
    compare('op.cueTrack',fn=>{
      const run=fn();
      return times.map(time=>run({...inputs,cues:{middle:time<=.5?1:1.2}},{time}));
    });
  }
}
for(const value of [{...base,m:Array(9).fill(0)},{...base,q:[0,0,0,0]},{...base,p:0},{...base,v:[]},{}]){
  const keys=[{time:0,value}];
  compare('track',fn=>fn(channels,keys));
  compare('op.keyframes',fn=>fn()({keys,channels,options:{}},{time:1}));
}
for(const keys of [[],[{cue:'unknown',value:0}],[{at:1,value:1},{at:1,value:2}]]){
  const inputs={keys,cues:{},duration:2};
  compare('cueTrack',fn=>fn(inputs));
  compare('op.cueTrack',fn=>fn()(inputs,{time:1}));
}
const rows=[{id:'a',position:new Float32Array([1,2,3]),rotation:rotated,scale:[1,2,3],extra:42},{id:'b'}];
for(const source of [rows,[],[...rows,rows[0]],[{id:'x',scale:-1}]]){
  compare('captureTransforms',fn=>fn(source));
  compare('op.captureTransforms',fn=>fn({source}));
}
for(const row of [...rows,{scale:4},{rotation:[0]}])compare('instanceMatrix',fn=>fn(row));
for(const edits of [[],[{id:'b',from:'a'},{id:'a',from:'b'}],
  [{id:'a',snapshot:'old',channels:['scale']},{id:'a',from:'b',channels:['rotation']}],
  [{id:'a',snapshot:'missing'}],[{id:'a',from:'x'}],[{id:'a',from:'b'},{id:'a',from:'b'}]]){
  const snapshots={old:[{id:'a',scale:8}]};
  for(const missing of ['skip','error']){
    compare('staleTransforms',fn=>fn(rows,edits,{snapshots,missing}));
    compare('op.staleTransforms',fn=>fn({source:rows,edits,snapshots,options:{missing}}));
  }
}
assert.equal(paths.size,17);
assert.equal(aliases,8);
assert.equal(partials,9);
assert.deepEqual(used,new Set(paths.keys()));
report();
