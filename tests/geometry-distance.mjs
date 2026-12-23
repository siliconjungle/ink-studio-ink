import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {distances} from '../web/geometry-distance.mjs';
import {functions as I} from '../build/geometry/distance.mjs';

const {near,random,report}=suite('Weighted Euclidean envelopes, periodic distances and nearest-cell ownership');
const A=original.KIT.procedural.geometry,B=distances(I);
const stale=I.sweep([0,4,9,0,Infinity,Infinity],[0,6,11,12,-1,-1],6,false,1);
assert.deepEqual(stale.costs,[0,1,1,0,1,4]);
assert.deepEqual(stale.owners,[0,0,12,12,12,12]);
function compare(mask,settings){
  const a=A.distanceTransform(mask,settings),b=B.distanceTransform(mask,settings);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.spacing)&&Object.isFrozen(b.size));
  assert.notEqual(b.size,settings.size);
  const {at:read,...before}=a,{at:sample,...after}=b;
  near(before,after,'lattice',0);
  const lo=b.size.map(()=>0),hi=b.size.map(n=>n-1);
  for(const p of [lo,hi,lo.map((_,i)=>Math.floor(b.size[i]/2)),b.size,[],[...lo,0],lo.map(()=>-.5)])
    near(read(...p),sample(...p),'point',0);
  return b;
}
const sample=compare(Array.from({length:24},(_,i)=>[0,6,11,12].includes(i)),{size:[4,6]});
assert.deepEqual(sample.at(0,5),{distance:2,squared:4,nearest:12});
assert.deepEqual(compare([1,0,1],{size:[3,1]}).at(1,0),{distance:1,squared:1,nearest:0});
for(const size of [[1,1],[3,2],[7,6],[1,2,1],[4,1,6],[5,7,3]]){
  const n=size.reduce((v,s)=>v*s,1);
  for(let bits=0;bits<1<<size.length;bits++){
    const wrap=size.map((_,i)=>!!(bits&1<<i));
    for(const signed of [false,true])for(const indices of [true,false]){
      const mask=Uint8Array.from({length:n},()=>random()>.65);
      compare(mask,{size,signed,indices,wrap,spacing:size.map((_,i)=>[.3,1.25,2.1][i])});
    }
  }
  for(const bit of [0,1])compare(new Uint8Array(n).fill(bit),{size,signed:true,wrap:true});
}
for(let bits=0;bits<64;bits++){
  const mask=Array.from({length:6},(_,i)=>!!(bits&1<<i));
  compare(mask,{size:[3,2],spacing:[1e-6,1e6],wrap:[true,false],signed:true});
}
for(const size of [[25,23,8],[4167,1]]){
  const n=size.reduce((v,s)=>v*s,1);
  compare(Uint8Array.from({length:n},(_,i)=>i%31===0),{size,spacing:.125,wrap:true,signed:true});
}
for(const [mask,options] of [[[],{}],[[1],{size:[1]}],[[1,0],{size:[2,1],maxCells:1}],[[1],{size:[1,1],spacing:0}],
  [[1],{size:[1,1],wrap:[true,1]}],[[1],{size:[1,1],signed:1}],[[1],{size:[1,1],indices:null}],
  [[2],{size:[1,1]}],[new Float64Array([NaN]),{size:[1,1]}],[['1'],{size:[1,1]}]]){
  let error;
  try{A.distanceTransform(mask,options);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B.distanceTransform(mask,options),{name:error.name,message:error.message});
}
report();
