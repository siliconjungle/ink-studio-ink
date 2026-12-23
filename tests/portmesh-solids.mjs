import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portmesh_core} from '../build/portmesh/core.mjs';
import {functions as portmesh_solids} from '../build/portmesh/solids.mjs';
import {install} from '../web/portmesh.mjs';

const {near,vec,report}=suite('Mutable fields and convex solids');
const lookup=k=>k.split('.').reduce((v,k)=>v[k],original);
const fields={},pieces={},facets={};
install({ink:k=>({portmesh_core,portmesh_solids})[k],original:lookup,provide(k,f){
  if(k.startsWith('KIT.facets.'))facets[k.split('.').pop()]=f;
  if(k.startsWith('KIT.shape.'))fields[k.split('.').pop()]=f;
  if(k.startsWith('KIT.procedural.pieces.'))pieces[k.split('.').pop()]=f;
}});
const origin=[0,0,0],end=[2,1,1],sizes=[1,2,3],frame=[1,0,0,0,1,0,0,0,1];
for(const [key,...args] of [['sphere',origin,1],['box',end,sizes,.1],['box',origin,sizes],
  ['plane',end,2],['cone',origin,end,.25],['all'],['capsule',origin,end,1],['capsule',end,end,2]]){
  const a=original.KIT.shape[key](...args),b=fields[key](...args);
  for(let i=0;i<15;i++){
    const q=vec(5);
    near(a.sd(...q),b.sd(...q),key);
    near(a.reach,b.reach,key);
    near(a.c,b.c,key);
    if(i===4)for(const s of [a,b]){
      if(key!=='capsule')s.c=[.2,2,1];
      s.b=[4,5,6];s.r=.2;s.h=[.2,.3,.4];s.ang=.75;s.d=3;
    }
  }
}
const P=original.KIT.procedural.pieces;
const tetra=[[0,0,0],[1,0,0],[0,1,0],[0,0,1]],faces=[[0,1,2],[0,1,3],[1,2,3],[0,2,3]];
function data(part){
  const samples=[];
  part.sample(.65,p=>samples.push(p));
  assert.equal(part.mesh,part.mesh);
  const probes=[origin,end,[-1,0,0],[3,2,1]].map(q=>[part.distance(q),part.contains(q),
    part.intersections(q,[1,0,0]),part.intersections(q,[-.5,-.2,0],4)]);
  return {planes:part.planes,mesh:part.mesh,bounds:part.bounds,samples,probes};
}
for(const [key,...args] of [['convex',tetra,faces],['box',origin,sizes,frame],['beam',origin,end,1,.5],
  ['uprightSpan',origin,end,{width:.5,height:.8,extension:.1}],['tube',origin,end,.3,{key:'t'},7]]){
  near(data(P[key](...args)),data(pieces[key](...args)),key);
}
function combined(api){
  const u=api.union([api.box(origin,[1,1,1],frame,{key:'a'}),api.beam(origin,end,.5,.5,{key:'b'})]);
  const face=u.faceOcclusion(null,tetra.slice(0,3));
  return {mesh:u.mesh(),bounds:u.bounds,intervals:u.projectedIntervals([-2,0,0],[3,0,0],[0,1,0],{outward:.2,inward:.3}),
    tests:[origin,end,[3,2,1],[-3,0,0]].map(q=>[u.contains(q),u.hidden('a',q),u.distance(q),u.clearanceWithin(q,.2),
      u.raycast(q,[1,0,0]),face?.(q)])};
}
near(combined(P),combined(pieces));
for(const [key,...args] of [['convex',[],[]],['convex',tetra,[[0,1,1],...faces]],['box',end,origin,frame],
  ['tube',origin,end,1,{},2],['beam',end,end,1,1],['uprightSpan',origin,end],['union',[]]]){
  assert.throws(()=>P[key](...args),e=>{assert.throws(()=>pieces[key](...args),{message:e.message});return true;});
}
const F=original.KIT.facets;
function check(k,...args){
  const result=facets[k](...args);
  near(F[k](...args),result,k);
  return result;
}
const plan=check('fromMesh',{points:tetra,faces:[...faces,[0,1,1]]});
check('fromMesh',{pos:Float32Array.from(tetra.flat()),tri:Uint32Array.from(faces.flat())});
check('fromMesh',{pos:tetra.slice(0,3).flat()});
const empty=check('fromMesh',{points:[],faces:[]});
const options={bounds:{min:[-1,-1,-1],max:[1,1,1]},size:[.35,.4,.5],orientation:[.2,.15,-.5]};
const sdf=(x,y,z)=>Math.hypot(x,y,z)-.62;
const round=check('fromSdf',sdf,options);
check('fromSdf',{sd:sdf},{...options,method:'surfaceNets',normal:(x,y,z)=>[x,y,z]});
for(const opts of [{},{grouping:'facet',color:'#33bbbb',shadeSteps:1},{grouping:'spatial',seed:4294967295},
  {grouping:f=>'tile'+f.id,color:f=>[f.area,20,128],variation:0}]){
  check('appearance',round,opts);
  check('toMesh',plan,opts);
}
check('toMesh',empty);
function drawn(api){
  const samples=[],footprints=[];
  const record=(...args)=>footprints.push(args);
  const result=api.draw({describeFootprint:record,describeSplats:record,describeAlbedo:record,count:()=>samples.length,dab:(...args)=>{samples.push(args);}},plan);
  return {samples,result,footprints};
}
near(drawn(F),drawn(facets));
for(const [k,...args] of [['appearance',plan,{light:origin}],['toMesh',{}],['draw',null,plan],
  ['fromSdf',sdf,{}],['fromMesh',{points:tetra,faces:[[1,2,5]]}]]){
  assert.throws(()=>F[k](...args),e=>{assert.throws(()=>facets[k](...args),{message:e.message});return true;});
}
report();
