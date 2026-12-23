import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {plans} from '../web/geometry-plans.mjs';
import {functions as I} from '../build/geometry/plans.mjs';
import {functions as J} from '../build/geometry/prisms.mjs';

const {near,vec,number,report}=suite('Convex plans, height prisms, swept clearance and elevation frames');
const A=original.KIT.procedural,B=plans(I,J,A.data);
const square=[[-1,-1],[1,-1],[1,1],[-1,1]];
const ring=(n,r=1,x=0,z=0)=>Array.from({length:n},(_,i)=>[x+r*Math.cos(2*Math.PI*i/n),z+r*Math.sin(2*Math.PI*i/n)]);
function compare(method,...args){
  const [a,b]=[A,B].map(p=>(p.geometry[method]??p.routes[method])(...args));
  near(a,b,method,0);
  return b;
}
for(let n=3;n<=21;n++){
  const points=ring(n,1.7,number(3),number(3));
  const face=n%2?points:points.slice().reverse();
  compare('intersectConvexPlans',face,square);
  compare('intersectConvexPlans',[...square,square[0]],[...face,face[0]]);
  const cloud=[...face,...face.slice(0,2),...Array.from({length:14},()=>vec(2,3))];
  for(const options of [{},{margin:.24},{margin:.13,maxSides:7},{maxSides:5}]){
    const footprint=compare('convexFootprint',cloud,options);
    assert.ok(Object.isFrozen(footprint)&&Object.isFrozen(footprint[0]));
  }
  const lower=face.map(([x,z])=>[x,.12*x-.4*z,z]);
  const upper=face.map(([x,z])=>[x,.21*x-.2*z+3,z]);
  compare('heightPrismPlanes',{lower,upper});
  for(const miterLimit of [Infinity,1,1.22]){
    const contour=compare('convexPerimeter',face,{offset:.12,below:.04,above:.27,drift:[.3,-.15],miterLimit});
    assert.ok(Object.isFrozen(contour)&&Object.isFrozen(contour.planes));
    for(let i=0;i<contour.planes.length;i++){
      const plane=contour.planes[i];
      if(plane.bevel)assert.equal(plane.a,contour.planes[i+1].a);
    }
  }
}
const pose={R:[.8,.12,-.6,.2,.9,-.1,.6,-.28,.8],t:[.3,1.2,-.6]};
for(const options of [{},{offset:.23,below:.4,above:.73,miterLimit:1.1}]){
  const [a,b]=[A,B].map(p=>p.geometry.inclinedPerimeter(square,pose,options));
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.frame));
  for(const key of ['raw','poly','sections'])near(a[key],b[key],key,0);
  near(a.frame.speed,b.frame.speed,'speed',0);
  for(let i=0;i<120;i++){
    const p=vec(3,3),q=vec(3,3),grade=Math.abs(number(2))+.01;
    near(a.project(p),b.project(p),'project',0);
    near(a.lift(p,q[1]),b.lift(p,q[1]),'lift',0);
    near(a.frame.project(p),b.frame.project(p),'frame.project',0);
    near(a.frame.lift(p),b.frame.lift(p),'frame.lift',0);
    near(a.frame.grade(grade),b.frame.grade(grade),'grade',0);
    near(a.allows([p]),b.allows([p]),'clear sample',0);
    near(a.allows([p,q],.05),b.allows([p,q],.05),'clear segment',0);
  }
  near(a.frame.prismFootprint(square,-1,3,{margin:.2,maxSides:8}),
    b.frame.prismFootprint(square,-1,3,{margin:.2,maxSides:8}),'swept prism',0);
}
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
const flat=[[0,0],[1,0],[2,0]],concave=[[-1,-1],[1,-1],[.25,0],[1,1],[-1,1]];
for(const invalid of [[],flat,concave,[[1,2],[1,1],[NaN,1]]]){
  reject(p=>p.geometry.intersectConvexPlans(square,invalid));
  reject(p=>p.geometry.convexPerimeter(invalid));
}
const lower=square.map(([x,z])=>[x,0,z]),upper=square.map(([x,z])=>[x,1,z]);
for(const pair of [{},{lower,upper:lower},{lower,upper:upper.map((p,i)=>i?p:[p[0],2,p[2]])},
  {upper,lower:upper},{lower:upper,upper:lower}])reject(p=>p.geometry.heightPrismPlanes(pair));
reject(p=>p.geometry.inclinedPerimeter(square,{R:[1,0,0,0,0,1,0,1,0],t:[0,0,0]}));
reject(p=>p.geometry.inclinedPerimeter(square,pose).allows([]));
reject(p=>p.routes.convexFootprint(flat));
reject(p=>p.routes.elevationFrame({drift:[1,2]}).grade(-1));
reject(p=>p.routes.elevationFrame({drift:[1,2]}).prismFootprint(square,2,1));
report();
