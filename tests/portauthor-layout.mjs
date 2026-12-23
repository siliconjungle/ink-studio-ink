import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/layout.mjs';
import {installLayout} from '../web/portauthor-layout.mjs';

const {near,report}=suite('retained prefab lattices and construction-plane stamps');
const K=original.KIT,api={},called=new Set();
installLayout(I,K,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=K.authoring[domain][name];
  assert.equal(partial,true);
  assert.equal(fn.length,ref.length);
  (api[domain]??={})[name]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},path);
      return;
    }
    const actual=fn(...args);
    near(expected,actual,path,0);
    assert.equal(Object.isFrozen(actual?.report),Object.isFrozen(expected?.report));
    called.add(path);
    return actual;
  };
});
const {prefabInstanceArray:A,prefabStamp:S}=api;
const lamp={revision:1,solids:{},points:{hook:{position:[.2,1.5,0]}}};
const scene={id:'quay',prefabs:{lamp},solids:[],instances:{
  post:{prefab:'lamp',transform:{translation:[3,0,-2],rotation:[0,.3,0],scale:1.2}},
  bulb:{prefab:'lamp',parent:'post',origin:[0,1,0],transform:{translation:[.1,2,0],rotation:[0,0,.15]}}
}};
const request={id:'row',instance:'bulb',count:[3,1,2],spacing:[1.25,0,-.5]};
const result=A.plan(scene,{},request);
assert.ok(result.report.canCommit);
assert.equal(result.report.cells.length,6);
const placed={...scene,...result.patch};
A.check(placed.prefabArrays);
const row=placed.prefabArrays.row;
for(const change of [{count:[9,9,9]},{spacing:[0,0,-.5]},{space:'camera'},{origin:[0]},
  {axes:[[1,0,0],[0,1,0],[0,1,0]]},{parentFrame:{instance:'post',frame:{position:[0,0,0],matrix:[]}}}])
  A.check({row:{...row,...change}});
A.check(null);A.check({});
for(const space of ['local','world','plane'])A.plan(scene,{}, {...request,space});
for(const change of [{instance:'unknown'},{count:[1,.5,2]},{count:null},{space:'bad'},{count:[513,1,1]},
  {count:[2,2,2],spacing:[0,1,1]},{extra:1}])A.plan(scene,{}, {...request,...change});
const resized=A.plan(placed,{}, {id:'row',count:[2,2,1],spacing:[2,1,0]});
assert.ok(resized.report.retired.length>0);
A.plan(placed,{}, {id:'row',spacing:[2,0,1]});
const changed=structuredClone(placed);
delete changed.instances['row.1.0.0'];
changed.instances.post.transform.translation=[1,2,-3];
assert.ok(A.plan(changed,{},request).report.cells.some(row=>row.status==='missing'));
const busy={...scene,instances:{...scene.instances,'row.1.0.0':{prefab:'lamp'}}};
assert.equal(A.plan(busy,{},request).report.canCommit,false);
const stamp={id:'strand',prefab:'lamp',at:[2.25,-1],anchor:'hook',count:3,step:[1.25,-.5]};
assert.equal(S.plan(scene,stamp,{}).report.placements.length,3);
for(const change of [{angle:465.5,orientation:'world',normalOffset:.3,snapGrid:false},
  {step:[.00001,0],rounding:'floor'},{rounding:'ceiling'},{anchor:'bad'},{prefab:'absent'},
  {step:[0,0]},{count:513},{count:0},{orientation:'custom'},{at:[NaN,1]}])
  S.plan(scene,{...stamp,...change},{});
S.plan(scene,{id:'post',prefab:'lamp',point:[1,2,3]},{});S.plan(scene,undefined,{});
S.plan(scene,{id:'new',prefab:'lamp',at:[0,1],angle:-77},{});
assert.equal(called.size,3);
report();
