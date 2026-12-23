import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {meshClipping} from '../web/geometry-trim.mjs';
import {proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';
import {functions as I} from '../build/geometry/trim.mjs';

const {near,vec,number,report}=suite('Capped triangle clips, interpolated attributes and sampled terrain trimming');
const P=original.KIT.procedural,A=P.geometry;
const B=meshClipping(I,proceduralMesh(M,original.KIT.mesh,P.transforms.local,P.data).builder);
const vertices=Array.from({length:8},(_,i)=>[i&1?1:-1,i&2?1:-1,i&4?1:-1]);
const faces=[[0,4,6,2],[1,3,7,5],[0,1,5,4],[2,6,7,3],[0,2,3,1],[4,5,7,6]];
function box(){
  const b=A.builder();
  for(const [i,face] of faces.entries()){
    const points=face.map(j=>vertices[j]);
    b.quad(...points,{owner:'shell',material:'paint',surface:'side'+i},points.map(()=>vec(2)),points.map(()=>vec()));
  }
  return b.finish();
}
const cube=box();
const cap={owner:'interior',material:'metal',tag:[1,2]};
const plane=(normal,offset)=>({normal,offset});
function compare(method,mesh,planes){
  const [a,b]=[A,B].map(api=>api[method](mesh,planes,cap));
  near(a,b,method,0);
}
for(const method of ['clipSurface','clipConvex']){
  for(const mesh of [cube,{...cube,uv:null,normals:null},{...cube,normals:undefined},{...cube,uv:undefined}]){
    for(const planes of [[],[plane([1,0,0],0)],[plane([0,0,-1],-2)],[plane([1,0,0],-.99999995)],
      [plane([1,1,0],0),plane([0,0,2],1)],[plane([1,-1,1],0),plane([.1,.3,1],.3)]]){
      compare(method,mesh,planes);
    }
  }
  for(let i=0;i<40;i++)compare(method,cube,Array.from({length:i%4+1},()=>plane(vec(),number(.75))));
  compare(method,{...cube,groups:Array(19).fill(cube.groups).flat()},[plane([.4,.6,1],.3)]);
}
const strip=A.builder();
strip.quad([-1,-.6,-1],[1,.75,-1],[1,.3,1],[-1,-.7,1],{surface:'slope'},
  [[0,0],[1,0],[1,1],[0,1]],[[.5,1,0],[0,1,.5],[0,1,-.5],[-1,1,0]]);
const terrain=strip.finish();
for(const [height,options] of [[()=>0,{slopeBound:0}],[()=>1,{slopeBound:0}],[()=>-1,{slopeBound:0}],
  [(x,z)=>Math.sin(x+z)*.22,{slopeBound:.4,resolution:.45}],
  [(x,z)=>x*.25-z*.12,{slopeBound:.3,resolution:.29}],
  [()=>0,{slopeBound:1,budget:3}],[()=>NaN,{slopeBound:0}]]){
  const results=[A,B].map(api=>{
    const log=[];
    try{
      const mesh=api.clipHeightMesh(terrain,(x,z)=>{log.push(x,z);return height(x,z);},options);
      return {mesh,log};
    }catch(error){return {error:error.message,log};}
  });
  near(...results,'height trace',0);
}
function reject(method,...args){
  let error;
  try{A[method](...args);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B[method](...args),{name:error.name,message:error.message});
}
for(const method of ['clipConvex','clipSurface']){
  for(const mesh of [null,{...cube,groups:[{start:1,count:3}]},{...cube,uv:[1,2]},{...cube,normals:[NaN]},
    {...cube,positions:[1,2]}])reject(method,mesh,[]);
  for(const cuts of [null,[null],[plane([1,0,0],Infinity)],[plane([1e-9,0,0],0)]])reject(method,cube,cuts);
}
for(const options of [{},{slopeBound:-1},{slopeBound:1,resolution:0},{slopeBound:1,budget:1.1}])
  reject('clipHeightMesh',terrain,()=>0,options);
report();
