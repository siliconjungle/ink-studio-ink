import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portmesh_core} from '../build/portmesh/core.mjs';
import {functions as portmesh_model} from '../build/portmesh/model.mjs';
import {install} from '../web/portmesh.mjs';

const {calls,near,report}=suite('Model export');
const B=original.KIT.model,A={},lookup=k=>k.split('.').reduce((v,k)=>v[k],original);
install({ink:k=>({portmesh_core,portmesh_model})[k],original:lookup,load:k=>{
  assert(k.startsWith('KIT.procedural.'),k);
  return lookup(k);
},provide:(k,f)=>{if(k.startsWith('KIT.model.'))A[k.split('.').pop()]=f;}});
const check=calls(B,A);
function fails(k,...args){
  assert.throws(()=>B[k](...args),e=>{
    assert.throws(()=>A[k](...args),v=>v.name===e.name&&v.message===e.message&&v.code===e.code);
    return true;
  });
}
const mesh={pos:new Float32Array([0,0,0,1,0,0,0,1,0,1,1,0]),tri:new Uint16Array([0,1,2,1,3,2]),
  vcol:[1,1,1,0,0,0,1,0,1,1,1,1],mats:[{name:'test',rgb:[1,0,1]}],tmat:[0,0],uvs:[[0,0],[1,1]]};
const geo=check('fromMesh',mesh,{name:'quad'});
check('fromMesh',{...mesh,vcol:null,pos:[1,2],cornerNormals:[]},{closed:true});
const doc=original.KIT.meshTopology.fromIndexed({id:'tile',positions:mesh.pos,indices:mesh.tri,
  normals:[0,0,1,0,0,1,0,0,1,0,0,1],materials:['left','right'],faceMaterials:[0,1]});
check('fromTopology',doc,{materials:[{id:'left',name:'custom'}]});
const more=structuredClone(doc);
for(const f of more.faces)for(const c of f.corners)c.attributes={'uv/1':[.3,.4]};
check('fromTopology',more);
fails('fromTopology',{id:'empty',vertices:[],faces:[]});
const flat=(...args)=>[args[0].name,args.length,args[1],args[2]?.length,'attachments' in args[0]];
check('mapModelMeshes',{name:'test',attachments:[{name:'a'},,{name:'b'}]},flat);
check('mapModelMeshes',geo,flat);
const clip={name:'walk',duration:.135,fps:25,pose:t=>t+1};
check('sampleClips',[clip,{...clip,fps:undefined}],(pose,t,dt)=>[pose(t),t,dt]);
fails('sampleClips',[{...clip,fps:241}],()=>[]);
const bounds={min:[-1,-1,-1],max:[1,1,1]},sphere=(x,y,z)=>Math.hypot(x,y,z)-.63;
const surfaces=[];
for(const method of ['auto','dualContour','surfaceNets','tetrahedra','adaptive']){
  const args=[sphere,{bounds,resolution:.35,method}];
  let expected;
  try{expected=B.fromSdf(...args);}catch{fails('fromSdf',...args);continue;}
  near(expected,A.fromSdf(...args),method);
  surfaces.push(method);
}
assert(surfaces.includes('auto')&&surfaces.includes('tetrahedra'));
function fieldSample(api){
  const coords=[];
  const field={lo:bounds.min,hi:bounds.max,radius:.63,sd(x,y,z){
    if(coords.length<180)coords.push([x,y,z]);
    return Math.hypot(x,y,z)-this.radius;
  }};
  const result=api.fromSdf(field,{resolution:.45});
  return {coords,result};
}
near(fieldSample(B),fieldSample(A));
for(const args of [[null],[sphere,{bounds,resolution:.01}],[()=>1,{bounds,resolution:.5}],
  [()=>0,{bounds}],[sphere,{bounds,method:'other'}]])fails('fromSdf',...args);
const field={sdf:sphere,surfaceAt:(x,y,z)=>({tag:x>0?'left':'right',distance:sphere(x,y,z),material:'paint'})};
const sculpt={modelSource:()=>({field,parts:[],palette:[[30,255,123]],maskNames:['edge']}),
  materialAt:()=>({r:[0],em:true,opacityAt:()=>.6,a:.45,model:{roughness:.7},
    paintFinishSample:[11,1,.8,.6,31,.7,.1,0,0,0,.2,.1,.4]})};
const cage=B.cageSource(sculpt),cast=A.cageSource(sculpt);
for(const pt of [[.64,0,0],[-.5,.2,0]]){
  near(cage.sampleSurface(pt,[1,0,0]),cast.sampleSurface(pt,[1,0,0]));
  near(cage.partAt(pt),cast.partAt(pt));
}
const blank={modelSource:()=>({parts:[]})};
fails('cageSource',blank);
check('fromSculpt',blank);
fails('fromSculpt',sculpt,{guides:[{}]});
function baked(api){
  const {sampleSurface,tagAt,...data}=api.fromSculpt(sculpt,{fur:false,topology:{points:geo.points,faces:[[0,1,3,2]]}});
  return {data,tags:geo.points.map(tagAt),sample:sampleSurface([.66,0,0],[1,0,0])};
}
near(baked(B),baked(A));
const topology=B.fromSdf(sphere,{bounds,resolution:.46});
function simplified(api){
  const {sampleSurface,tagAt,...data}=api.fromSculpt(sculpt,{fur:false,topology,simplifyTopology:true,targetTriangles:10});
  return data;
}
near(simplified(B),simplified(A));
const changed=[];
const attachments=[];
A.mapModelMeshes({attachments},(...args)=>{
  changed.push(args.length);
  if(args.length===1)attachments.push({name:'extra'});
});
assert.deepEqual(changed,[1,3]);
const identity=[1,0,0,0,1,0,0,0,1];
const rigged={points:geo.points,faces:geo.faces,partTags:['left','right','left','right'],
  attachments:[{points:[[.5,0,0]],skinAnchors:[{indices:[0,1],barycentric:[.5,.5]}]}]};
const part={ids:[1],height:.8,pivot:[0,0,0],axis:[0,1,0],first:0,A:identity,t:[0,0,0],
  skin:{n:2,cells:[[0,.2,0],[0,.6,0]],weightsAt:pt=>[0,1,pt[1]*.5]}};
const puppet={order:['root'],parts:{root:{...part,parent:null}},clear(){},flush(){},bones:Array(24).fill(1)};
check('fromPuppet',rigged,puppet,{tags:{left:'root',right:'root'},clips:[clip]});
fails('fromPuppet',rigged,puppet);
const creature={modelWeights:tag=>[[tag,1]],modelJoint:name=>({parent:name==='right'?'left':null}),
  modelFrame:t=>({left:[...identity,t,0,0],right:[...identity,0,t,0]})};
const weightZones=[{a:'left',b:'right',center:[.5,0,0],axis:[1,0,0],radius:1.2}];
check('fromCreature',rigged,creature,{weightZones,clips:[{...clip,pose:null}]});
fails('fromCreature',rigged,creature,{parents:{left:'right'}});
fails('fromCreature',rigged,creature,{weightZones:[{}]});
report();
