import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/stamps.mjs';
import {installEffects} from '../web/splats-effects.mjs';

const {near,vec,report}=suite('Seekable stamps, channel data, masked interpolation and tracing');
const A=original.KIT.splatEffects,B={};
installEffects({ink:()=>I,provide:(p,f)=>B[p.split('.').pop()]=f});
const spec={width:15,height:11,cell:[.11,.14],origin:[-.8,-.8],mask:(u,v,i)=>i%7!==2,
  channels:{water:{decay:.21,combine:'sum'},ink:{decay:.7}},
  stamps:[{at:[0,0],radius:.6,velocity:[.1,.12],values:{water:.7,ink:1},source:'first'},
    {at:[.24,.16],shape:'ring',width:.21,radius:.33,speed:.08,values:{water:-.2,ink:.23},source:'ring'},
    {at:[.1,-.2],shape:'mask',mask:{width:2,height:3,data:[1,0,.7,.25,.125,.21]},direction:[3,-2],
      size:[1.3,.8],values:{water:.5,ink:.75},source:'dots',lifetime:1.4}],
  strokes:[{keys:[[-.2,-.3,.5],[.5,.1,.3],[1,.2,-.3]],radius:.24,spacing:.12,values:{water:.15,ink:.8},source:'line'}]};
const [a,b]=[A,B].map(api=>api.context({fields:{paint:spec}}).fields.paint);
function check(t){
  near(a.revision,b.revision);
  const f=a.frame(t),g=b.frame(t);
  assert.equal(g,b.frame(t));
  near(f.bounds,g.bounds);
  for(const name of ['water','ink']){
    assert.deepEqual(f.data(name),g.data(name));
    for(let i=0;i<150;i++){
      const p=vec(2,1);
      near(f.sample(name,...p),g.sample(name,...p));
    }
    for(let i=0;i<spec.width;i++)for(let j=0;j<spec.height;j++)
      near(f.traceCell(name,i,j),g.traceCell(name,i,j));
  }
  return [f,g];
}
for(const time of [-1,-.2,0,.05,1,1.4,2,.2])check(time);
const old=check(.5);
for(const q of [a,b]){
  assert.throws(()=>q.stampMany([spec.stamps[0],{}]),TypeError);
  q.stamp({at:[0,0],values:{ink:4},source:'new'});
}
check(.5);
a.clear();b.clear();check(.5);
near(...old.map(f=>f.traceCell('ink',7,5)));
report();
