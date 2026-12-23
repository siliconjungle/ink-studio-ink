import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {hermite} from '../web/geometry-hermite.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as I} from '../build/geometry/hermite.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';

const {near,calls,random,vec,report}=suite('Constrained Hermite fitting, crossing probes, winding and mesh groups');
const P=original.KIT.procedural,A=P.geometry.hermite;
const B=hermite(I,proceduralMesh(M,kitMesh(M,F,L),P.transforms.local,P.data).builder);
const check=calls(A,B),bounds={min:[-1,-1,-1],max:[1,1,1]};
near(A.edges,I.edges(),'incident edge order',0);
for(const method of ['surfaceNets','dualContour']){
  for(const hits of [
    [{p:[.2,1,0],n:[0,1,0]}],
    [{p:[.25,0,0],n:[1,0,0]},{p:[-.25,0,0],n:[-1,0,0]}],
    [{p:[1,1,1],n:[0,0,0]}],
    [{p:[1,1,1],n:[1,1,1]},{p:[1,0,0],n:[-1,.01,1]}],
    [{p:[0,0,.8],n:[1,0,0]},{p:[-1,1,0],n:[1,.001,0]}],
    [{p:[-1,-1,1],n:[1,1,0]},{p:[1,1,1],n:[.1,1,0]},{p:[1,0,-1],n:[.1,.1,1]}]
  ])check('fit',hits,bounds,method);
  for(let i=0;i<128;i++){
    const records=Array.from({length:i%12+1},()=>({p:vec(),n:vec()}));
    const fit=check('fit',records,bounds,method);
    for(const v of fit.point)assert.ok(Math.abs(v)<=1.00000000000001);
  }
}
function trace(api,a,b,normal,refine,axis,field){
  const log=[];
  const sample=(...p)=>{log.push(['field',...p]);return field(...p);};
  const evaluate=normal&&((...p)=>{log.push(['normal',...p]);return normal(...p);});
  const hit=api.crossing(sample,a,b,field(...a),field(...b),{bounds,normal:evaluate,refine,epsilon:.014,axis});
  return {log,hit};
}
for(const axis of [0,1,2]){
  const implicit=(...p)=>p[axis]**3-.4;
  for(const normal of [undefined,(x,y,z)=>[x,y,z],()=>[0,0,0],()=>[0,1e-11,0]]){
    for(const refine of [0,1,2,8]){
      const a=vec(),b=a.slice();
      a[axis]=1;
      b[axis]=-1;
      for(const args of [[a,b,normal,refine,axis,implicit],[b,a,normal,refine,axis,implicit],
        [a,b,normal,refine,axis,(...p)=>p[axis]-1],[a,b,normal,refine,axis,(...p)=>p[axis]]]){
        near(trace(A,...args),trace(B,...args),'callback order');
      }
    }
  }
}
for(const n of [null,[],[NaN,0,0],[1,2,3,4],new Float32Array(3)]){
  for(const api of [A,B])assert.throws(()=>trace(api,bounds.min,bounds.max,()=>n,1,0,x=>x),
    {message:'Surface normal callback must return a finite vector'});
}
for(let k=0;k<128;k++){
  const points=Array.from({length:7},()=>vec()),normals=points.map(()=>vec());
  const face=[4,0,2,6],tri=face.slice(0,3);
  assert.notEqual(check('trianglesFor',tri),tri);
  check('trianglesFor',face,points);
  const triangles=check('trianglesFor',face,points,normals);
  if(k%4===0)check('meshFor',points,normals,[...triangles,[4,4,4]],{owner:'block',material:'stone'});
}
check('meshFor',[],[],[],{});
report();
