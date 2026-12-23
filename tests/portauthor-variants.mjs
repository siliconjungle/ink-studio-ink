import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/variants.mjs';
import {installVariants} from '../web/portauthor-variants.mjs';

const {near,report}=suite('prefab combinations, variants and detach conflicts');
const K=original.KIT,A=K.authoring;
const api=installVariants(I,K,(path,fn,{partial})=>{
  assert.equal(partial,true);
  assert.equal(fn.length,A[path.split('.')[2]].plan.length);
});
function plan(scene,request,env={}){
  const name=['fork','detach'].includes(request?.mode)?'prefabVariant':'prefabCombination';
  let expected;
  try{expected=A[name].plan(scene,env,request)}catch(error){
    assert.throws(()=>api[name](scene,env,request),{name:error.name,message:error.message});
    return;
  }
  const result=api[name](scene,env,request);
  assert.deepEqual(result,expected);
  assert.equal(Object.isFrozen(result.report),true);
  near(expected,result,name,0);
  return result;
}
const lamp={revision:1,solids:{cap:{kind:'box',at:[0,1,0],size:[.2,.4,.3],material:'stone'}},
  points:{hook:{position:[.2,1.5,0]}}};
const scene={id:'quay',prefabs:{lamp},solids:[],instances:{
  left:{prefab:'lamp',transform:{translation:[1,2,3]}},
  middle:{prefab:'lamp'},
  right:{prefab:'lamp',transform:{translation:[0,1,2],scale:1.25}}}};
const fork={mode:'fork',instance:'left',prefab:'copy'},detach={mode:'detach',instance:'right'};
const keep={mode:'keep',instances:['left','right'],prefab:'pair'},replace={...keep,mode:'replace',instance:'row'};
for(const request of [fork,detach,keep,replace,{...replace,instance:'left',origin:[1,0,1]}]){
  const result=plan(scene,request);
  assert.ok(result?.patch,JSON.stringify(result?.report.conflicts??request));
}
for(const request of [null,{}, {...fork,prefab:'lamp'},{...fork,revision:2},{...fork,instance:'missing'},
  {...detach,prefab:'invalid'},{...keep,instances:['left']},{...keep,prefab:'lamp'},
  {...replace,instance:'middle'},{...replace,origin:[1,2]}])plan(scene,request);
const children={...scene,instances:{...scene.instances,
  sign:{prefab:'lamp',parent:'right'},shade:{mirror:{source:'right',plane:{origin:[0,0,0],normal:[1,0,0]}}}}};
for(const request of [detach,replace,{...fork,instance:'shade'}])
  assert.equal(plan(children,request).report.canCommit,false);
const array={...scene,prefabArrays:{strip:{instance:'right'}}};
plan(array,replace);
const env={prefabs:scene.prefabs};
plan({...scene,prefabs:{},prefabLibrary:'quay'},fork,env);
const doc=K.meshTopology.create({id:'plate',vertices:['a','b','c'].map((id,i)=>({id,position:[i===1?1:0,i===2?1:0,0]})),
  faces:[{id:'front',corners:['a','b','c'].map(vertex=>({id:'c'+vertex,vertex,normal:[0,0,1]}))}]});
const plate={document:doc,pivot:[0,0,0],points:{tip:{position:[1,0,0]}}};
const meshScene={...scene,prefabs:{lamp:{...lamp,topologyMeshes:{plate}}}};
assert.ok(plan(meshScene,detach)?.patch);
assert.ok(plan(meshScene,fork)?.patch);
const frames={plate:K.sceneGraph.transform({position:[.2,.5,.3]})};
plan({...meshScene,prefabs:{lamp:{...meshScene.prefabs.lamp,meshFrames:frames}}},detach);
function edit(name,input,request,env={}){
  const calls=[];
  const owner=(...args)=>calls.push(args);
  const camera=()=>{calls.push('camera');return {}};
  const args=[input,env,request,owner,camera];
  let expected;
  try{expected=A[name].plan(...args)}catch(error){
    assert.throws(()=>api[name](...args),{name:error.name,message:error.message});
    return;
  }
  const order=calls.splice(0),actual=api[name](...args);
  assert.deepEqual(calls,order);
  assert.deepEqual(actual,expected);
  near(expected,actual,name,0);
  return actual;
}
const source=(request,input=scene,env)=>edit('prefabSourceEdit',input,request,env);
const update={instance:'left',revision:1,sourceEdits:[{op:'set',path:'/solids/cap/at',value:[0,3,1]}]};
assert.ok(source(update)?.report.changed);
assert.equal(source({instance:'left'}).report.changed,false);
source(update,{...scene,prefabs:{}},env);
source({...update,instance:'shade'},children);
source({...update,revision:4});
source({...update,sourceEdits:[{op:'set',path:'/solids/cap/id',value:'renamed'}]});
source({...update,sourceEdits:[{op:'set',path:'/solids/none/at',value:3}]});
const override={...scene,instances:{...scene.instances,left:{prefab:'lamp',overrides:[
  {op:'set',path:'/solids/cap/at',value:[0,8,0]}]}}};
assert.ok(source(update,override).report.canCommit);
const meshUpdate={instance:'right',edits:[{member:'plate',patch:{vertices:[{id:'a',position:[-.1,0,0]}]}}]};
assert.ok(source(meshUpdate,meshScene).report.changed);
source({...meshUpdate,edits:[{member:'plate',directionalUV:null}]},meshScene);
source({...meshUpdate,edits:[{member:'plate',pivot:{target:{kind:'center'}}}]},meshScene);
source({...meshUpdate,edits:[{member:'plate',transform:{operation:{kind:'translate',delta:[1,0,0]}}}]},meshScene);
source({...meshUpdate,edits:[{member:'none',patch:{}}]},meshScene);
source({...meshUpdate,edits:[{member:'plate',patch:{},transform:{}}]},meshScene);
const target={...lamp,revision:3,solids:{head:{...lamp.solids.cap,at:[0,2,0]}}};
const change={instances:['left','right'],to:'pole',revision:3,migrations:{lamp:{revision:1,members:{solids:{cap:'head'}}}}};
const replaceWith=(request,input=scene,next=target)=>edit('prefabReplacement',
  {...input,prefabs:{...input.prefabs,pole:next}},request);
assert.ok(replaceWith(change,override).report.canCommit);
assert.ok(replaceWith(change,meshScene,{...target,topologyMeshes:{plate}}).report.canCommit);
assert.equal(replaceWith(change,children).report.canCommit,false);
replaceWith({...change,migrations:{}},override);
replaceWith({instances:['left'],to:'lamp'});
replaceWith({...change,revision:9});
replaceWith({...change,migrations:{lamp:{revision:2}}});
replaceWith({...change,migrations:{lamp:{members:{solids:{cap:'missing'}}}}});
replaceWith({...change,migrations:{absent:{}}});
function moved(index,delta){
  const vertices=doc.vertices.map((row,i)=>i===index?{...row,position:[row.position[0],row.position[1],delta]}:row);
  return {...plate,document:K.meshTopology.create({...doc,vertices})};
}
const custom={...meshScene,instances:{...scene.instances,left:{prefab:'lamp',meshOverrides:{
  plate:{revision:lamp.revision,base:K.meshTopology.revision(doc),mesh:moved(0,.05)}
}}}};
for(const index of [0,1]){
  const result=replaceWith(change,custom,{...target,topologyMeshes:{plate:moved(index,.1)}});
  assert.equal(result.report.canCommit,index===1);
}
assert.equal(replaceWith(change,custom).report.canCommit,false);
report();
