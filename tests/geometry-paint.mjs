import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import studio from '../index.cjs';

const {near,random,number,report}=suite('Chart masks, seam lifts and dirty rectangles');
const A=original.KIT.procedural,B=studio.load().KIT.procedural;
const shapes=[
  {points:[[.98,.1],[.1,.85],[.79,.13],[.08,.98]],width:.3,softness:.05},
  {points:[[1,1],[0,0]],operation:'erase',width:.1,softness:.2},
  {points:[[.6,.5]],width:.18,softness:.1},
  {points:Array.from({length:54},()=>[random(),random()]),width:.1,softness:.04}
];
const variants=[undefined,'legacy',...['open','periodic','flip-v'].flatMap(u=>['open','periodic'].map(v=>({u,v})))];
for(const join of variants){
  const setup=(P,size)=>({size,...(join==='legacy'?{periodic:true}:join?{topology:P.surface.topology(join)}:{})});
  for(const size of [[.15,.2],[7,8],[20,1]]){
    const a=setup(A,size),b=setup(B,size);
    const before=shapes.slice(0,2),after=shapes.slice(0,1).concat(shapes.slice(2));
    const old=A.surfaceMasks.compile(shapes,a),now=B.surfaceMasks.compile(shapes,b);
    assert.ok(Object.isFrozen(now));
    for(const strokes of [[],shapes,after,structuredClone(before)]){
      near(A.surfaceMasks.dirtyBounds(before,strokes,a),B.surfaceMasks.dirtyBounds(before,strokes,b),'regions',0);
    }
    for(const [u,v] of [[0,0],[1,1],[0,.1],[1,.9],[-1,.3],[3.05,.97],[3e9,.5],[-1.45,6],
      ...Array.from({length:240},(_,i)=>[i%3?random():number(2),i%4?random():number(2)])]){
      const base=random();
      near(old.weight(u,v,base),now.weight(u,v,base),'chart coverage',0);
    }
  }
}
const charts=[{key:'north',length:2},{key:'east',length:3},{key:'south',length:.8},{key:'west',length:1}];
const options={charts,height:1.9};
const loop=[
  {width:.15,points:[{chart:'west',uv:[.9,.3]},{chart:'north',uv:[.4,.8]}]},
  {...shapes[2],chart:'north'},
  {...shapes[3],chart:'east'},
  {width:.1,softness:.2,operation:'erase',points:Array.from({length:25},(_,i)=>({chart:charts[i%4].key,uv:[random(),random()]}))}
];
const old=A.surfaceMasks.compileLoop(loop,options),now=B.surfaceMasks.compileLoop(loop,options);
for(const {key} of charts){
  for(const [u,v] of [[0,0],[1,1],[0,.5],[1,.5],[-1,.3],...Array.from({length:300},()=>[random(),random()])]){
    const base=random();
    near(old.weight(key,u,v,base),now.weight(key,u,v,base),'loop coverage',0);
  }
}
for(const [before,after] of [[[],loop],[loop,loop.slice(0,1)],[loop,structuredClone(loop)],[loop,loop.slice().reverse()]]){
  near(A.surfaceMasks.loopDirtyBounds(before,after,options),B.surfaceMasks.loopDirtyBounds(before,after,options),'loop regions',0);
}
for(const attempt of [
  ({surfaceMasks:m})=>m.compile(shapes,{size:[1,-1]}),
  ({surfaceMasks:m})=>m.compile([],{size:[1,2],topology:{}}),
  ({surfaceMasks:m,surface:s})=>m.compile([],{size:[1,2],topology:s.mobius().topology,periodic:true}),
  ({surfaceMasks:m})=>m.compile(new Array(257),{size:[1,2]}),
  ({surfaceMasks:m})=>m.compile([{points:Array(8193).fill([0,0]),width:1}],{size:[1,1]}),
  ({surfaceMasks:m})=>m.compile([{points:[[0,0]]}],{size:[1,1]}),
  ({surfaceMasks:m})=>m.compile([{points:[[0,0]],width:0}],{size:[1,1]}),
  ({surfaceMasks:m})=>m.compileLoop([{chart:'missing',points:[[0,.5]]}],options),
  ({surfaceMasks:m})=>m.compileLoop([{points:[{chart:'east',uv:[.1,2]}]}],options),
  ({surfaceMasks:m})=>m.compile([],{size:[1,1]}).weight(0,0,1.1),
  ({surfaceMasks:m})=>m.compileLoop([],options).weight('other',.5,.5),
  ({surfaceMasks:m})=>m.compileLoop([],options).weight('west',Infinity,.5)
])assert.throws(()=>attempt(A),e=>{assert.throws(()=>attempt(B),{name:e.name,message:e.message});return true;});
assert.deepEqual(B.masks.compose([{id:'s',points:[[0,0]]}]).sample([0,0]),{distance:-.6,weight:1,owner:'s'});
report();
