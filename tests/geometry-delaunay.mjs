import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {triangulation} from '../web/geometry-delaunay.mjs';
import {functions as I} from '../build/geometry/delaunay.mjs';

const {near,vec,random,report}=suite('Constrained Delaunay insertion, recovery, edge flips and polygon holes');
const P=original.KIT.procedural,A=P.geometry,B=triangulation(I,P.data);
function compare(method,points,options){
  let expected;
  try{expected=A[method](points,options);}catch(error){
    assert.throws(()=>B[method](points,options),{name:error.name,message:error.message});
    return;
  }
  const actual=B[method](points,options);
  assert.ok(Object.isFrozen(actual)&&Object.isFrozen(actual.points)&&Object.isFrozen(actual.triangles));
  assert.notEqual(actual.points[0],points[0]);
  near(expected,actual,method+' '+JSON.stringify([points,options]),0);
  return expected;
}
const check=(points,options)=>compare('delaunay',points,options);
const polygon=(rings,options)=>compare('triangulatePolygon',rings,options);
const square=[[-1,-1],[1,-1],[1,1],[-1,1]];
const cross=[[0,-.5],[.5,0],[0,.5],[-.5,0]];
const tiny=Number.MIN_VALUE;
for(const points of [[[1,2]],[[3,4],[1,0]],[[2,2],[0,0],[1,1],[4,4]],square,
  [[tiny,0],[0,tiny],[tiny,tiny],[0,0]],[[0,0],[1,1],[.5,.5+Number.EPSILON],[2,2]],
  [...square,...cross,[0,0]],Array.from({length:20},(_,i)=>[i%5,Math.floor(i/5)])]){
  assert.ok(check(points));
  if(points.length>1)check(points,{constraints:[[0,points.length-1]]});
}
for(const constraints of [[[1,3]],[[0,2]],[[0,2],[1,3]],[[0,4],[4,5],[5,2]],
  [[0,2],[2,0],[0,2]],[[0,5],[1,6]],[[4,6],[5,7]]]){
  check([...square,...cross,[0,0]],{constraints});
}
for(let i=0;i<44;i++){
  const points=Array.from({length:5+i%21},()=>vec(2,10));
  const result=check(points);
  assert.ok(result);
  const anchor=Math.floor(random()*points.length);
  const constraints=points.map((_,j)=>[anchor,j]).filter(([,j])=>j!==anchor&&random()<.28);
  assert.ok(check(points,{constraints}));
  if(i%7===0){
    check(points,{maxChecks:result.work.checks-1});
    check(points,{maxChecks:result.work.checks});
    check(points,{maxFlips:1});
  }
}
const hole=[[.2,0],[-.2,0],[0,.15]];
const ring=(n,radius)=>Array.from({length:n},(_,i)=>[radius*Math.cos(i*2*Math.PI/n),radius*Math.sin(i*2*Math.PI/n)]);
assert.ok(polygon([ring(18,1),ring(9,.4)]));
assert.ok(polygon([ring(18,1),ring(9,.4).reverse()]));
for(const rings of [[square],[[...square,square[0]],hole],[square,cross,hole],
  [[[-2,0],[0,-1],[2,0],[1,.1],[2,2],[0,1],[-2,2]],hole],
  [square,square.map(([x,y])=>[x+4,y])]]){
  assert.ok(polygon(rings));
  polygon(rings,{maxChecks:2});
}
for(let n=3;n<=22;n++){
  const ring=Array.from({length:n},(_,i)=>{
    const theta=2*Math.PI*i/n,k=i%2?.5:1;
    return [k*Math.cos(theta),k*Math.sin(theta)];
  });
  assert.ok(polygon([ring]));
}
for(const input of [null,[],[[1,NaN]],[[0,0],[-0,0]],[[1e7,0]]])check(input);
for(const options of [{constraints:[[0,0]]},{constraints:[[0,5]]},{constraints:[[0,2],[1,3]]},
  {maxChecks:0},{maxChecks:1},{maxFlips:0}])check(square,options);
for(const rings of [null,[],[[[1,2]]],[[[0,0],[1,1],[0,0]]],[square,square]])polygon(rings);
report();
