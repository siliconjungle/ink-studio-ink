import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/pigment.mjs';
import {installPigment} from '../web/portcolor-pigment.mjs';
const {near,report}=suite('paint-tables');
const before=original.KIT.paint,after={},partial=[];
installPigment({ink:key=>{assert.equal(key,'portcolor_pigment');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,opts){
    const key=path.split('.').at(-1);
    after[key]=fn;
    if(opts?.partial)partial.push(key);
  }});
assert.equal(partial.length,4);
function compare(key,run){
  near(run(before[key]),run(after[key]),key,0);
}
function error(key,run){
  compare(key,fn=>{try{run(fn);}catch(e){return [e.name,e.message];}assert.fail('expected failure');});
}
for(const weights of [[1],[1,2,3],[0,1,0,3],[1e308,1e308,1],Float32Array.of(1,2,1,4),Array(64).fill(5)])
  compare('coordinates',fn=>fn(weights));
for(const w of [null,[],[0,0],[-1,1],[NaN]])error('coordinates',fn=>fn(w));
const paints=['#fa2311','#888888','#010101','#eb78bb'];
const gradient={stops:paints.map((paint,i)=>({paint,at:i/3}))};
const ramp=before.bakeRamp(gradient,{steps:8}).snapshot();
for(const key of ['restoreRamp','bakeRamp']){
  const build=fn=>key==='restoreRamp'?fn(ramp):fn(gradient,{steps:8});
  compare(key,fn=>{
    const api=build(fn),out=new Float32Array(4);
    assert.equal(api.sample(.2,out),out);
    return [api.hex,api.snapshot(),out,[-1,0,.35,.5,1,10].map(t=>api.sample(t)),original.KIT.procedural.data.isImmutable(api)];
  });
  error(key,fn=>build(fn).sample(NaN));
  error(key,fn=>fn({}));
}
for(const key of ['restoreTable','bakeTable'])for(const count of [2,3,4]){
  const options={size:3,paints:paints.slice(0,count)};
  const saved=before.bakeTable(options).snapshot();
  const build=fn=>key==='restoreTable'?fn(saved):fn(options);
  compare(key,fn=>{
    const api=build(fn),out=new Float32Array(5),weights=[1,5,3,7].slice(0,count);
    assert.equal(api.sample(weights,out),out);
    return [api.snapshot(),api.rgba(),api.asLUT(),api.coordinates(weights),out,api.sample(weights),
      api.sample([1,0,0,0].slice(0,count)),original.KIT.procedural.data.isImmutable(api)];
  });
  error(key,fn=>build(fn).sample([1]));
  error(key,fn=>fn({}));
}
report();
