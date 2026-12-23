import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {contours} from '../web/geometry-contours.mjs';
import {functions as I} from '../build/geometry/contours.mjs';

const P=original.KIT.procedural,A=P.contours,B=contours(I,P.data);
const {near,number,report}=suite('Marching squares on shared edges, saddle decisions and holed fields');
const bounds={min:[-1,-1],max:[1,1]};
function replay(field,options){
  const sample=api=>{
    const calls=[];
    const result=api.march((x,y)=>{calls.push([x,y]);return field(x,y);},options);
    assert.ok(Object.isFrozen(result));
    for(const path of result){
      assert.ok(Object.isFrozen(path.points[0]));
      assert.equal(path.points[0]===path.points.at(-1),path.closed);
    }
    return {calls,result};
  };
  near(sample(A),sample(B),'contours',0);
}
// All positive, negative and exactly-on-level configurations in a single cell.
for(let i=0;i<81;i++){
  const values=Array.from({length:4},(_,k)=>Math.floor(i/3**k)%3-1);
  replay((x,y)=>values[+(x>0)+2*(y>0)],{bounds,cell:2});
}
for(const field of [
  (x,y)=>x*x+y*y-.5,(x,y)=>x*y,
  (x,y)=>x*x-y*y,(x,y)=>x<-.6?null:y-.3*Math.sin(x*8),
  (x,y)=>Math.sin(x*15)*Math.cos(y*11),
  (x,y)=>(x>0)===(y>0)?Number.MAX_VALUE:-Number.MAX_VALUE/2,
  (x,y)=>(x>0)===(y>0)?Number.MIN_VALUE:-Number.MIN_VALUE
]){
  replay(field,{bounds,cell:.1});
  replay(field,{bounds:{min:[-.93,-1],max:[.95,1.1]},cell:.04,iso:.12});
}
for(let i=0;i<14;i++){
  const grid=Array.from({length:81},()=>number());
  replay((x,y)=>grid[Math.round(4*(x+1))+9*Math.round(4*(y+1))],{bounds,cell:.25});
}
// Cross two transfer windows with tall and wide domains.
for(const max of [[2101,1],[1,2101]]){
  replay((x,y)=>Math.sin((x+y)*.02),{bounds:{min:[0,0],max},cell:1});
}
for(const args of [
  [()=>0,{bounds,cell:0}],[()=>0,{bounds,cell:.01,maxCells:100}],
  [()=>0,{bounds:{min:[0,0],max:[1,0]}}],[()=>NaN,{bounds}],
  [()=>Number.MAX_VALUE,{bounds,iso:-Number.MAX_VALUE}]
]){
  let expected;
  try{A.march(...args);}catch(error){expected=error;}
  assert.ok(expected);assert.throws(()=>B.march(...args),{name:expected.name,message:expected.message});
}
report();
