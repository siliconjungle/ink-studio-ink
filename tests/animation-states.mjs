import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {stateGraph} from '../web/animation-states.mjs';
import {functions as I} from '../build/animation/states.mjs';
import {functions as E} from '../build/animation/events.mjs';
import {functions as graph} from '../build/portgraph/timeline.mjs';
import {installTimeline} from '../web/portgraph-timeline.mjs';

const {near,report,number}=suite('State graph guards, interrupted fades, channel modes and cue boundaries');
const paths=new Map(),load=key=>{
  if(paths.has(key))return paths.get(key);
  assert.ok(['KIT.procedural.data.freeze','KIT.procedural.data.clone'].includes(key),key);
  return key.split('.').reduce((v,k)=>v[k],original);
};
installTimeline({ink:name=>{assert.equal(name,'portgraph_timeline');return graph;},load,provide(name,fn,options){
  if(name.startsWith('KIT.anim.keyframeTrack.')){assert.ok(!options.partial);paths.set(name,fn);}
}});
const A=original.KIT.anim.stateGraph.create,B=stateGraph(I,E,load);
const schema={size:'positive',yaw:'radians',x:'number',pos:'vector',turn:'quaternion',frame:'orientation'};
const value=(d,scale=1)=>({size:(1+d)*scale,yaw:d>0?-2.87:2.94,x:d*3,pos:[d,2-d,-d],
  turn:[0,Math.sin(d),0,Math.cos(d)],frame:[Math.cos(d),0,-Math.sin(d),0,1,0,Math.sin(d),0,Math.cos(d)]});
const action=scale=>({loop:true,schema,keys:[{time:0,value:value(0,scale)},{time:1,value:value(.5,scale)},
  {time:.25,value:value(1,scale),ease:[.1,.6,.81,1]}],
  cues:[{time:1,name:'last'},{time:0,name:'first',side:'left'},{time:.5,name:'a'},{time:.5,name:'b'}]});
const spec={input:{speed:0,air:false},triggers:['hop','land',''],initial:'idle',
  states:{idle:action(.2),run:action(3),air:{schema:{size:'positive',yaw:'radians',pos:'vector',new:'number'},
    keys:[{time:0,value:{size:1.2,yaw:3.1,pos:[1,2],new:4}}],cues:[{time:0,name:'lift'}]}},
  transitions:[
    {from:'*',to:'air',trigger:'hop',blend:.5,when:[{property:'air',value:true}]},
    {from:'air',to:'idle',trigger:'land',blend:.14,when:[{property:'air',value:true,op:'ne'}]},
    {from:'idle',to:'run',after:.25,blend:.8,when:[{property:'speed',op:'gt',value:.2},{property:'speed',op:'lte',value:1}]},
    {from:'run',to:'idle',blend:.4,when:[{property:'speed',op:'lt',value:.1},{property:'speed',op:'gte',value:-2}]},
    {from:'*',to:'idle',trigger:'',blend:0}
  ]};
const left=A(spec),right=B(spec);
assert.ok(Object.isFrozen(right)&&Object.isFrozen(right.spec.states.run.keys[0].value.pos));
assert.ok(!Object.isFrozen(spec.states.run.keys[0].value.pos));
near(left.spec,right.spec,'detached spec');
const a=left.instantiate(),b=right.instantiate();
const trigger=name=>{a.trigger(name);b.trigger(name);};
function tick(time,changes){
  near(a.advance(time,changes),b.advance(time,changes),'advance '+time);
  assert.equal(b.state,a.state);
}
for(const t of [0,0,.5,1,2.25,2.5,3])tick(t);
tick(3,{speed:.3});
tick(3.1);
trigger('hop');
tick(3.2,{air:true});
trigger('land');
tick(3.2,{air:false});
tick(3.3);
for(let i=0;i<220;i++){
  if(i%5===0)trigger('hop');
  if(i%7===0)trigger('land');
  if(i%13===0)trigger('');
  tick(4+i/12,{air:number()>0,speed:number(1.3)});
}
const byNumber={initial:0,states:{0:action(2),1:action(1)},transitions:[{from:0,to:1},{from:1,to:0,blend:.1}]};
const c=A(byNumber).instantiate(),d=B(byNumber).instantiate();
for(const t of [0,.02,.18,.19])near(c.advance(t),d.advance(t),'numeric states');
const e=left.instantiate(),f=right.instantiate();
for(const invoke of [o=>o.trigger('missing'),o=>o.advance(-1),o=>o.advance(0,[]),o=>o.advance(NaN),
  o=>o.advance(.1,{speed:Infinity}),o=>o.advance(.1,{missing:1}),o=>o.advance(.1,{air:1}),o=>o.advance(10001)]){
  let rejected;
  try{invoke(e);}catch(error){rejected=error;}
  assert.ok(rejected);
  assert.throws(()=>invoke(f),{name:rejected.name,message:rejected.message});
}
near(e.advance(0),f.advance(0),'failed step leaves cue cursor unchanged');
for(const update of [
  {input:{speed:'slow'}},{initial:'none'},{states:{idle:{}}},{states:{idle:{...action(1),cues:[{time:2,name:'x'}]}}},
  {transitions:[{from:'idle',to:'run',trigger:'bad'}]},
  {transitions:[{from:'idle',to:'run',when:[{property:'air',op:'eq',value:0}]}]}
]){
  const bad={...spec,...update};
  let rejected;
  try{A(bad);}catch(error){rejected=error;}
  assert.ok(rejected);
  assert.throws(()=>B(bad),{name:rejected.name,message:rejected.message});
}
report();
