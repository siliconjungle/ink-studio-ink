import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/lod.mjs';
import {installLod} from '../web/splats-lod.mjs';
const {near,report,random}=suite('Native splat packing, interactive representatives and silhouette coverage');
const A=original.KIT.procedural.lod,D=original.KIT.splatInteractionDetail,B={};
installLod({ink:()=>I,provide:(p,f)=>B[p.split('.').pop()]=f,load:p=>p.split('.').reduce((v,k)=>v[k],original)});
for(const n of [0,1,13,9213]){
  const a=Float32Array.from({length:n},random),b=Float32Array.from({length:n},random);
  for(const threshold of [.1,.5,.9,1])near(A.compareCoverage(a,b,{threshold}),B.compareCoverage(a,b,{threshold}));
}
assert.throws(()=>B.compareCoverage(new Float32Array([NaN]),new Float32Array([0])),TypeError);
const rows=Array.from({length:300},(_,i)=>({id:'s'+i,position:[random(),random(),random()],normal:[0,1,0],
  owner:i%13?'rock':'tree',opacity:1,color:[random(),random(),random()],covariance:[.01,0,0,.03,0,.05]}));
const world=B.packSplats(rows);
near(A.packSplats(rows),world);
world.data[3]=.25;
world.data[27]=5;
world.data[33]=-35;
world.sortRanges=[{start:4,end:20,bias:1}];
world.back=[21,22];
world.materialPixelStyles=new Float32Array(4*world.count);
world.materialPixelStyles[113]=2048;
for(const cell of [.05,.22,.5,2])for(const preserveOwners of [[],['tree']]){
  const args=[world,cell,{preserveOwners}];
  const a=D.compile(...args),b=B.compile(...args);
  near(a,b,'group',0);
  function run(api,level){
    const order=[];
    const {representatives,extras}=api.restore(level,[3,20,45,72,250,270],[50,101,253],i=>{order.push(i);return i%4===0;});
    return {representatives:[...representatives],extras,order};
  }
  near(run(D,a),run(B,b));
}
assert.throws(()=>B.packSplats([{...rows[0],covariance:[1,2,0,1,0,1]}]),/positive semidefinite/);
report();
