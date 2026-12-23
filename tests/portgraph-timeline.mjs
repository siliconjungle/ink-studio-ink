import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/timeline.mjs';
import {installTimeline} from '../web/portgraph-timeline.mjs';
const {near,report}=suite('portgraph-timeline');
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
const linkedTime=timecode(T,path=>get(path));
const linkedFrame=frame=>linkedTime.create({fps:frame.fps}).at(frame.frame);
const load=path=>path==='KIT.procedural.takeTime'?linkedTime:
  path.startsWith('KIT.procedural.takeTime.')?linkedTime[path.split('.').at(-1)]:get(path);
const paths=new Map(),used=new Set();
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const P=original.KIT.procedural;
let aliases=0,partials=0;
installTimeline({ink:name=>{assert.equal(name,'portgraph_timeline');return I;},original:get,load,
  provide(path,fn,{partial}){
    const id=path.split('.').at(-2).startsWith('anim%2E')?'op.'+path.split('.').at(-2).slice(7):path.split('.').at(-1);
    if(id.startsWith('op.')){
      const op='anim.'+id.slice(3);
      const owner=id==='op.visualSample'?P.visualResampling:P.animationGraph;
      assert.equal(P.graph.operations[op],owner.operations[op]);
      aliases++;
    }
    assert.equal(partial,false,path);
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
const clip=P.visualResampling.create({fps:ratio(24000,1001),startFrame:85,region:7,crop:[1,0,2,2]});
const plane=(channels,x)=>({width:3,height:2,channels,data:Array.from({length:6*channels},(_,i)=>i+x)});
for(let i=0;i<3;i++){
  const labels={...plane(1,0),data:[7,7,0,7,7,7]};
  clip.append(plane(4,5+i),{labels,...(i&&{data:{...plane(2,-i),colorSpace:'srgb-linear'},
    depth:plane(1,.2),motion:plane(2,5),depthValid:plane(1,0),motionValid:plane(1,-3)})});
}
const source=clip.snapshot();
const samples=compare('op.visualSample',fn=>{
  const run=fn();
  const rows=times.map(time=>run({source,options:{mode:'pingpong'}},{time}));
  rows[0].value.data.fill(42);
  return [...rows,run({source,options:{}},{time:0}),run({source,options:{}},{time:.5,take})];
});
assert.equal(samples.at(-1).info.sourceFrame,87);
for(const bad of [{},{...source,fps:0},{...source,frames:[{}]},{...source,frames:[{depth:'abc'}]}])
  compare('op.visualSample',fn=>fn()({source:bad,options:{}},{time:0}));
const [before,after]=paths.get('op.visualSample');
assert.deepEqual(before()({source,options:{}},{time:0,take}),after()({source,options:{}},{time:0,take:linked}));
const precise={numerator:'1',denominator:'1'+'0'.repeat(60)};
const complex={cues:[{time:precise,rate:.25},{time:0,seek:precise},{time:2,seek:'parent'}],mode:'pingpong'};
compare('compileClock',fn=>{
  const schedule=fn(complex);
  return [schedule.sample(precise),schedule.sample(0),schedule.sample(.25),schedule.sample(1e-61)];
});
for(const fps of [24,ratio(30000,1001)]){
  const legacy=P.takeTime.create({fps}),current=linkedTime.create({fps});
  const old=paths.get('op.clock')[0](),ink=paths.get('op.clock')[1]();
  for(const frame of [0,1,8,800]){
    const options={mode:'loop',cues,range:[0,2]};
    assert.deepEqual(ink({options},{time:0,take:current.at(frame)}),old({options},{time:0,take:legacy.at(frame)}));
  }
}
for(const matrix of [identity,rotated,identity.slice(1),identity.map(n=>-n),
  new Float32Array(identity),new Array(9),[...identity.slice(0,8),Infinity],null])
  compare('orientation',fn=>fn(matrix));
compare('create',fn=>{
  const empty=fn({x:'number'});
  assert.throws(()=>empty.sample(NaN),/Sample time must be finite/);
  return [empty.duration,empty.keys,empty.sample(1)];
});
compare('create',fn=>{
  const ease=[.3,1,.6,.9],v=base.v.slice();
  const track=fn(channels,[{time:1,value:end},{time:0,value:{...base,v},ease}]);
  const key=track.keys[0];
  for(const value of [track,track.keys,key,key.value,key.value.v,key.ease])assert(Object.isFrozen(value));
  v[0]=123;
  ease[0]=.5;
  assert.notEqual(track.sample(0).m,key.value.m);
  assert.notEqual(track.sample(0).v,track.sample(0).v);
  return [track.duration,track.keys,times.map(t=>track.sample(t))];
});
for(const args of [[{}],[null],[channels,null],[channels,[{time:0,value:base},{time:0,value:end}]]])
  compare('create',fn=>fn(...args));
compare('create',fn=>{
  const track=fn({q:'quaternion'},[{time:0,value:{q:new Float32Array([0,0,0,3])}}]);
  return [track.keys,track.sample(1)];
});
compare('create',fn=>fn({q:'quaternion'},[{time:0,value:{q:[1e308,1e308,1e308,1e308]}}]));
compare('create',fn=>fn({x:'number',v:'vector'},[
  {time:0,value:{x:-1e308,v:[-1e308]},ease:[.5,16,.5,16]},
  {time:1,value:{x:1e308,v:[1e308]}}
]).sample(.5));
const long=Array.from({length:16388},(_,i)=>({time:16388-i,value:{x:i}}));
compare('create',fn=>{
  const track=fn({x:'number'},long);
  return [track.duration,track.sample(16387.25),track.sample(2.2)];
});
assert.equal(paths.size,20);
assert.equal(aliases,9);
assert.equal(partials,0);
assert.deepEqual(used,new Set(paths.keys()));
report();
