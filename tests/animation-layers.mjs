import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as E} from '../build/animation/events.mjs';
import {functions as L} from '../build/animation/layers.mjs';
import {functions as P} from '../build/animation/pose.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {motionLayers} from '../web/animation-layers.mjs';
import {poses} from '../web/animation-pose.mjs';
import {timing} from '../web/animation-timing.mjs';
import {functions as TC} from '../build/animation/timecode.mjs';
import {functions as graph} from '../build/portgraph/timeline.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {installTimeline} from '../web/portgraph-timeline.mjs';

const {near,vec,random,report}=suite('Motion layers, masked overrides, clocks, rotation unwrapping and curves');
const A=original.KIT.anim,B=timing(T,D);
const procedural={...original.KIT.procedural,takeTime:timecode(TC),animationGraph:{}};
const load=path=>{
  if(path==='KIT.anim.motionLayers.mix')return B.motionLayers.mix;
  if(path==='KIT.procedural')return procedural;
  if(path.startsWith('KIT.procedural.takeTime.'))return procedural.takeTime[path.split('.').at(-1)];
  return path.split('.').reduce((o,k)=>o[k],original);
};
installTimeline({ink:name=>{assert.equal(name,'portgraph_timeline');return graph;},load,provide(path,fn,options){
  if(path==='KIT.procedural.animationGraph.compileClock'){
    assert.ok(!options.partial);
    procedural.animationGraph.compileClock=fn;
  }
}});
Object.assign(B,poses(P,T,B,load));
B.motionLayers=motionLayers(L,E,B,load);
const left=A.motionLayers,right=B.motionLayers;
const rotation=()=>original.KIT.deform.euler(vec(3,180));
for(let i=0;i<80;i++){
  const pose={head:{rot:vec(3,540),scale:i%3?vec():random(),show:1,pos:vec()},
    base:{turn:rotation(),pos:vec()},untouched:{stretch:2}};
  const values={head:{rot:vec(3,360),show:0,pos:vec(),scale:i%2?vec():random()},
    base:{turn:rotation(),scale:vec(),rot:i%2?vec(3,360):undefined},extra:{pos:vec()},ignore:{stretch:3}};
  const layer={values,parts:i%4?undefined:['base','head','missing']};
  for(const w of [0,.2,.5,.7,.99,1]){
    const a=structuredClone(pose),b=structuredClone(pose);
    near(left.mix(a,layer,.5,w,1),right.mix(b,layer,.5,w,1),'return');
    near(a,b,'override',2e-9);
    if(w===1)assert.notEqual(b.head.rot,values.head.rot);
  }
}
for(const value of [{pos:[1,1]},{rot:[0,1,NaN]},{turn:[0,1]},{scale:'wide'},{show:false}]){
  assert.throws(()=>right.mix({},{values:{invalid:value}},0,.75,1),TypeError);
}
assert.throws(()=>right.mix({},{values:{a:{turn:[1,0,0,0,-1,0,0,0,1]}}},0,.4,1),RangeError);
const clip=A.clip({id:'walk',dur:2,loop:true,tracks:{
  'head.rot':[[0,[0,10,-.5]],[.4,[-30,32,6]],[2,[0,10,-.5]]],
  'tail.pos':[[0,[.1,0,0]],[.5,[0,1,0],'linear'],[2,[.1,0,0]]]
}});
const spec={duration:2.5,sources:{walk:clip},parts:['head','tail'],layers:[
  {id:'eyes',clip:'walk',parts:['head','head'],in:.2,out:1.2,start:.3,end:2,
    weight:[[1,.4],[.3,.3,'bezier',[.1,.3,.55,.8]],[2,1]]},
  {id:'body',clip:'walk',speed:1.5,loop:true,weight:.2},
  {id:'fine',clip:'walk',weight:.1,start:.5,end:2,clock:{phase:{numerator:1,denominator:30},cues:[
    {time:.75,rate:0},{time:{numerator:1001,denominator:1000},rate:1.125},{time:1.5,seek:'parent'}
  ]}}
]};
const runs=model=>{
  const source=model.create(spec),edited=source.edit('body',{enabled:false});
  return [source,edited,edited.arrange(['fine','body','eyes'])];
};
const old=runs(left),now=runs(right);
for(const [i,b] of now.entries()){
  const a=old[i];
  near(a.layers,b.layers,'metadata');
  assert.ok(Object.isFrozen(b.layers)&&Object.isFrozen(b.native));
  for(const time of [-1,0,.25,.3,.5,.75,1,1.24,1.5,1.9,2,2.5,4]){
    near(a.at(time),b.at(time),'layer timeline');
    near(a.at(time,{enabled:false}),b.at(time,{enabled:false}),'muted');
    const pose={head:{rot:vec(3,300)},tail:{show:1}};
    const actual=structuredClone(pose);
    assert.equal(b.apply(actual,time),actual);
    near(a.apply(pose,time),actual,'layer application',2e-9);
  }
}
assert.throws(()=>now[0].at(NaN),TypeError);
assert.throws(()=>now[0].edit('ghost',{}),RangeError);
assert.throws(()=>now[0].arrange(['body']),RangeError);
for(const patch of [{speed:0},{start:-1},{end:0},{in:3},{out:Infinity},{parts:['missing']},
  {weight:1.2},{weight:[[0,.5],[0,1]]},{clock:{offset:1}},{loop:'false'}]){
  assert.throws(()=>old[0].edit('body',patch));
  assert.throws(()=>now[0].edit('body',patch));
}
report();
