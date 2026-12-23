import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as G} from '../build/portfield/graph.mjs';
import {functions as S} from '../build/portfield/sample.mjs';
import {functions as I} from '../build/portfield/surface.mjs';
import {functions as paint} from '../build/portfield/paint.mjs';
import {functions as eliminate} from '../build/portfield/eliminate.mjs';
import {functions as poisson} from '../build/portfield/poisson.mjs';
import {installSurface} from '../web/portfield-surface.mjs';
const {near,report,vec}=suite('portfield-surface');
const ref=original.KIT.procedural.sampling,api={};
installSurface({ink:key=>key==='portfield_poisson'?poisson:key==='portfield_eliminate'?eliminate:key==='portfield_paint'?paint:key==='portfield_graph'?G:key==='portfield_sample'?S:I,provide:(key,fn)=>api[key.split('.').at(-1)]=fn});
function test(key,...args){
  let value;
  try{value=ref[key](...args);}catch(e){assert.throws(()=>api[key](...args),{message:e.message,name:e.name});return;}
  near(value,api[key](...args),key);
}
for(const dimensions of [2,3]){
  const bounds={min:Array(dimensions).fill(-1),max:Array(dimensions).fill(1)};
  for(const options of [{radius:.35},{radius:.5,seeds:[Array(dimensions).fill(.5)],maxTrials:15},
    {radius:p=>p[0]>0?.4:.2,minRadius:.2,maxRadius:.4,reseed:1,mask:p=>p[0]>.05}]){
    test('poisson',{bounds,...options,attempts:5,maxPoints:30,seed:133});
  }
  const points=Array.from({length:24},()=>vec(dimensions));
  test('eliminate',points,{count:8,progressive:true});
  test('eliminate',points,{count:9,radius:1,power:2,weights:points.map((_,i)=>i+1)});
  test('eliminate',points,{count:2,maxChecks:1});
}
const points=[[0,0,0],[1,0,0],[1,1,0],[0,1,.1]];
const links=[[0,1],[1,2],[2,3],[0,3],[1,3,.3]];
for(const distance of [0,.5,1.1,2])test('geodesicSpacing',points,links,{distance,candidates:[1,3,2,0]});
test('geodesicSpacing',points,links,{distance:2,maxTraversals:1});
const vertices=Array.from({length:40},()=>vec(3));
const network=vertices.flatMap((_,i)=>[1,3,7].map(k=>[i,(i+k)%40,k===7?0:Math.abs(vec(1)[0])]));
for(const distance of [0,.1,.3,.7,1.1,3])test('geodesicSpacing',vertices,network,{distance});
const mesh={positions:points.flat(),indices:[0,1,2,0,2,3]};
const marks=[{triangle:0,weights:[.25,.5,.25],sigma:[.45,.8],color:0x123456},
  {triangle:1,weights:[.1,.2,.7],direction:[1,1,0],sigma:[.8,.6],color:0xff6000,opacity:.8}];
test('bakeSurfacePaint',mesh,marks);test('bakeSurfacePaint',mesh,marks,{maxTraversals:1});
test('bakeSurfacePaint',mesh,[]);test('poisson',{});
const fan={positions:new Float32Array(vertices.flat()),indices:Uint16Array.from(
  Array.from({length:38},(_,i)=>[0,i+1,i+2]).flat())};
test('bakeSurfacePaint',fan,Array.from({length:8},(_,i)=>({...marks[i%2],triangle:i*3})));
const degenerate={...mesh,indices:[0,0,1,0,1,2]};
test('bakeSurfacePaint',degenerate,marks);
test('bakeSurfacePaint',degenerate,[{...marks[0],opacity:0},marks[1]]);
for(const coords of [Array.from({length:15},()=>[0,0]),
  Array.from({length:81},(_,i)=>[i%9-4,Math.floor(i/9)-4]),vertices]){
  for(const count of [1,7,coords.length])for(const progressive of [false,true]){
    test('eliminate',coords,{count,progressive,radius:2.5});
    test('eliminate',coords,{count,progressive,weights:coords.map((_,i)=>1+i%3)});
  }
}
const bounds={min:[0,0],max:[2,2]};
for(const opts of [{maxChecks:1},{maxTrials:1},{seeds:[[1,1],[1,1]]},{seeds:[[3,3]]},{maxPoints:1},
  {mask:()=>false,reseed:3},{axisScale:[3,.6],reseed:2},{seeds:[[1,1],[.2,.2]],maxTrials:1}]){
  for(const radius of [.4,()=>.4])test('poisson',{bounds,radius,minRadius:.4,maxRadius:.4,attempts:5,...opts});
}
const visits=[];
for(const system of [ref,api]){
  const calls=[];
  const result=system.poisson({bounds,minRadius:.25,maxRadius:.5,attempts:4,seed:42,reseed:2,
    mask:p=>{assert.ok(Object.isFrozen(p));calls.push(['mask',p]);return p[0]>.5;},
    radius:p=>{calls.push(['radius',p]);return .3;}});
  visits.push({calls,result});
}
near(visits[0],visits[1]);
report();
