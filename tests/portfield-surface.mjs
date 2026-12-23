import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as G} from '../build/portfield/graph.mjs';
import {functions as S} from '../build/portfield/sample.mjs';
import {functions as I} from '../build/portfield/surface.mjs';
import {installSurface} from '../web/portfield-surface.mjs';
const {near,report,vec}=suite('portfield-surface');
const ref=original.KIT.procedural.sampling,api={};
installSurface({ink:key=>key==='portfield_graph'?G:key==='portfield_sample'?S:I,provide:(key,fn)=>api[key.split('.').at(-1)]=fn});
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
report();
