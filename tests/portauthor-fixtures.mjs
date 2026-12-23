import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/fixtures.mjs';
import {installFixtures} from '../web/portauthor-fixtures.mjs';

const K=original.KIT,A=K.authoring,G=K.sceneGraph;
const {near,report}=suite('authoring live light mounts and delivery helpers');
const pending=new Set();
const api=installFixtures(I,K,original.AreaLights,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.');
  const ref=name?A[domain][name]:A[domain];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,name!=='read');
  pending.add(name??domain);
});
function check(name,...args){
  const group=['read','collect'].includes(name)?'deliveryHelpers':'constructionLights';
  const fn=api[group][name];
  let expected;
  try{expected=A[group][name](...args)}catch(error){
    assert.throws(()=>fn(...args),{name:error.name,message:error.message},name);
    return;
  }
  const actual=fn(...args);
  assert.deepEqual(actual,expected,name);
  near(expected,actual,name,0);
  pending.delete(name);
  return actual;
}
for(const helper of [null,{}, {point:[0,1,0]}, {socketId:'cap'}, {collisionRef:'mesh/roof',markerId:'tip'},
  {point:[1e8,-1e8,0],markerId:'sign'}, {point:[Infinity,0,0]}, {socketId:'constructor'},
  {collisionRef:' '},{collisionRef:1},{point:[0,'x',0]},{collisionRef:'x'.repeat(513)}])check('read',helper);
check('read',{}, {top:{}});
const point={position:[0,1,2],direction:[0,1,0]};
const instances=new Map([['gate',{instance:{prefab:'arch'},solids:['cap'],meshes:new Map([['post',{object:'post'}]]),
  origin:[1,2,3],resolved:{points:{top:point}}}]]);
const meshPlacements=new Map([['post',G.transform({position:[1,2,-1]})]]);
const hidden={meshes:new Set(),instances:new Set(),solids:new Set()};
const base={id:'street',solids:[{id:'cap',part:'arm',at:[1,2,3],sockets:{lamp:{p:[1,0,1]}},
  deliveryHelper:{socketId:'lamp'}}],topologyMeshes:{
  post:{points:{top:point},deliveryHelper:{point:[.2,0,0]}},
  planter:{label:'Pot',pivot:[0,2,0],deliveryHelper:{markerId:'base'}}}};
assert.equal(check('collect',base,{instances,meshPlacements}).length,3);
hidden.meshes.add('post');
assert.equal(check('collect',base,{instances,meshPlacements},hidden).length,2);
hidden.meshes.clear();
const emitter={size:[1,2],intensity:3,volumeIntensity:1};
const world=at=>({kind:'world',at}),mount=world([.5,1,2]),aim=world([0,0,0]);
const lamp={mount,aim,emitter,up:[0,0,1]};
const scene={...base,constructionLights:{
  sun:lamp,
  wall:{mount:{kind:'plane',at:[1.3,2],snapGrid:true,height:4},direction:[0,1,0],emitter},
  street:{mount:{kind:'solid-socket',object:'cap',id:'lamp'},aim,emitter},
  joint:{mount:{kind:'bone',part:'arm'},aim,emitter},
  sign:{mount:{kind:'instance',instance:'gate'},aim:{kind:'object-point',object:'post',id:'top'},emitter},
  marker:{mount,aim:mount,emitter},
  spot:{mount:{kind:'object-point',instance:'gate',id:'top'},emitter,direction:[2,-3,.4]}
}};
check('prepare',base);
for(const bad of [{mount},{...lamp,direction:[0,0,0]},{...lamp,mount:{kind:'bone',part:'other'}},
  {...lamp,up:[1,NaN,3]},{...lamp,emitter:{...emitter,id:'bad'}}])
  check('prepare',{...base,constructionLights:{x:bad}},{},instances,meshPlacements);
const prepared=check('prepare',scene,{},instances,meshPlacements,[{id:'prior',at:[0,1,0],size:[1,1]}]);
assert.equal(prepared.rows.length,7);
function animate(lights){
  const rig={names:['arm'],has:id=>id==='arm',M:new Float64Array([1,0,0,0,1,0,0,0,1,1,2,3])};
  const model={anim:{rig}},joints={arm:[1,0,-1]};
  const blocked={meshes:new Set(),instances:new Set(),solids:new Set()};
  lights.bind(model,prepared,{hidden:blocked,joints});
  assert.ok(Object.isFrozen(model.constructionLights));
  const frame=()=>({rows:model.constructionLights.inspect(),values:model.areaLights.map(row=>[
    row.at(),row.normal(),row.up(),row.intensity(.25),row.volumeIntensity(.5)])});
  const frames=[frame()];
  blocked.meshes.add('post');
  blocked.solids.add('cap');
  rig.M[10]=-4;
  frames.push(frame());
  blocked.instances.add('gate');
  delete model.anim;
  frames.push(frame());
  return frames;
}
const expected=animate(A.constructionLights),actual=animate(api.constructionLights);
assert.deepEqual(actual,expected);
near(expected,actual,'bind',0);
pending.delete('bind');
const timed={rows:[{...prepared.rows[0],emitter:{...emitter,intensity:t=>10*t}}]},model={};
api.constructionLights.bind(model,timed);
assert.equal(model.areaLights[0].intensity(.3),3);
check('bind',{},undefined);
for(const request of [{id:'sun'},{id:'sun',fixture:null},{id:'sun',fixture:lamp},{id:'new',fixture:lamp},
  {id:'bad id'},{id:'mount',fixture:lamp,parent:world([1,2,3])}])
  check('plan',scene,{},request);
assert.ok(check('plan',{id:'set',solids:[]},{},{id:'top',fixture:lamp,parent:world([0,2,0])}).report.changed);
function pose(frame,...args){
  try{return frame(...args)}catch(e){return {name:e.name,message:e.message}}
}
const entities={a:{parameters:{transform:{position:[1,2,3],rotation:[.2,.5,-.8],scale:[2,-1,1]}}},
  b:{parent:'a',parameters:{transform:{position:[2,1,0],rotation:.25}}},
  bad:{parameters:{transform:{scale:0}}},c:{parent:'c',parameters:{}}};
for(const key of [null,'a','b','c','bad','missing']){
  const expected=pose(A.worldFrame,{entities},key),actual=pose(api.worldFrame,{entities},key);
  near(expected,actual,'world frame',0);
  assert.deepEqual(actual,expected);
}
for(const align of ['surface','normal','upright','unknown']){
  const calls=[];
  const source={read:key=>{calls.push(key);return key==='a'?{...entities.a,anchor:{align}}:entities[key]}};
  const resolveAnchor=anchor=>{
    calls.push(anchor.align);
    return {p:[.25,0,5],n:[.25,.5,-1],tangent:[0,1,0],bitangent:[.5,0,1]};
  };
  for(const options of [{resolveAnchor},{}]){
    const expected=pose(A.worldFrame,source,'b',options),before=calls.splice(0);
    const actual=pose(api.worldFrame,source,'b',options);
    assert.deepEqual(before,calls.splice(0));
    assert.deepEqual(actual,expected);
    near(expected,actual,'anchored world frame',0);
  }
}
pending.delete('worldFrame');
assert.deepEqual([...pending],[]);
report();
