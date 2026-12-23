import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/rest.mjs';
import {splats} from '../web/portcolor-pbr.mjs';
const {near,report,vec}=suite('pbr-splats');
const {M,pbr:before,curveSplats:{renderKernel:kernel}}=original.KIT;
const after=splats(I,kernel.spanShape);
function compare(name,...args){near(before[name](...args),after[name](...args),name,0);}
const frame={position:()=>[1,2,3],basis:()=>({}),localOffset:(...p)=>p,rest:[1,2,3],worldNormal:p=>p};
const data=new Float32Array(48),world={count:3,data};
const normal=[1,0,0];
assert.equal(after.splatNormal(world,0,{normal},M),normal);
compare('splatNormal',world,0,frame,M);
compare('splatNormal',{...world,gaussianHarmonics:{normals:Float32Array.of(1,2,3)}},0,frame,M);
for(const a of [[1,0,0,1,0,1],[1,0,0,.3,0,-1],...Array.from({length:30},()=>[1,...vec(2,.15),2,0,.3])]){
  const [xx,xy,xz,yy,yz,zz]=a;
  data.set([xx,xy,xz,0,yy,yz,zz],4);
  compare('splatNormal',world,0,frame,M);
  compare('splatNormal',world,0,{...frame,basis:()=>({covariance:[1,0,0,0,0,1,0,-1,0]})},M);
}
compare('restTransform',world,0,frame);
compare('restTransform',world,0,{...frame,rest:[]});
const moved={...frame,rest:[-1,2,1],localOffset:(x,y,z)=>[z,x,-y]};
compare('restTransform',world,0,moved);
data.set([1,0,0,0,3,0,1,0,.2,.9,0,kernel.tag(0)],4);
assert(kernel.spanShape(data,0,1));
for(const Type of [Float32Array,Float64Array]){
  const curveRest=new Type(48);
  curveRest.set([1,2,3,.73,0,0,1,.58,1,0,0,0,1,0,0,0]);
  const scene={...world,curveRest,curveStations:Type.of(0,0,0,0,0,-1,0)};
  compare('restTransform',scene,0,frame);
  for(const hasBands of [true,false]){
    const plan={hasBands,materials:[{}, {readBand:{}}]};
    compare('restTable',scene,plan,i=>i===0?frame:moved,i=>i===1?1:2);
  }
}
report();
