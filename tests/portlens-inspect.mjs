import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as inspect} from '../build/portlens/inspect.mjs';
import {functions as composite} from '../build/portlens/composite.mjs';
import {functions as targets} from '../build/portlens/targets.mjs';
import {installInspection} from '../web/portlens.mjs';
const {near,report}=suite('Inspection anchors, projection, layout, glyphs and composite');
const api={},ref=original.KIT.inspection,load=p=>p.split('.').reduce((v,k)=>v[k],original);
installInspection({ink:key=>({inspect,composite,targets})[key.slice(9)],load,provide(path,fn){
  const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');assert(!api[name]);api[name]=fn;
}});
assert.equal(Object.keys(api).length,8);
const compare=(key,...args)=>near(ref[key](...args),api[key](...args),key,0);
function bad(key,...args){
  let error;
  try{ref[key](...args);}catch(e){error=e;}
  assert(error,key);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
const matrix=new Float32Array([0,-1,0,1,0,0,0,0,1,3,4,5]);
const world={count:2,data:new Float32Array(32),anim:{rig:{M:matrix,bid:[0,0]},bones:matrix},
  renderMetadata:{objects:[null,'a'],objectIds:[1,1]},
  sceneGraph:{has:id=>id==='a',frame:()=>({visible:true,matrix}),toWorld:(_,p)=>p}};
world.data[16]=1;
for(const spec of [{part:0,point:[1,2,3]},{bone:0},{part:1},{node:'a',halfSize:[1,2,3]},{node:'b'},
  {splat:2},{splat:0},{selector:{object:'a'}},{selector:{tag:'x'}}])compare('anchor',spec,{world,time:0});
bad('anchor',{part:-1},{world});bad('anchor',{node:'a',halfSize:[0,-1,1]},{world});
const camera={view:[1,0,0,0,0,1,0,0,0,0,1,0,.1,0,-3,1],eye:[0,0,3],tangent:.65,aspect:1.5,depthRange:[.1,10]};
for(const ortho of [false,true]){
  const a=ref.projector({...camera,ortho}),b=api.projector({...camera,ortho});
  for(const p of [[0,0,0],[0,0,3],[0,0,-400],new Float32Array([.2,.4,.8])])near(a(p),b(p),'project',0);
}
bad('projector',{});
const definition={targets:[
  {id:'A',at:[0,0,0],label:'X',detail:'λ',magnify:true,ripple:{chars:'Xλ',cell:4,width:25}},
  {id:'B',at:[1,.1,0],label:'B',style:{color:'#ff2299',scale:2,width:1.5},ripple:false,coverage:.6,probes:[[0,0,0]]},
  {id:'hidden',at:[0,0,0],coverage:0},{id:'off',at:[20,0,0]},{id:'behind',at:[0,0,3]},
  {id:'back',at:[0,0,0],normal:[0,0,-1]},{id:'absent',at:{splat:50}}],glyphs:{λ:['###',' # ','##']}};
compare('prepare',false);compare('prepare',definition);
bad('prepare',{targets:[{at:[0,0,0],id:'a',style:{scale:1.5}}]});
const settings=api.prepare(definition);
assert.equal(settings,api.prepare(definition));
const context={world,camera,width:48,height:32,time:.12,focus:'B'};
compare('plan',settings,context);compare('plan',null,context);
const plan=ref.plan(settings,context);
assert.equal(plan.targets.length,2);
const fa=ref.font(settings),fb=api.font(settings);
assert.equal(fb,api.font(settings));assert.deepEqual([...fa],[...fb]);
bad('font',{targets:[],glyphs:{foo:['#']}});
for(const item of plan.targets){
  compare('labels',item,fa);compare('visibility',item);compare('visibility',item,(x,y)=>x*y);
}
const rgb=Uint8Array.from({length:48*32*3},(_,i)=>i*29);
for(const alpha of [undefined,Uint8Array.from({length:48*32},(_,i)=>i*7)]){
  const frame={w:48,h:32,rgb,alpha},copy=rgb.slice();
  compare('compose',frame,plan,settings,(x,y)=>x+y);
  assert.deepEqual(rgb,copy);
}
report();
