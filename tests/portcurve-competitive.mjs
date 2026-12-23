import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/competitive.mjs';
import {installCompetitive} from '../web/portcurve.mjs';

const {near,report}=suite('competitive growth, seed ordering and material seams');
const ref=original.KIT.procedural.growth.competitive;
let api;
installCompetitive({ink:key=>{assert.equal(key,'portcurve_competitive');return I;},
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){assert.equal(path,'KIT.procedural.growth.competitive');api=fn;}});
assert.equal(api.length,ref.length);
const plain={width:9,height:7,cell:1,materials:[{id:'a'},{id:'b'}],
  seeds:[{at:[9,7],material:'a'},{at:[0,0],material:'b'},{at:[9,7],material:'b'}]};
for(const options of [plain,{...plain,neighbors:4},{...plain,mask:(x,z)=>x!==4.5},
  {...plain,mask:(x,z)=>x!==1.5&&z!==1.5},
  {...plain,materials:[{id:'a',speed:.35,drift:.42,stretch:2,angle:.4},{id:'b',angle:-3,drift:-.7}],
    pace:(x,z,i)=>i%4?.65:1.3},
  {...plain,cell:[.45,1.75],origin:[-1,0],seeds:[{at:[0,0],material:'b',time:1},{at:[2,7],material:'b'}]},
  {...plain,width:1,height:1,seeds:[{at:[0,0],material:'a',time:1}]},
  {...plain,cell:.00001,materials:[{id:'a',speed:1000,stretch:12}],seeds:[{at:[0,0],material:'a',time:1e6}]}
]){
  const a=ref(options),b=api(options);
  for(const key of ['width','height','bounds','endTime','materials','seeds'])near(a[key],b[key],key,0);
  near(a.mask(),b.mask(),'mask',0);
  const points=Array.from(a.mask(),(_,i)=>a.center(i)).concat([[-1,-5],a.bounds.max]);
  for(const time of [undefined,0,a.endTime*.45,Infinity]){
    const u=a.frame(time),v=b.frame(time);
    near(u.time,v.time,'time',0);
    near(u.data(),v.data(),'default',0);
    for(const channel of ['arrival','age','material','seed']){
      near(u.data(channel),v.data(channel),channel,0);
      for(const p of points)near(u.sample(channel,...p),v.sample(channel,...p),'sample',0);
      const x=u.source(channel),y=v.source(channel);
      near(x.sample(0,0,0),y.sample(0,0,0),'source',0);
    }
    for(const by of ['seed','material']){
      near(u.seams({by}),v.seams({by}),by,0);
      assert(Object.isFrozen(v.seams({by})));
    }
    assert.deepEqual(Object.keys(u.outputs()),Object.keys(v.outputs()));
  }
}
for(const action of [f=>f(),f=>f({...plain,pace:()=>0}),f=>f({...plain,mask:()=>false}),
  f=>f(plain).frame(-1),f=>f(plain).frame().data('missing'),f=>f(plain).frame().seams({by:'other'})])
  assert.throws(()=>action(ref),e=>{assert.throws(()=>action(api),{message:e.message});return true;});
report();
