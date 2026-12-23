import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/direct.mjs';
import {direct} from '../web/portsocial-solvers.mjs';
const ref=original.KIT.world.solvers, port=direct(I), s=suite('world direct solvers');
function attempt(fn,args){
  try{return fn(...args);}catch(e){return {error:[e.name,e.message]};}
}
function check(key,...args){
  const expected=attempt(ref[key],args),actual=attempt(port[key],args);
  assert.deepStrictEqual(actual,expected,key+' '+JSON.stringify(args).slice(0,180));
  s.near(expected,actual,key,0);
}
function both(matrix,b,options){
  const diagonal=matrix.map((row,i)=>row[i]),lower=matrix.slice(1).map((row,i)=>row[i]),
    upper=matrix.slice(0,-1).map((row,i)=>row[i+1]);
  check('dense',matrix,b,options);
  check('tridiagonal',{lower,diagonal,upper},b,options);
}
for(const maxWork of [1,11,12,15,20,21,24,25,26,28,29,30,31,32,33,34,35,37,40,43,44,49,50,1000]){
  both([[0,4,0],[3,1,6],[0,4,1]],[1,2,3],{maxWork});
}
for(const [a,b] of [[[0],1],[[1],0],[[1e-318],1e30],[[2],-0]])both([a],[b]);
both([[1,2],[2,4]],[1,3]);
both([[0,2],[1,2]],[2,2]);
for(const options of [{pivotTolerance:-1},{maxWork:0},{absoluteTolerance:NaN},{relativeTolerance:2},{pivotTolerance:1},null]){
  both([[1]],[1],options);
}
for(const name of Object.keys(port)){
  check(name);check(name,[],[]);check(name,[[1]],[NaN]);check(name,[[1]],[1,2]);check(name,[[Infinity]],[2]);
}
for(let i=0;i<80;i++){
  const n=1+i%13,b=Float64Array.from(s.vec(n,10)),a=Array.from({length:n},()=>Float64Array.from(s.vec(n,4)));
  const options={relativeTolerance:i%2?0:1e-10,pivotTolerance:i%5?0:.1};
  both(a,b,options);
}
s.report();
