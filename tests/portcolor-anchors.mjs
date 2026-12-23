import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/anchors.mjs';
import {anchors} from '../web/portcolor-anchors.mjs';
const {near,report,vec}=suite('materialisation');
const before=original.KIT.materialisation,after=anchors(I);
function check(name,run){
  function call(fn){try{return run(fn);}catch(e){return [e.name,e.message];}}
  near(call(name.split('.').reduce((v,k)=>v[k],before)),call(after[name]),name,0);
}
check('sample',fn=>fn());
const s=after.sample();s.position[0]=5;assert.equal(after.sample().position[0],0);
for(const c of ['#fa30DD','#12','bogus',0,0xffffff,-1,[.5,.1,.9],Float32Array.of(1,1,0),[NaN,1,0]])
  check('color',fn=>fn(c));
for(const override of [{},{position:[1e90,0,0]},{velocity:vec(3)},{normal:[0,0,0]},{color:-1},{alpha:101},
  {covariance:[1,.9,.9,1,-.9,1]},{covariance:Float64Array.of(1,1,0,1,0,1)}]){
  const row={...s,...override};
  check('anchors.validate',fn=>fn(row)===row);
}
for(const key of ['paths.arc','paths.vortex']){
  for(const axis of [undefined,[0,0,0],[1e-10,0,0],[1,0,0],Float32Array.of(2,3,-1),vec(3)]){
    check(key,fn=>{
      const path=fn({axis,radius:.8,turns:-3.2,height:-2.5});
      return [-.5,0,.3,1,4].map(progress=>{
        const out=[0,0,0,9];return [path({progress,seed:.456},out),out];
      });
    });
  }
}
report();
