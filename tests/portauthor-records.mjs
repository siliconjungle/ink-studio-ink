import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/records.mjs';
import {installPropertyPlan} from '../web/portauthor-properties.mjs';
import {installRecords} from '../web/portauthor.mjs';
import {graphOrder} from '../web/portauthor-records.mjs';

const {near,report}=suite('authoring document graphs and custom properties');
const called=new Set(),api={};
const services=installRecords(I,(path,fn,{partial})=>{
  if(path.endsWith('.project'))assert.equal(partial,false);
  const [,,domain,key]=path.split('.');
  const ref=original.KIT.authoring[domain][key];
  assert.equal(fn.length,ref.length,path);
  (api[domain]??={})[key]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},path);
      return;
    }
    const result=fn(...args);
    assert.deepEqual(result,expected,path);
    near(expected,result,path,0);
    called.add(path);
    return result;
  };
});
const {data,customProperties:p}=api;
for(const value of ['','roof','ref/🧱','\ud800','a'.repeat(200)])for(const seed of [undefined,0,-1,4.2,1e12,NaN])data.hash(value,seed);
for(const key of [null,0,'roof','a/b %','🔆','\ud800'])data.derivedId('house','array',key);
const entity=(id,changes={})=>({id,type:'wall',seed:42,parameters:{size:[3,1,2]},overrides:{},anchor:null,parent:null,styleRef:null,...changes});
const rule={owner:'house',rule:'attach',key:'a / b'},child=data.derivedId(...Object.values(rule));
const doc={format:'ink-studio/authoring',version:1,id:'village',seed:1,nextId:5,styles:{paint:{roughness:.4}},environment:{sky:'day'},
  entities:{[child]:entity(child,{derived:rule,parent:'post',anchor:{host:'house',surface:'front',uv:[.1,.9]}}),
    post:entity('post',{parent:'house'}),house:entity('house',{styleRef:'paint'})}};
const copy=data.validate(doc);
assert.notEqual(copy.entities,doc.entities);
data.validate(JSON.stringify(doc));
for(const change of [{version:2},{seed:.1},{id:''},{nextId:0},{entities:null},{styles:{paint:1}}])data.validate({...doc,...change});
for(const change of [{parent:child},{id:'unknown'},{styleRef:'dark'},{seed:null},{overrides:0},{anchor:{}},
  {anchor:{host:'post',surface:'roof',uv:[3]}},{anchor:{host:'post',surface:'roof',uv:[1,2]}},
  {derived:rule},{derived:{...rule,owner:'post'}}])
  data.validate({...doc,entities:{...doc.entities,house:entity('house',change)}});
data.validate('not json');
data.validate({...doc,entities:{bad:null}});
data.validate({...doc,entities:{'':null}});
const names=Array.from({length:80},(_,i)=>'k'+i);
const chain=Object.fromEntries(names.map((key,i)=>[key,entity(key,{parent:names[i+1]??null})]));
data.validate({...doc,entities:chain});
assert.deepEqual(graphOrder(I,names,k=>[chain[k].parent]).order,[...names].reverse());
chain.k79.parent='k20';
data.validate({...doc,entities:chain});
assert.equal(graphOrder(I,names,k=>[chain[k].parent]).cycle.at(-1),'k20');
const left={materials:{a:{red:4,green:5},b:[1,2]},tag:'before'};
const right={materials:{a:{red:-1},b:[3]},tag:null};
assert.notEqual(data.merge(left,right).materials,left.materials);
data.merge([1,2],[3]);
data.merge(left,{materials:{unsafe:NaN}});
data.clone(Object.assign(Object.create(null),left));
for(const input of [new Date(),{deep:[undefined]},{constructor:1},JSON.parse('{"__proto__":{}}')])data.clone(input,'root');
const definitions={kind:{type:'enum',choices:['wall','roof']},wet:{type:'boolean'},height:{type:'number',min:0,max:5},name:{type:'string'}};
const values={kind:'roof',wet:false,height:1.2,name:'Shingles'};
const raw={definitions,values,version:1};
const project=p.project({customProperties:raw});
assert.equal(project.definitions,definitions);
assert.equal(p.validate(values,definitions,'Model'),values);
p.project({});p.project({customProperties:'catalog'},{customProperties:raw});p.project({customProperties:'missing'});
for(const row of [{type:'enum',choices:['a','a']},{type:'string',min:0},{type:'number',min:3,max:1},
  {type:'enum',choices:[]},{type:'number',min:null},{type:'boolean'},null])
  p.project({customProperties:{definitions:{key:row}}});
for(const value of [{wet:0},{unknown:'x'},{height:6},{height:NaN},{kind:'floor'},null,undefined])p.validate(value,definitions,'Prefab');
const local={wet:true,kind:'wall'},inst={wet:false,name:'House'};
p.resolve(project,local,inst);
p.resolve(project,local,Object.defineProperty({},'wet',{value:false}));
p.resolve(project,{[Symbol.for('studio')]:true},{});p.resolve(project);p.resolve({values:{}},undefined,inst);
p.patchMap(local,{wet:null,name:'a',height:1});p.patchMap(undefined,{kind:'roof'});p.patchMap({},null);
for(const key of ['9','x.y','x_0','a'.repeat(96),'a'.repeat(97),'__proto__','ä','/bad','-'])p.patchMap({}, {[key]:1});
assert.equal(p.stored({id:'roof',properties:local},inst).properties,inst);
p.stored({id:'roof',properties:local},{});
const links=[['a',{propertyValues:{wet:false,kind:'wall',height:1,color:[.1,.2]},propertySources:{wet:'prefab',kind:'project',color:'instance'}}],
  ['b',{propertyValues:{wet:false,kind:'roof',color:[.1,.2]},propertySources:{wet:'project'}}]];
p.combine(links);p.combine([]);p.combine([['x',{}]]);
{
const nested={parts:['arch',{pin:3}],material:'bronze'};
const values={a:nested,aa:{a:undefined},Z:[3],'😀':1,'\ue000':2,x:false,zz:{},q:null};
const other={a:{material:'bronze',parts:['arch',{pin:3}]},aa:{b:undefined},Z:{0:3},'😀':3,'\ue000':4,x:null,zz:{y:1},q:null};
const combined=p.combine([['door',{propertyValues:values,propertySources:{a:'instance'}}],['gate',{propertyValues:other}]]);
assert.equal(combined.values.a,nested);
assert.deepEqual(combined.differences.map(x=>x.property),['Z','aa','x','zz','😀','\ue000']);
}
assert.equal(called.size,11);
services.world.selector=original.KIT.world.data.selector;
installPropertyPlan(I,original.KIT,services,(path,fn,{partial})=>{
  assert.equal(path,'KIT.authoring.customProperties.plan');
  assert.equal(partial,true);
  const ref=original.KIT.authoring.customProperties.plan;
  assert.equal(fn.length,ref.length);
  function plan(scene,env,request){
    let expected;
    try{expected=ref(scene,env,request)}
    catch(error){assert.throws(()=>fn(scene,env,request),{name:error.name,message:error.message});return;}
    const actual=fn(scene,env,request);
    near(expected,actual,path,0);
    assert.equal(Object.isFrozen(actual.report),true);
    return actual;
  }
  const scene={id:'market',solids:[],customProperties:raw,
    prefabs:{cabin:{revision:3,solids:{},parts:{roof:{joint:[0,2,0]}},properties:{wet:true},points:{top:{position:[0,2,0]}}}},
    instances:{gate:{prefab:'cabin',overrides:[{op:'set',path:'/parts/roof/joint',value:[1,2,3]}]},
      left:{prefab:'cabin',properties:{wet:false}},right:{mirror:{source:'left',plane:{origin:[0,0,0],normal:[1,0,0]}}}}};
  plan(scene,{});
  plan(scene,{}, {values:{height:4}});
  plan(scene,{}, {definitions:{light:{type:'boolean'}},values:{light:true}});
  plan(scene,{}, {definitions:{kind:null}});
  plan(scene,{}, {scope:'instance',instance:'left',values:{wet:null}});
  plan(scene,{}, {scope:'instance',instance:'left',values:{height:7}});
  plan(scene,{}, {scope:'instance',instance:'right',values:{height:2}});
  plan(scene,{}, {scope:'prefab',prefab:'cabin',revision:2,values:{wet:false}});
  const changed=plan(scene,{}, {scope:'prefab',prefab:'cabin',revision:3,values:{wet:false}});
  assert.equal(changed.report.afterPrefabRevision,4);
  assert.equal(changed.patch.instances.gate.overrides[0].path,'/parts/roof/joint');
  plan(scene,{}, {scope:'bad'});
  plan({...scene,customProperties:'catalog'},{customProperties:raw},{values:{height:2}});
  plan({...scene,prefabs:undefined},{prefabs:scene.prefabs},{scope:'prefab',prefab:'cabin',values:{wet:false}});
});
report();
