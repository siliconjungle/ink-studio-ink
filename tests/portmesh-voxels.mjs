import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portmesh_voxels} from '../build/portmesh/voxels.mjs';
import {functions as portmesh_core} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {calls,report}=suite('Turntable voxel fitting');
const B=original.KIT.turntableShape,A={},lookup=k=>k.split('.').reduce((v,k)=>v[k],original);
install({ink:k=>({portmesh_core,portmesh_voxels})[k],original:lookup,load:k=>{
  assert.equal(k,'KIT.voxelSurface.fromMask');
  return lookup(k);
},provide:(k,f)=>{if(k.startsWith('KIT.turntableShape.'))A[k.split('.').pop()]=f;}});
const check=calls(B,A);
function fails(k,...args){
  assert.throws(()=>B[k](...args),e=>{
    assert.throws(()=>A[k](...args),{name:e.name,message:e.message});
    return true;
  });
}
const bounds={min:[-1,-1,-1],max:[1,1,1]},cell=.25;
const shape=check('fromSdf',(x,y,z)=>Math.hypot(x,y,z)-.79,{bounds,cell});
check('fromSdf',()=>0,{bounds,cell:.15});
for(const f of [null,()=>NaN,()=>1])fails('fromSdf',f,{bounds,cell});
fails('fromSdf',()=>0,{bounds,cell:.0005});
check('proxy',shape);
fails('proxy',{...shape,runs:[0,2,2,1]});
check('camera',shape);
fails('camera',shape,{pitch:2});
const orth=[0,Math.PI/2,-.3].map(yaw=>{
  const camera=check('camera',shape,{yaw,width:15,height:13,pitch:.12});
  return {camera,mask:check('silhouette',shape,camera)};
});
check('fit',shape,orth,{review:true});
check('fit',shape,orth);
const expanded=orth.map(({camera,mask})=>({camera,mask:mask.slice().fill(1)}));
for(const maxGrowth of [0,1,4])check('fit',shape,expanded,{review:true,maxGrowth});
fails('fit',shape,[orth[0],orth[0]]);
fails('fit',shape,orth.map(v=>({...v,mask:v.mask.slice().fill(0)})));
const perspective=[0,Math.PI/2,.765].map((yaw,i)=>{
  const view=original.CameraLens.matrix(original.CameraLens.orbitPose(yaw,i===2?.4:0,4,[0,0,0]));
  const raw={view:Float64Array.from(view),width:17,height:15,tangent:.4,ortho:false,clipNear:.1,clipFar:8};
  const camera=check('perspectiveCamera',raw);
  check('perspectiveCamera',raw,{position:[1,.1,0],matrix:[0,0,1,0,1,0,-1,0,0]});
  fails('perspectiveCamera',{...raw,ortho:true});
  fails('perspectiveCamera',raw,{matrix:Array(9).fill(1)});
  const occluderDepth=Array.from({length:255},(_,j)=>[null,Infinity,1,3.5,4,5,8][j%7]);
  check('observe',shape,camera,{occluderDepth,depthBias:.02});
  check('silhouette',shape,camera,{occluderDepth});
  return {camera,mask:check('observe',shape,camera).mask,occluderDepth,
    openings:[{id:'aperture',rect:[5,4,3,4]}]};
});
check('fit',shape,perspective,{review:true});
check('fit',shape,perspective,{maxGrowth:0});
for(const [eye,near,far] of [[[0,0,0],.1,.7],[[0,0,3],2.7,3.2],[[1,1,2],.1,5]]){
  const view=original.CameraLens.matrix({eye,right:[1,0,0],up:[0,1,0],back:[0,0,1]});
  check('observe',shape,{...perspective[0].camera,view,clipNear:near,clipFar:far});
}
check('fit',shape,[orth[0],perspective[1]],{review:true});
fails('observe',shape,perspective[0].camera,{occluderDepth:[]});
fails('silhouette',shape,{});
fails('fit',shape,[orth[0],{...perspective[1],openings:[{}]}]);
report();
