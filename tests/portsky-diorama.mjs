import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/diorama.mjs';
import {installDiorama} from '../web/portsky-diorama.mjs';

const {near,report,vec}=suite('diorama frames');
const load=path=>path.split('.').reduce((o,k)=>o[k],original);
const api={},ref={...original.KIT.diorama.solidFrames,solidTransform:original.KIT.diorama.solidTransform};
installDiorama({ink:name=>{assert.equal(name,'portsky_diorama');return I;},load,provide(path,fn){
  assert.equal(load(path).length,fn.length,path);
  api[path.split('.').at(-1)]=fn;
}});
assert.equal(Object.keys(api).length,13);
const dio=original.KIT.diorama;
const kind=Object.keys(dio.kinds).find(k=>dio.operandFields({kind:k}).length);
const key=dio.operandFields({kind})[0];
const root={kind,[key]:{id:'child'},modifiers:[{enabled:false,shape:{id:'off'}},{shape:{id:'active'}}]};
for(const solid of [root,{},null])assert.deepEqual(api.operandFields(solid),dio.operandFields(solid));
for(const activeOnly of [false,true]){
  const spec={solids:[root,null,[],false]};
  const items=[...api.solids(spec,{activeOnly})],expected=[...dio.solids(spec,{activeOnly})];
  assert.deepEqual(items,expected);
  items.forEach((item,i)=>assert.equal(item,expected[i]));
}
for(const list of [[],[{level:'error',path:'x',problem:'雲',hint:'try this'},{problem:'rain'}],[{problem:42}]]){
  assert.equal(api.report(list),dio.report(list));
}
for(const spec of [{},{style:{extends:'slate',roles:{mist:1},finish:{look:'day'}},roles:{mist:3},palette:[1,2,3]},
  {style:{palette:[4],roles:{bird:5}},finish:{look:{id:3}}}]){
  assert.deepEqual(api.sceneLook(spec),dio.sceneLook(spec));
  assert.deepEqual(api.sceneMaterials(spec),dio.sceneMaterials(spec));
}
assert.equal(api.sceneLook({style:'unknown'}),undefined);
function capture(f,raw,origin,normal){
  const a=f.authored(raw,origin),b=f.reflection(origin,normal),c=f.compose(b,a);
  const matrix=[0,1,0,-1,0,0,0,0,1];
  const d=f.affine(matrix,.5,origin);
  assert.equal(d.basis,matrix);
  assert.equal(d.mesh.position,origin);
  return [f.solidTransform(raw),f.rest({at:origin,transform:raw}),
    f.rest({at:origin,transform:raw,restAffine:{matrix,position:origin}}),
    ...[a,b,c,d,f.inverse(a)].map(frame=>[frame.scale,frame.basis,frame.mesh,frame.direction(normal),
      frame.point(origin),f.transform(frame)])];
}
for(const raw of [undefined,{}, {rotation:[1,Math.PI/2,.5]}, {scale:.02,pivot:[1,0,0]},
  ...Array.from({length:30},()=>({rotation:vec(3,6),translation:vec(),scale:2,pivot:vec()}))]){
  const origin=vec(),normal=vec();
  near(capture(ref,raw,origin,normal),capture(api,raw,origin,normal),'solid',0);
}
for(const value of [null,{scale:21},{pivot:Array(3)},{rotation:[NaN,0,0]},{key:0}]){
  assert.throws(()=>ref.solidTransform(value),e=>{
    assert.throws(()=>api.solidTransform(value),{name:e.name,message:e.message});
    return true;
  });
}
report();
