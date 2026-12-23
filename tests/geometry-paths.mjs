import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {indexedPaths} from '../web/geometry-paths.mjs';
import {functions as I} from '../build/geometry/paths.mjs';

const {near,report,vec,random}=suite('Indexed topology and multi-source weighted mesh paths');
const P=original.KIT.procedural,A=P.geometry;
let sampled=0;
const B=indexedPaths(I,key=>{
  assert.equal(key,'KIT.procedural.attributes.mesh');
  sampled++;
  return P.attributes.mesh;
});
const points=[[0,0,0],[1,0,0],[1,1,0],[0,1,0],[2,.5,0],[0,0,5]];
const faces=[[0,1,2],new Uint16Array([2,3,0]),[4,2,1]],mesh={points,faces};
const positions=Float64Array.from(points.flat()),indices=Uint16Array.from(faces.flatMap(f=>Array.from(f)));
const nested=B.topology(mesh);
assert.equal(nested.points,points);
assert.equal(nested.faces,faces);
const packed=[{pos:positions,tri:indices},{positions,indices},{points:positions,triangles:indices}];
for(const input of [mesh,...packed,{points,faces:[]},{points,faces:Array(4097).fill([2,3,0])}])
  near(A.topology(input),B.topology(input),'indexed layout',0);

function compare(input,options,queries=[]){
  const a=A.meshPaths(input,options),b=B.meshPaths(input,options);
  for(const key of ['distances','predecessor','origin'])near(a[key],b[key],key,0);
  near(a.curves(Array.from(a.origin.keys())),b.curves(Array.from(b.origin.keys())),'paths',0);
  const n=sampled;
  for(const p of queries)near(a.distanceAt(p),b.distanceAt(p),'field',0);
  assert.equal(sampled,n+Number(queries.length>0));
  assert.throws(()=>b.path(-1),/Unknown mesh vertex/);
  const target=options.sources[0];
  assert.notEqual(b.path(target).points[0],b.path(target).points[0]);
  return b;
}
const queries=[[0,0,0],[1,.5,0],[1.4,0,0],[.2,.2,.3],[.4,.7,0]];
for(const input of [mesh,...packed])for(const settings of [
  {sources:[0,0]},{sources:[3,1,4,5],maxCost:1},{sources:[1],maxCost:0},
  {sources:[3],edgeCost:()=>0},{sources:[0],edgeCost:e=>e.b===4?Infinity:e.length}
])compare(input,settings,queries);
compare({points,faces:[]},{sources:[2]});
compare({points:[[-1e308,0,0],[1e308,0,0],[0,0,0]],faces:[[0,1,2]]},{sources:[0]});

for(let trial=0;trial<32;trial++){
  const n=8+Math.floor(random()*36);
  const points=Array.from({length:n},()=>vec(3,7)),faces=[];
  for(let i=2;i<n;i++)faces.push([Math.floor(random()*(i-1)),i-1,i]);
  for(let i=0;i<4;i++)faces.push([0,2,1,3]);
  const sources=[0,n-2,Math.floor(random()*n)];
  compare({points,faces},{sources,maxCost:trial%3?Infinity:13});
  compare({points,faces},{sources,edgeCost:e=>e.b%7?(e.a+e.b)%4:Infinity});
}

function observe(api,maxEdges){
  const xyz=points.map(p=>p.slice()),faces=[[-0,1,2],[2,1,3],[0,1,3],[1,2,4]];
  const calls=[];
  try{
    const result=api.meshPaths({points:xyz,faces},{sources:[0],maxEdges,edgeCost:e=>{
      assert.equal(e.from,xyz[e.a]);
      assert.equal(e.to,xyz[e.b]);
      calls.push([e.a,e.b,e.length,e.faces.slice()]);
      e.faces.push(100);
      e.from[1]+=2;
      return e.length;
    }});
    return {calls,path:result.path(4)};
  }catch(error){
    if(error.name==='AssertionError')throw error;
    return {calls,error:error.message};
  }
}
for(const budget of [1,7,8,12])assert.deepEqual(observe(B,budget),observe(A,budget));
for(const input of [null,{points:[],faces:[]},{points:[[0,1,NaN]],faces:[]},{positions,indices:[0,1]},
  ...[[0,1],[0,0,2],[0,1,6],[0,-1,2],[.3,1,2],Array(65).fill(0)].map(f=>({points,faces:[f]}))])
  for(const api of [A,B])assert.throws(()=>api.topology(input),/Expected a bounded indexed mesh/);
for(const opts of [{sources:[]},{sources:[6]},{sources:new Uint32Array([2])},{maxCost:-1},{maxEdges:0},
  {edgeCost:null},{edgeCost:()=>-1},{edgeCost:()=>NaN}])
  for(const api of [A,B])assert.throws(()=>api.meshPaths(mesh,{sources:[1],...opts}),RangeError);
report();
