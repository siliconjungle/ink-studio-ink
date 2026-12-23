import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {sections} from '../web/geometry-sections.mjs';
import * as module from '../build/geometry/sections.mjs';

const {near,vec,number,report}=suite('Swept profiles against planes and affine elliptical cylinders');
const P=original.KIT.procedural,A=P.geometry,B=sections(module,P.data);
const frame={R:[1,0,0,0,1,0,0,0,1],t:[0,0,0]},span=[-.25,.5];
const square=[[-1,-1],[1,-1],[1,1],[-1,1]];
const notch=[[-1,-1],[1,-1],[1,1],[.3,1],[.3,-.4],[-.3,-.4],[-.3,1],[-1,1]];
const circle=Array.from({length:32},(_,i)=>[Math.cos(i*.196),Math.sin(i*.196)]);
const plane={normal:[0,0,1],point:[0,0,.5]};
const cylinder={origin:[0,0,-1],cosine:[.88,0,0],sine:[0,.92,0],axis:[0,0,2]};
const base={outline:square,frame,span,plane,cylinder};
function compare(spec){
  near(A.profilePlaneSection(spec),B.profilePlaneSection(spec),'ordered crossings',0);
  const a=A.profileCylinderSection(spec),b=B.profileCylinderSection(spec);
  near(a.bands,b.bands,'merged bands',0);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.bands));
  for(const band of b.bands)assert.ok(Object.isFrozen(band.min)&&Object.isFrozen(band.max));
  const stations=[0,.25,.5,.75,1,-1e-12,-1.5,3.2,...a.bands.flatMap(band=>[band.min[0],band.max[0]]),
    ...Array.from({length:63},(_,i)=>i/63)];
  for(const u of stations)near(a.at(u),b.at(u),'station '+u,0);
  assert.throws(()=>b.at(NaN),/finite chart station/);
}
const skew={R:[1,.12,-.34,0,.72,.4,.2,.08,-1.2],t:[.12,-.31,.15]};
for(const outline of [square,notch,notch.slice().reverse(),circle]){
  for(const frame of [base.frame,skew]){
    compare({...base,outline,frame});
    compare({...base,outline,frame,plane:{normal:[1,1,0],point:[-.01,.01,1]},
      cylinder:{...cylinder,origin:[-1,.1,.1],axis:[2,0,0],cosine:[0,.07,0],sine:[0,0,.23]}});
    compare({...base,outline,frame,cylinder:{...cylinder,origin:[2.1,0,0],cosine:[-1.5,0,0]}});
  }
}
for(let i=0;i<48;i++){
  const outline=i%2?square:notch;
  const shape={origin:vec(),cosine:vec(),sine:vec(),axis:vec(3,3)};
  const plane={point:vec(),normal:vec()};
  compare({...base,outline,frame:i%3?skew:frame,cylinder:shape,plane,tolerance:Math.abs(number(.01))});
}

function invalid(key,options){
  let message;
  try{A[key](options);}catch(error){message=error.message;}
  assert.ok(message);
  assert.throws(()=>B[key](options),error=>error.message===message);
}
for(const spec of [null,{outline:[null,null,null]},{outline:[[0,0],[1,0],[2,0]]},{span:[1,0]},
  {frame:{...frame,R:Array(9).fill(0)}},{cylinder:{...cylinder,axis:[1,0,0]}}])
  invalid('profileCylinderSection',spec?{...base,...spec}:undefined);
for(const spec of [{plane:null},{plane:{...plane,normal:[0,0,0]}},{span:[1,0]},{tolerance:Infinity},
  {frame:{...frame,R:Array(9).fill(1e308)}}])invalid('profilePlaneSection',{...base,...spec});
report();
