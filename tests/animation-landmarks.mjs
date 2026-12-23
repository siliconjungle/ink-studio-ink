import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/landmarks.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as R} from '../build/animation/rig.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as S} from '../build/animation/surface.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {surfaces} from '../web/animation-surface.mjs';
import {installLandmarks} from '../web/animation-landmarks.mjs';
import {functions as portfield_draw} from '../build/portfield/draw.mjs';
import {functions as portfield_track} from '../build/portfield/track.mjs';
import {functions as sceneCore} from '../build/portscene/core.mjs';
import {installDraw} from '../web/portfield-draw.mjs';
import {scene} from '../web/portscene-mesh.mjs';

const {near,vec,report}=suite('Tracked landmarks, planar Jacobians, oblique charts, normals and splat covariance');
const A=original.KIT.procedural.motionDeformation,foot=original.SplatFootprints,deform=deformation(D,math(G));
Object.assign(deform,surfaces(S,R,T,D,deform,foot.setFrames));
const modules={portfield_draw,portfield_track},services=new Map();
installDraw({ink:name=>modules[name]??{},provide:(name,fn)=>services.set(name,fn)},{});
services.set('KIT.procedural.sceneGraph.mesh',scene(sceneCore,{}).A.mesh);
const load=path=>{
  if(services.has(path))return services.get(path);
  const value=path.split('.').reduce((item,key)=>item[key],original);
  assert.notEqual(typeof value,'function',path);
  return value;
};
const methods=new Map(),prefix='KIT.procedural.motionDeformation.';
installLandmarks({ink:name=>{assert.equal(name,'animation_landmarks');return I;},load,
  provide(path,fn,options){assert.ok(!options?.partial,path);methods.set(path,fn);}},deform);
const B=Object.fromEntries([...methods].map(([name,fn])=>[name.slice(prefix.length),fn]));
assert.equal(B.map3D,methods.get('KIT.deform.motion'));
assert.equal(A.map3D,original.KIT.deform.motion);

const base={from:[[0,0],[1,0],[0,1],[1,1]],to:[[-.3,0],[1,.7],[.5,1.5],[1.1,.8]]};
const chart={origin:[.34,.25,-.4],u:[.85,-.44,1],v:[.3,1.1,-.17]};
for(const n of [0,1,2,4,12,33,128]){
  const control={from:Array.from({length:n},()=>vec(2,3)),to:Array.from({length:n},()=>vec(2,3))};
  if(n)control.to[0]=Float32Array.from(control.to[0]);
  const a=A.map2D(control),b=B.map2D(control);
  assert.equal(b.count,n);
  const points=[...control.from.slice(0,8),...Array.from({length:16},()=>vec(2,4))];
  if(n)for(const delta of [1e-14,1e-12,1e-10,1e-8])points.push([control.from[0][0]+delta,control.from[0][1]]);
  for(const p of points){
    near(a(p),b(p),'planar');
    near(a.jacobian(p),b.jacobian(p),'planar derivative');
  }
  for(const config of [{},{chart},{chart:{u:[0,.25,-.3],v:[0,0,.5]}}]){
    const left=A.map3D(control,config),right=B.map3D(control,config);
    for(let i=0;i<16;i++){
      const p=vec(3,3);
      near(left(p),right(p),'world position');
      near(left.jacobian(p),right.jacobian(p),'world derivative');
    }
  }
}
for(const api of [A,B]){
  for(const config of [{}, {from:[],to:[[1,2]]},{from:[[0,0],[0,1e-6]],to:[[0,0],[1,2]]},
    {from:[[1e6+.1,1]],to:[[0,0]]},{from:[[0,0]],to:[[0,NaN]]},
    {from:Array(129).fill([0,0]),to:Array(129).fill([1,1])}])assert.throws(()=>api.map2D(config),RangeError);
  for(const u of [[0,0,0],[0,1,0],[1e-9,2,0],[1e9,0,0],[1,NaN,0]])
    assert.throws(()=>api.map3D(base,{chart:{u}}),RangeError);
  api.visitBudget(62500,{count:128});
  assert.throws(()=>api.visitBudget(62501,{count:128}),RangeError);
  assert.throws(()=>api.splats({count:1,data:[],anim:{}},[],base),TypeError);
  assert.throws(()=>api.splats({count:2,data:new Float32Array(32)},[1,1],base),RangeError);
}
const cloud={count:25,data:Float32Array.from(vec(16*25)),splatFootprints:foot.layout(25,[],undefined,Float32Array.from(vec(6*25)))};
cloud.rest=cloud.data;
const ids=[0,1,9,12,24],expected=A.splats(cloud,ids,base,{chart}),actual=B.splats(cloud,ids,base,{chart});
near(expected.data,actual.data,'moved splats');
near(expected.splatFootprints.frames,actual.splatFootprints.frames,'brush frames');
assert.notEqual(actual.data,cloud.data);
assert.equal(actual.rest,actual.data);
near(expected.data,B['operations.scene%2EmotionSplats.run']({source:cloud,ids,control:base,options:{chart}}).value.data,
  'splats operation');
for(const n of [3,258,513]){
  const source={pos:Float32Array.from(vec(n*3)),tri:Uint32Array.from({length:n},(_,i)=>i),
    uvs:Float32Array.from(vec(n*2))};
  if(n!==513)source.normals=Float32Array.from(vec(n*3));
  for(const options of [undefined,{chart}]){
    const a=A.mesh(source,base,options),b=B['operations.geo%2EmotionMesh.run']({source,control:base,options}).value;
    assert.notEqual(b.pos,source.pos);
    near(a,b,'mesh '+n,0);
  }
}
const observations=[{time:0,regions:[{id:1,center:[.4,1.2]}]},{time:.25,regions:[{id:1,center:[2,.7]}]},
  {time:.5,regions:[]},{time:1.1,regions:[{id:1,center:[.75,2]}]}];
const bindings=[{id:'nose',track:1,rest:[0,1],hold:.15,offset:[.2,0]},{id:3,rest:[5,5]}];
const a=A.track(observations,bindings),b=B.track(observations,bindings);
const run=B['operations.motion%2Elandmarks.instantiate']();
for(const time of [-1,0,.125,.25,.45,.5,.55,.65,1.15]){
  near(a.sample(time),b.sample(time),'observed');
  near(a.sample(time),run({observations,bindings,options:{}},{time}),'tracked operation');
  run.clear();
  near(a.sample(time),run({observations,bindings,options:{time}},{time:4}),'tracked override');
}
report();
