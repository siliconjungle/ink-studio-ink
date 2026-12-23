import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/review.mjs';
import {installReview} from '../web/portauthor-review.mjs';

const {near,report}=suite('assembly review presets, selection and edit protection');
const reference=original.KIT.authoring.assemblyReview;
let stretch;
const api=installReview(I,original.KIT,original.SemanticTextureMipmaps,(path,fn,{partial})=>{
  const name=path.split('.').at(-1);
  if(path==='KIT.authoring.assemblyStretch.plan'){
    assert.equal(fn.length,original.KIT.authoring.assemblyStretch.plan.length);
    assert.ok(partial);
    stretch=fn;
    return;
  }
  assert.equal(fn.length,reference[name].length);
  assert.equal(partial,name!=='prepare');
});
const covered=new Set();
function test(name,...args){
  let before;
  try{before=reference[name](...args)}catch(e){
    assert.throws(()=>api[name](...args),{name:e.name,message:e.message},name);
    return;
  }
  const after=api[name](...args);
  covered.add(name);
  if(name==='plan')return [before,after];
  assert.deepEqual(after,before);
  near(before,after,name,0);
  return after;
}
const scene={id:'street',solids:[
  {id:'gate',part:'arm',at:[0,1,2],tags:['@editor/1','@editor/1_','@editor/1___'],sdfPaint:[1]},
  {at:[1,0,2]},{id:'door',group:'house',at:[0,3,4]},{hold:true,id:'proxy'}],
  groups:{house:{}},parts:{arm:{joint:[1,0,0]}},effects:[{do:'lamp',at:[1,1,1]}]};
const tags=test('anonymousTags',scene);
assert.equal(tags.get(1),'@editor/1__');
test('anonymousTags',{solids:[]});
test('prepare');
for(const input of [null,{time:120,revealOpacity:0},{time:-1},{lighting:'flat'},{revealOpacity:1.1},
  {hide:['light:sun','light:sun']},{hide:['part: ']},{bogus:[]},{freeze:[null]},{isolate:['mesh:'+ 'x'.repeat(320)]},
  {format:reference.format,version:1},{freeze:Array.from({length:257},(_,i)=>'group:'+i)}])
  test('prepare',input);
const style={sun:[1,0,0],finish:{areaLights:[{id:'window'}],volumeLighting:{points:[{}]},shotLighting:{key:{},custom:{}},
  paint:{layers:[{id:'rust'}]}}};
function sample(plan){
  const {report,scoped,studio,hasReveal}=plan;
  const items=[{entity:'gate'},{object:'door'},{tags:[tags.get(1)]},{entity:'unknown'}];
  return {report,scoped,studio,hasReveal,visible:items.map(plan.visible),revealed:items.map(plan.reveal),
    scene:plan.scene(scene),decals:plan.decals({decals:[{id:'poster'}]}),lighting:plan.lighting(style),
    lamp:plan.lamp(0),mesh:plan.meshMaterial('gate',{texture:{width:1,height:1,pixels:new Uint8Array([8,12,15,80])}})};
}
for(const input of [{},{lighting:'neutral',hide:['sculpt:gate']},{isolate:['part:arm'],revealThrough:['sculpt:gate']},
  {hide:['group:house','paint:sculpt/gate'],freeze:['part:arm']},{isolate:['light:sun']},{isolate:['paint:sculpt/gate']}]){
  const result=test('plan',scene,input,{});
  assert.ok(result);
  const [before,after]=result.map(sample);
  assert.deepEqual(after,before);
  near(before,after,'plan',0);
}
test('plan',scene,{hide:['sculpt:bad']});
for(const freeze of [[],['group:house'],['part:arm'],['sculpt:gate'],['light:sun'],['paint:sculpt/gate']]){
  for(const solids of [scene.solids,scene.solids.slice(1),[...scene.solids,{id:'latch',part:'arm'}],
    [{...scene.solids[0],at:[1,2,3]},...scene.solids.slice(1)]]){
    const result=test('check',scene,{...scene,solids},{freeze},{});
    assert.ok(result);
  }
}
assert.equal(covered.size,4);
const column={id:'gate',solids:[
  {id:'post',part:'base',at:[0,0,0],sockets:{cap:{p:[0,2,0],dir:[0,1,0]}}},
  {id:'lintel',part:'top',at:[0,2,0],sockets:{foot:{p:[0,2,0],dir:[0,-1,0]}}},
  {id:'side',at:[3,1,0]}],
  parts:{base:{joint:[0,0,0]},top:{joint:[0,2,0],parent:'base'}},motion:[{part:'top'}]};
const anchor={solid:'post',pivot:true},handle={solid:'lintel',point:[0,3,0]};
const request={members:[{solid:'post'},{solid:'lintel'}],anchor,handle,length:5,
  connections:[{id:'joint',a:{solid:'post',socket:'cap'},b:{solid:'lintel',socket:'foot'},maxAngle:2}],
  jointLimits:[{part:'top',minLength:1,maxLength:2.2,maxSwing:10}]};
let planned=0;
for(const extra of [{},{cross:[.5,2],up:[0,0,1]},{handle:{...handle,point:[.2,2,1.8]},cross:[1.1,.8]},
  {members:[...request.members,{solid:'side'}]},{members:[{solid:'post'},{solid:'lintel',mode:'rigid'}]},
  {members:[{solid:'post',mode:'fixed'},{solid:'lintel'}]},{length:0},{length:1000},{length:null},
  {cross:[1,2]}, {handle:anchor},{members:[]},{up:[0,0,0]}]){
  const input={...request,...extra};
  let expected;
  try{expected=original.KIT.authoring.assemblyStretch.plan(column,input,{})}catch(error){
    assert.throws(()=>stretch(column,input,{}),{name:error.name,message:error.message});
    continue;
  }
  const actual=stretch(column,input,{});
  assert.deepEqual(actual,expected);
  near(expected,actual,'stretch',0);
  planned++;
}
assert.ok(planned>=5);
report();
