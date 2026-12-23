import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/masks.mjs';
import {masks} from '../web/portcolor-masks.mjs';
const {near,report,vec}=suite('material-masks');
const {materials:before,geometry}=original.KIT.procedural,after=masks(I,geometry.distanceTransform);
const frames=[undefined,{}, {normal:[1,0,0],tangent:[1,0,0],footprint:1.3},
  {normal:[1,-2,3],footprint:.33},{normal:vec(3),tangent:vec(3),footprint:.5}];
for(const frame of frames){
  const p=vec(3);
  for(const rgb of [true,false])for(const sharpness of [.25,1,4,7.5]){
    function run(api){
      const log=[];
      const sampler=(x,y,f)=>{log.push([x,y,f]);return rgb?[x,y,x+y]:x-y;};
      const fn=api.triplanar([sampler,sampler,sampler],{origin:[1,-1,0],scale:[1,2,3],sharpness});
      return [fn(...p,frame),log];
    }
    near(run(before),run(after),'triplanar',0);
  }
  for(const coordinates of [undefined,(x,y,z)=>[x-z,y]])for(const angle of [0,-.3,4]){
    const run=api=>api.tangent((...args)=>args,{scale:[.5,2],angle,coordinates})(...p,frame);
    near(run(before),run(after),'tangent',0);
  }
  for(const samples of [1,2,5,11])for(const invert of [false,true]){
    function run(api){
      const calls=[];
      const fn=api.threshold((x,y,z,f)=>{calls.push([x,y,z,f?.footprint,f===frame]);return x+y*z;},
        {samples,seed:-11,feather:invert?.34:0,invert});
      return [fn(...p,frame),calls];
    }
    near(run(before),run(after),'threshold',0);
  }
}
for(const data of [[0,0,0,0,0,0],[0,1,1,0,0,1]])for(const feather of [0,2]){
  const run=api=>api.outline(Uint8Array.from(data),{size:[3,2],inner:.8,outer:1,feather});
  near(run(before),run(after),'outline',0);
}
for(const run of [api=>api.triplanar(null),api=>api.triplanar([()=>0,()=>[0,0,0],()=>1])(0,0,0,frames[3]),
  api=>api.tangent(()=>1,{coordinates:()=>[]})(0,1,2),api=>api.threshold(()=>NaN)(0,0,0),
  api=>api.threshold(()=>1,{samples:12}),api=>api.outline([],{inner:-1})]){
  function error(api){try{run(api);}catch(e){return [e.name,e.message];}assert.fail('missing failure');}
  assert.deepEqual(error(before),error(after));
}
report();
