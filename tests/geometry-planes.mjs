import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {planeClipping} from '../web/geometry-planes.mjs';
import {functions as I} from '../build/geometry/planes.mjs';

const {near,vec,number,report}=suite('Planar and convex face clipping, ordered caps and disjoint keepout slices');
const A=original.KIT.procedural.geometry,B=planeClipping(I);
const vertices=Array.from({length:8},(_,i)=>[i&1?1:-1,i&2?1:-1,i&4?1:-1]);
const faces=[[0,4,6,2],[1,3,7,5],[0,1,5,4],[2,6,7,3],[0,2,3,1],[4,5,7,6]]
  .map((indices,i)=>({points:indices.map(j=>vertices[j]),tag:{side:i},extra:i*7}));
const plane=(normal,offset,tag)=>({normal,offset,tag});
const planes=[plane([1,0,0],.35,'a'),plane([-1,0,0],.2,0),plane([0,1,0],.15,null),
  plane([0,-1,0],.3),plane([0,0,1],.85),plane([0,0,-1],.5)];
const config={capTag:{cut:true}};
const names=['clipPlanarFaces','clipConvexFaces','subtractConvexFaces'];
function check(method,input,cuts,options=config){
  const [expected,actual]=[A,B].map(api=>api[method](input,cuts,options));
  near(expected,actual,method,0);
  const identities=output=>{
    const refs=new Map();
    const id=p=>{
      if(!refs.has(p))refs.set(p,refs.size);
      return refs.get(p);
    };
    for(const f of input){id(f);id(f.points);id(f.tag);f.points.forEach(id);}
    for(const p of cuts)id(p.tag);
    id(options.capTag);
    const read=f=>[id(f),id(f.points),id(f.tag),...f.points.map(id)];
    return method==='subtractConvexFaces'?output.map(row=>[row===input,row.map(read)]):output.map(read);
  };
  assert.deepEqual(identities(actual),identities(expected));
  return actual;
}
for(const n of [0,1,2,3,7,15,18,33,49,128]){
  const values=Array.from({length:n},(_,i)=>i%5?Math.trunc(number(8)):0);
  near(values.map((_,i)=>i).sort((a,b)=>values[a]-values[b]),I.order(values),'stable ordering');
}
for(const method of names){
  check(method,faces,[]);
  check(method,faces,planes);
  check(method,faces,[plane([2,0,0],-8)]);
  check(method,faces,[plane([2,0,0],10)]);
  for(const d of [0,1-5e-9,1-2e-8,1,-1,2]){
    check(method,faces,[plane([1,1,0],d,'diagonal')]);
    check(method,faces,[plane([1,0,0],d)]);
  }
  for(let i=0;i<48;i++){
    const cuts=Array.from({length:i%6+1},(_,j)=>plane(vec(),number(.73),j%2?undefined:{key:j}));
    check(method,faces,cuts);
  }
}
check('clipPlanarFaces',[],planes);
check('clipPlanarFaces',[{points:[[-2,0,0],[-1,0,-1],[0,0,0],[1,0,-1],[2,0,0],[0,0,2]],label:'concave'}],
  [plane([0,0,-1],.3),plane([1,0,0],1.5)]);
function reject(method,input,cuts,settings){
  let error;
  try{A[method](input,cuts,settings);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B[method](input,cuts,settings),{name:error.name,message:error.message});
}
for(const method of names){
  for(const bad of [null,[{}],[plane([1,1,1],Infinity)],[plane([0,0,0],1)],[plane([NaN,0,1],2)],Array(1025)])
    reject(method,faces,bad);
  for(const bad of [null,Array(1025),[...faces,{points:[...vertices,[1,NaN,0]]}]])reject(method,bad,planes);
}
reject('clipConvexFaces',faces.slice(0,3),planes);
reject('subtractConvexFaces',faces,planes,{budget:1});
reject('subtractConvexFaces',faces,planes,{budget:0});
report();
