import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_timing} from '../build/animation/timing.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_pose} from '../build/animation/pose.mjs';
import {functions as animation_presentation} from '../build/animation/presentation.mjs';
import {functions as animation_blocking} from '../build/animation/blocking.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

const modules={animation_timing,animation_deform,animation_pose,animation_presentation,animation_blocking,
  animation_raised,geometry_math};
const {near,vec,report}=suite('Mirrored pose shelves, breakdown bias, held tracks and unwrapped rotation keys');
const paths=new Map(),load=path=>{
  if(paths.has(path))return paths.get(path);
  const v=path.split('.').reduce((item,k)=>item[k],original);
  assert.notEqual(typeof v,'function',path);
  return v;
};
install({ink:name=>modules[name]??{},load,provide:(path,fn)=>paths.set(path,fn)});
const A=original.KIT.anim,B={poseShelf:{create:load('KIT.anim.poseShelf.create')},
  poseBlocking:{create:load('KIT.anim.poseBlocking.create'),heldClip:load('KIT.anim.poseBlocking.heldClip')}};
const pairs=[['L','R'],['leftFoot','rightFoot']];
const assets=[
  {id:'rest',name:'Opening Pose',pose:{L:{pos:[.2,.4,-.5],rot:[179,3,-170],scale:.7,twist:42},spine:{stretch:.9},
    leftFoot:{turn:original.KIT.deform.euler([25,-63,45])},R:{show:0}}},
  {id:'lean',pose:{L:{pos:[-.1,-.25,.2],rot:[-174,-25,180],scale:[.8,1.1,.9]},R:{turn:original.KIT.M.id()},
    spine:{bend:[.1,.5],waist:.3},leftFoot:{twist:[1,2,3]}}},
  {id:'finish',pose:{L:{rot:[366,320,355],show:.2},R:{pos:[1,.5,-1]},spine:{waist:1},rightFoot:{show:1}}}
];
const shelf=api=>api.poseShelf.create({poses:assets,pairs});
const a=shelf(A),b=shelf(B);
near(a.list(),b.list(),'saved assets');
assert.ok(Object.isFrozen(b.get('rest').pose.L.rot));
assert.notEqual(b.get('rest').pose.L.pos,assets[0].pose.L.pos);
for(const {id} of assets){
  for(const mirror of [false,true])for(const weight of [0,.13,.5,.99,1]){
    const base={L:{rot:vec(3,450),pos:vec(),scale:[1,.5,.25]},spine:{pos:vec()},unrelated:{show:1}};
    for(const parts of [undefined,['L'],['spine','unrelated','L']]){
      const options={base,weight,mirror,parts};
      near(a.apply(id,options),b.apply(id,options),'apply '+id,0);
    }
  }
}
const keys=[{pose:'finish',time:2,ease:'linear'},{time:1.1,bias:.3,name:'Shift'},{time:.37,bias:.6},
  {pose:'rest',time:0},{time:.7,bias:.85,ease:'in-sine'},{pose:'lean',time:.9}];
for(const schedule of [keys,[{pose:'finish',time:0}],keys.filter(row=>row.pose)]){
  const options={keys:schedule,duration:2.25,fps:24};
  const x=A.poseBlocking.create(a,options),y=B.poseBlocking.create(b,options);
  near(x.markers,y.markers,'story markers');
  assert.ok(Object.isFrozen(y.markers)&&y.markers.every(Object.isFrozen));
  near(x.clip.tracks,y.clip.tracks,'tracks');
  near(x.held.tracks,y.held.tracks,'held tracks');
  const heldA=A.poseBlocking.heldClip(x.clip),heldB=B.poseBlocking.heldClip(y.clip);
  for(const t of [-1,0,.1,.37,.38,.68,.7,.705,.9,1.05,1.1,1.5,2,2.5]){
    near(x.clip.sample(t),y.clip.sample(t),'interpolated');
    near(x.held.sample(t),y.held.sample(t),'stepped');
    const out={unrelated:{rot:[0,0,0]}};
    assert.equal(heldB.sample(t,out),out);
    near(heldA.sample(t,{unrelated:{rot:[0,0,0]}}),out,'global hold');
  }
}
for(const api of [A,B]){
  const store=shelf(api);
  assert.throws(()=>api.poseShelf.create({pairs:[...pairs,['L','outside']]}),TypeError);
  assert.throws(()=>api.poseShelf.create({poses:[...assets,...assets]}),/Duplicate/);
  for(const pose of [null,{constructor:{}},{head:{rot:[1,2]}},{head:{pos:3}},{arm:{turn:[1,0,1]}},{arm:{move:[]}}])
    assert.throws(()=>store.save('bad',pose),TypeError);
  assert.throws(()=>store.apply('rest',{parts:[]}),TypeError);
  assert.throws(()=>store.apply('rest',{weight:1.1}),RangeError);
  assert.throws(()=>store.apply('missing'),/Unknown/);
  store.save('bad',{spine:{bend:[1,2,3]}});
  assert.throws(()=>store.apply('bad',{base:assets[1].pose,weight:.5}),/Inconsistent/);
  assert.equal(store.remove('bad'),true);
  assert.equal(store.remove('bad'),false);
  for(const invalid of [[],[{time:.1,bias:.3}],keys.concat(keys),keys.concat({time:.3,bias:2}),
    keys.concat({time:.2,pose:'rest',bias:.75}),keys.concat({time:.4,pose:'rest',ease:'unknown'})])
    assert.throws(()=>api.poseBlocking.create(store,{keys:invalid}));
  const held=api.poseBlocking.heldClip({tracks:[{keys:[{time:1},{t:.2},{t:.2}]}],sample:(t,out,opts)=>[t,out,opts]});
  assert.deepEqual(held.sample(.75,1),[.2,1,{sourceTime:true}]);
}
report();
