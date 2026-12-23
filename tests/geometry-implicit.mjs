import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {implicit} from '../web/geometry-implicit.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as I} from '../build/geometry/implicit.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';

const {near,report}=suite('Marching tetrahedra, all sign masks, streamed normals, column sampling and refinement');
const P=original.KIT.procedural,A=P.geometry;
const B=implicit(I,P.data,proceduralMesh(M,kitMesh(M,F,L),P.transforms.local,P.data).builder);
const cube={min:[0,0,0],max:[1,1,1]},bounds={min:[-1,-1,-1],max:[1,1,1]};
function replay(field,box,options,stream=true,columns=false){
  function run(api){
    const log=[];
    const sample=p=>{log.push(['field',...p]);return field(...p);};
    const params={...options};
    if(columns)params.prepareColumn=(x,z)=>{
      log.push(['column',x,z]);
      return y=>{log.push(['height',y]);return field(x,y,z);};
    };
    const emit=(a,b,c,n)=>log.push(['emit',a,b,c,n]);
    const result=stream?api.implicitTriangles(sample,box,params,emit):api.implicitSurface(sample,box,params);
    const sampling=stream?result:result.sampling;
    assert.ok(Object.isFrozen(sampling)&&Object.isFrozen(sampling.counts));
    return {log,result};
  }
  const a=run(A),b=run(B);
  near(a,b,stream?'stream':'mesh',0);
  if(stream)assert.deepEqual(b.log,a.log,'preserve signed zero normals');
}
for(let mask=0;mask<256;mask++){
  replay((x,y,z)=>mask&(1<<(x+2*y+4*z))?-1:1,cube,{resolution:1});
}
const sphere=(x,y,z)=>Math.hypot(x,y,z)-.688;
for(const stream of [false,true]){
  for(const refine of [0,2]){
    replay(sphere,bounds,{resolution:.29,edgeRefinements:refine,meta:{owner:'stone',material:'slate'}},stream);
    replay((x,y,z)=>x*y-z,bounds,{resolution:.51,edgeRefinements:refine},stream,true);
    replay((x,y,z)=>y>0?null:sphere(x,y,z),bounds,{allowMissing:true,resolution:.45,edgeRefinements:refine},stream);
    replay((x,y,z)=>x===.5?null:x-.3,cube,{resolution:1,allowMissing:true,edgeRefinements:refine},stream);
  }
}
replay((x,y,z)=>x+y+z,bounds,{resolution:1e-12,maxCells:8});
replay((x,y,z)=>x+y+z,{min:[-256,-1,-1],max:[256,0,0]},{resolution:1,maxCells:1024});
replay((x,y,z)=>x-y+z,{min:[-1e-8,-1e-8,-1e-8],max:[1e-8,1e-8,1e-8]},{resolution:1});
function reject(operation){
  function run(api){
    let calls=0;
    try{operation(api,p=>{calls++;return sphere(...p);});}catch(error){
      return {calls,name:error.name,message:error.message};
    }
    assert.fail('Expected rejection');
  }
  near(run(A),run(B),'invalid');
}
for(const options of [{maxCells:7},{maxCells:2000001},{resolution:NaN},{resolution:0},{edgeRefinements:13},
  {maxTriangles:0},{prepareColumn:null},{prepareColumn:()=>1},{resolution:.5,edgeRefinements:2,maxTriangles:2}])
  reject((api,sample)=>api.implicitSurface(sample,bounds,options));
reject(api=>api.implicitSurface(()=>NaN,cube,{resolution:1}));
reject(api=>api.implicitSurface(([x])=>x===.5?Infinity:x-.25,cube,{resolution:1,edgeRefinements:2}));
reject((api,sample)=>api.implicitTriangles(sample,bounds,{},null));
reject((api,sample)=>api.implicitSurface(sample,{min:[-1e308,0,0],max:[1e308,1,1]},{}));
report();
