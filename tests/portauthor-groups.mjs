import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/groups.mjs';
import {installGroups} from '../web/portauthor-groups.mjs';

const {near,report}=suite('retained groups, bookmarks and document callbacks');
const A=original.KIT.authoring;
const after={},covered=new Set();
installGroups(I,A,A.data,(path,fn,{partial})=>{
  const key=path.split('.').at(-1);
  assert.equal(A.groups[key].length,fn.length);
  assert.equal(partial,key!=='delta');
  after[key]=fn;
});
function fixture(){
  const doc=A.document();
  const transform={position:[1,0,3],rotation:[0,0,0],scale:[2,1,3]};
  doc.create('house',{id:'house',parameters:{transform}});
  doc.create('wall',{id:'wall',parent:'house'});
  doc.create('sign',{id:'sign',anchor:{host:'wall',surface:'front',uv:[.1,.2],
    fallback:{p:[1,2,0],n:[0,0,1],tangent:[1,0,0],bitangent:[0,1,0]}}});
  doc.create('tree',{id:'tree',parameters:{transform:{position:[-1,3,0],rotation:.2}}});
  doc.derive('house','tiles',[{key:'red',type:'tile',parameters:{material:'red'}}]);
  doc.derive(A.data.derivedId('house','tiles','red'),'edge',[{key:'end',type:'cap'}]);
  return doc;
}
const docs=[fixture(),fixture()];
const groups=[A.groups,after],logs=[[],[]],root=['tree','house','wall','tree'];
const child=A.data.derivedId('house','tiles','red');
const frames=(i)=>(entity,view)=>{
  assert.equal(entity,view.entities[entity.id]);
  logs[i].push(['capture',entity.id]);
  return entity.id==='house'?{R:[2,0,0,0,1,0,0,0,3],t:[1,0,3]}:{R:[1,0,0,0,1,0,0,0,1],t:[-1,3,0]};
};
function exercise(key,args){
  const results=[],errors=[];
  for(const [i,api] of groups.entries()){
    try{results.push(api[key](...args(i)))}
    catch(error){errors[i]={type:error.name,message:error.message}}
  }
  assert.deepEqual(errors[1],errors[0],key);
  assert.deepEqual(logs[1],logs[0],key+' calls');
  assert.deepEqual(docs[1].snapshot(),docs[0].snapshot(),key+' state');
  if(errors[0])return;
  near(results[0],results[1],key,0);
  assert.equal(Object.isFrozen(results[0]),Object.isFrozen(results[1]));
  covered.add(key);
  return results;
}
for(const ids of [[],root,['tree'],['wall','sign'],[child],['sign','house','wall'],['missing'],null])
  exercise('select',i=>[docs[i],ids]);
exercise('select',()=>[{entities:{a:{id:'a',parent:'b'},b:{id:'b',parent:'c'},c:{id:'c',parent:'b'}}},['a']]);
exercise('capture',i=>[docs[i],[]]);
exercise('capture',i=>[docs[i],['tree']]);
exercise('capture',i=>[docs[i],['tree'],{frame:()=>({R:Array(9).fill(0),t:[1,1,1]})}]);
const plans=exercise('capture',i=>[docs[i],root,{frame:frames(i)}]);
assert.deepEqual(plans[1].graph.roots,['tree','house']);
assert.equal(plans[1].graph.closure.length,6);
for(const change of [undefined,{}, {translate:[4,-1,0],yaw:.37},{yaw:Math.PI/2,pivot:[2,0,1]},{yaw:Infinity},{pivot:[1]}])
  exercise('delta',i=>[plans[i],change]);
exercise('apply',i=>[docs[i],plans[i],{translate:[2,1,0],yaw:.41}]);
const adapter=i=>(entity,pose,change,view)=>{
  logs[i].push(['write',entity.id,pose,change,entity===view.entities[entity.id]]);
  return {parameters:{position:pose.t,editor:'group'}};
};
for(const doc of docs)doc.begin('Outer transaction');
exercise('apply',i=>[docs[i],plans[i],{yaw:.3},{write:adapter(i)}]);
for(const doc of docs)doc.commit();
exercise('apply',i=>[docs[i],plans[i],{}, {write:()=>null}]);
exercise('copy',i=>[docs[i],[]]);
exercise('copy',i=>[docs[i],[child]]);
const state=docs[1].snapshot();
exercise('copy',i=>[docs[i],root,{remap(){throw Error('cancel copy')}}]);
assert.deepEqual(docs[1].snapshot(),state);
const copies=exercise('copy',i=>[docs[i],root,{plan:plans[i],change:{yaw:.25,translate:[3,2,1]},write:adapter(i),
  remap(fields,mapped,e,source){
    logs[i].push(['remap',e.id,mapped('house'),mapped(child),mapped('external'),source.entities[e.id]===e]);
    return fields;
  }}]);
assert.equal(Object.keys(copies[1].ids).length,6);
for(const doc of docs)doc.undo();
assert.deepEqual(docs[1].snapshot(),state);
exercise('remember',i=>[docs[i],root,{id:'west',name:'  West side '}]);
exercise('remember',i=>[docs[i],['tree'],{id:'west'}]);
exercise('remember',i=>[docs[i],['tree'],{id:'constructor'}]);
exercise('bookmarks',i=>[docs[i]]);
exercise('bookmarks',()=>[{entities:{tree:{}},environment:{presentation:{groups:[
  {id:'old',name:'Old',members:['gone',3,'tree','tree']},null,{id:'bad',name:null}]}}}]);
exercise('remove',i=>[docs[i],root]);
exercise('bookmarks',i=>[docs[i]]);
exercise('forget',i=>[docs[i],'west']);
exercise('forget',i=>[docs[i],'missing']);
assert.equal(covered.size,9);
report();
