import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/sparse.mjs';
import {sparseSolver} from '../web/portsocial-solvers.mjs';
const s=suite('world GMRES'),ref=original.KIT.world.solvers.sparse,port=sparseSolver(I);
assert.equal(ref,original.KIT.world.sparseSolver);
function run(fn,args){try{return fn(...args);}catch(e){return {error:[e.name,e.message]};}}
function check(...args){
  const expected=run(ref,args),actual=run(port,args);
  assert.deepStrictEqual(actual,expected,JSON.stringify(args).slice(0,180));
  s.near(expected,actual,'sparse',0);
}
function csr(a){
  const columns=[],values=[],rowPointers=[0];
  for(const row of a){
    row.forEach((x,i)=>{if(x!==0){columns.push(i);values.push(x);}});
    rowPointers.push(values.length);
  }
  return {columns:Uint32Array.from(columns),values:Float64Array.from(values),rowPointers:Uint32Array.from(rowPointers)};
}
const a=csr([[2,0,1],[1,3,-2],[4,0,1]]),b=[1,2,3];
for(const maxWork of [1,12,13,20,23,30,35,60,99,100,110,130,150,180,210,240,300,450,700,1000,2000])check(a,b,{maxWork,history:true});
for(const options of [{},{initial:b},{restart:2,history:true,maxIterations:12},{maxIterations:0},{history:true,initial:[0,1,-1]},
  {restart:0},{initial:[]},{history:'true'},{absoluteTolerance:-1},{maxWork:0},{relativeTolerance:NaN},null]){
  check(a,b,options);
}
for(const matrix of [null,{}, {...a,columns:[0,0,1,2,0,1,2]},{...a,rowPointers:[0,-1,2,7]},{...a,values:Array(7).fill(NaN)}])check(matrix,b);
check();check(a,[1,NaN,1]);check(a,[0,0,0]);
for(const matrix of [[[0]],[[1]],[[1e-320]],[[Number.MAX_VALUE]],[[1,2],[2,4]],[[0,0],[0,0]],[[0,1],[1,0]]]){
  const n=matrix.length;
  for(const value of [0,1,1e100,1e-300])check(csr(matrix),Array(n).fill(value),{history:true,initial:Array(n).fill(value)});
}
for(let i=0;i<48;i++){
  const n=1+i%9;
  const matrix=csr(Array.from({length:n},(_,j)=>s.vec(n,4).map((x,k)=>j===k?x+2:s.random()<.4?0:x)));
  check(matrix,Float64Array.from(s.vec(n,10)),{history:true,restart:1+i%6,maxIterations:1+i%17,relativeTolerance:i%2?1e-8:0});
}
s.report();
