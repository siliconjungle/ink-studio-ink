import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {contacts} from '../web/geometry-contacts.mjs';
import {routes} from '../web/geometry-routes.mjs';
import {contours} from '../web/geometry-contours.mjs';
import * as I from '../build/geometry/contacts.mjs';
import * as R from '../build/geometry/routes.mjs';
import {functions as M} from '../build/geometry/contours.mjs';

const P=original.KIT.procedural,A=P.contacts;
const services={'KIT.procedural.routes.polyline':routes(R,P.data).polyline,
  'KIT.procedural.contours.march':contours(M,P.data).march};
const B=contacts(I,P.data,key=>services[key]);
const {near,vec,report}=suite('Distance-to-curve trees, exposed contact loops, SDF tracing and runoff');
function reject(fn){
  let failure;
  try{fn(A);}catch(error){failure=error;}
  assert.ok(failure);assert.throws(()=>fn(B),{name:failure.name,message:failure.message});
}
const straight=[[0,0,-1],[0,0,1]];
const closed=[[-1,0,-1],[1,0,-1],[1,0,1],[-1,0,1],[-1,0,-1]];
for(const size of [1,2,7,8,23,24,25,65,128,1023,1024,1025,2051]){
  const points=Array.from({length:size+1},(_,i)=>[i*.012,Math.sin(i*.02),Math.cos(i*.07)]);
  if(size>2)points[2]=points[1].slice();
  const runs=[{id:'path',points},straight,{id:'tie',points:straight}];
  const a=A.field(runs),b=B.field(runs);
  points[0].fill(42);
  assert.equal(Object.isFrozen(b),true);
  near(a.bounds,b.bounds,'limits',0);
  const am=a.mask({inner:.02,outer:1,weight:x=>x.t+.12});
  const bm=b.mask({inner:.02,outer:1,weight:x=>x.t+.12});
  const as=a.sdf(.1),bs=b.sdf(.1);
  for(const p of [[0,0,0],[1,0,0],[0,0,1],points.at(-1),...Array.from({length:44},()=>vec(3,2))]){
    near(a.nearest(p),b.nearest(p),'nearest');
    for(const radius of [0,.5,1])near(a.nearest(p,radius),b.nearest(p,radius),'radius');
    near(am(...p),bm(...p),'mask');near(as(...p),bs(...p),'signed distance');
  }
}
for(const runs of [[],[[[1,1,1],[1,1,1]]]]){
  const field=B.field(runs);
  assert.equal(field.bounds,null);assert.equal(field.nearest([0,0,0]),null);
  assert.equal(field.distance(0,0,0),Infinity);assert.equal(field.sdf(.2)(0,0,0),Infinity);
}
for(const scene of [()=>Infinity,()=>-Infinity,x=>x-.4,x=>.25-x,(x,y,z)=>Math.sin(x*8+z)]){
  const draw=api=>{
    const visits=[];
    const result=api.expose([closed,straight],(...p)=>{visits.push(p);return scene(...p);},{step:.11});
    return {visits,result};
  };
  near(draw(A),draw(B),'exposure callbacks');
}
for(const occluder of [undefined,(x,y,z)=>x-z]){
  const options={id:'rim',cell:.06,occluder};
  const chart={sample:([u,v])=>u<.1?null:{p:[u,Math.sin(v*5),v]}};
  const field=(x,y,z)=>(x-.5)**2+(z-.5)**2-.13;
  near(A.traceSdf(chart,field,options),B.traceSdf(chart,field,options),'chart');
}
for(const direction of [[1,0,0],[0,-1,0],[.1,-.9,.2]]){
  const run=api=>{
    const visits=[];
    const paths=api.runoff([closed],p=>{
      visits.push(p);
      return p[1]<-.3?null:{p,n:[0,1,-1]};
    },{step:.11,spacing:.7,direction});
    return {paths,visits};
  };
  near(run(A),run(B),'runoff');
}
for(const f of [
  api=>api.field([straight],{maxSegments:0}),
  api=>api.field([closed],{maxSegments:1}),
  api=>api.field([{id:'a',points:straight},{id:'a',points:closed}]),
  api=>api.field([[[1,1,1]]]),
  api=>api.field([]).nearest([1,2]),api=>api.field([]).nearest([1,2,3],-1),
  api=>api.field([straight]).mask({outer:.1,weight:()=>NaN})(0,0,0),
  api=>api.expose([closed],()=>NaN),api=>api.expose([closed],()=>1,{maxSamples:3}),
  api=>api.runoff([closed],()=>null,{maxPaths:1}),
  api=>api.runoff([closed],()=>({p:[0,0,0],n:[0,0,0]}))
])reject(f);
report();
