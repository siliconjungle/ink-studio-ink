import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/contact_surfaces.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {contactSurfaces} from '../web/animation-contact-surfaces.mjs';

const {near,vec,number,report}=suite('Surface ray capture, inverse-transpose normals and bounded support turns');
const K=original.KIT,{V,M}=K,A=K.anim.contactSurfaces;
const load=path=>path.split('.').reduce((item,key)=>item[key],original);
const B=contactSurfaces(I,deformation(D,math(G)),load);
assert.equal(K.anim.contacts.project,A.project);
for(const v of [[],false,null,[1,0],[0,0,0],[1e-8,0,0],[1e-7,0,0],[NaN,0,0],[0,Infinity,0],new Float32Array([1,0,0])])
  near(A.direction(v),B.direction(v),'direction');
const ray={origin:[1,3,0],direction:[1,-2,-.5],distance:5,label:'foot'};
for(let i=0;i<40;i++){
  const hit=i%5?{p:vec(),n:vec(),distance:1.2,surface:'path',owner:'tile'}:null;
  const index={raycast(origin,dir,d){origin[0]=100;dir[2]=2;assert.equal(d,5);return hit;}};
  const a=A.project(index,ray),b=B.project(index,ray);
  near(a,b,'surface');
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.direction));
  if(hit)assert.notEqual(b.point,hit.p);
}
for(const api of [A,B]){
  assert.throws(()=>api.project({},ray),TypeError);
  assert.throws(()=>api.project({raycast:()=>({p:[0,0,0],n:[0,0,0],distance:.5})},ray),TypeError);
  assert.throws(()=>api.project({raycast:()=>({p:[0,0,0],n:[0,1,0],distance:5.0001})},ray),TypeError);
}
const points={body:[0,0,0],neck:[0,.5,0],upper:[0,1,0],lower:[.6,1,0],hand:[1.1,1,.1]};
function actor(matrix,map){
  const parts=Object.fromEntries(Object.entries(points).map(([id,pivot])=>[id,{pivot,A:matrix.slice(),D:map}]));
  const calls=[];
  return {parts,calls,
    point:(id,p)=>M.app(parts[id].A,p),
    rotate(id,turn){
      const ids=Object.keys(points);
      calls.push({kind:'rotate',id,turn});
      for(const name of ids.slice(ids.indexOf(id)))parts[name].A=M.mul(turn,parts[name].A);
    },
    pin(...args){calls.push({kind:'pin',args});},
    reach(upper,lower,p,goal,o){
      calls.push({kind:'reach',upper,lower,p,goal,o});
      parts[o.effector].A=M.rot([0,0,1],.2);
    }
  };
}
for(let i=0;i<32;i++){
  const matrix=M.mul(M.rot(V.norm(vec()),number(3)),[1.1,.1,0,0,.95,-.1,0,.09,.89]);
  const map=i%2?K.deform.body({height:2,bend:[.07,.13],stretch:1.04}):null;
  const p=i%3?vec():points.lower,goal=vec(3,2),target=V.norm(vec());
  for(const spec of [{part:'hand'},{part:'hand',upper:'upper',lower:'lower'},{part:'lower',upper:'upper',lower:'lower'}]){
    const a=actor(matrix,map),b=actor(matrix,map),align={normal:V.norm(vec()),weight:.85};
    near(A.normalAt(a,spec.part,p,align.normal),B.normalAt(b,spec.part,p,align.normal),'normal');
    for(const [api,puppet] of [[A,a],[B,b]])
      api.seat(puppet,{...spec,point:p,align,pole:[0,0,1]},goal,target,.73,M.polar);
    near(a.calls,b.calls,'seating');
  }
  function simulate(api){
    const puppet=actor(matrix,map),budget=new Map();
    const request={upper:'upper',lower:'lower',part:'hand',point:points.hand,assist:[
      {part:'body',limit:.4,weight:.4},{part:'neck',limit:.15,weight:.6}]};
    const turns=Array.from({length:4},()=>api.assist(puppet,request,goal,.9,budget,id=>id==='neck'&&i%4===0));
    return {turns,budget:[...budget],calls:puppet.calls};
  }
  near(simulate(A),simulate(B),'assisted reach');
}
report();
