import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/deposition.mjs';
import {installDeposition} from '../web/splats-deposition.mjs';
import {installStamps} from '../web/splats-stamps.mjs';
const {near,vec,report}=suite('Chart and volume deposits, diffusion, sampling, picking and pruning');
const A=original.KIT.deposition,B={};
const services={ink:()=>I,provide:(p,fn)=>B[p.split('.').pop()]=fn,
  load:p=>p==='KIT.deposition.create'?B.create:p.split('.').reduce((v,k)=>v[k],original)};
installDeposition(services);
installStamps(services,()=>true);
const box={min:[-1,-1,-1],max:[1,1,1]};
for(const n of [2,3]){
  const p=a=>a.slice(0,n);
  const spec={bounds:{min:p(box.min),max:p(box.max)},counts:p([9,11,6]),
    channels:{mist:{decay:.8,diffusion:.125},ink:{decay:.02}},
    stamps:[{at:p([0,.25,.1]),values:{mist:1,ink:-.4},sigma:.34,lifetime:.8},
      {at:p([-.38,.1,-.4]),time:-.1,values:{mist:.3,ink:.7},sigma:.12}],
    strokes:[{keys:[[0,...p([-.5,-.75,.1])],[.6,...p([.15,.2,-.14])],[1,...p([.75,.9,.7])]],
      interval:.06,values:{mist:.3,ink:.9},sigma:.2}]};
  const a=A.create(spec),b=B.context({fields:{paint:{type:'deposition',...spec}}}).fields.paint;
  near(a.depositCount,b.depositCount);
  for(const time of [-1,-.1,0,.2,.6,.75,.8,1,2,7,.5]){
    const f=a.frame(time),g=b.frame(time);
    assert.strictEqual(g,b.frame(time));
    for(const name of a.channels){
      assert.deepEqual(f.data(name),g.data(name));
      for(const threshold of [0,.001,.5])for(const fraction of [0,.11,.51,.9999999])
        near(f.pick(name,()=>fraction,{threshold}),g.pick(name,()=>fraction,{threshold}));
      const settings=n===3?{}:{bounds:box,project:p};
      const x=f.source(name,settings),y=g.source(name,settings);
      for(let i=0;i<40;i++){
        const v=vec(3,1.1);
        near(f.sample(name,...p(v)),g.sample(name,...p(v)));
        near(x.sample(...v),y.sample(...v));
      }
    }
  }
  near(a.prune(1),b.prune(1));
  near(a.revision,b.revision);
  assert.throws(()=>b.frame(0),RangeError);
  near(a.frame(2).data('ink'),b.frame(2).data('ink'));
  b.clear();
  assert.equal(b.frame(0).pick('mist',()=>.1),null);
  assert.throws(()=>B.create({...spec,maxWork:1}).frame(.2),/work budget/);
}
report();
