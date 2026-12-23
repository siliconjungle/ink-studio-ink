import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {patchSampling} from '../web/geometry-patch.mjs';
import {functions as I} from '../build/geometry/patch.mjs';

const {near,report}=suite('Procedural data hashes and adaptive parametric patch sampling');
const P=original.KIT.procedural,B=patchSampling(I);
for(const key of ['', 'e\u0301', '山 🖌 🌊', '\ud800\u0000x\udfff', 'a'.repeat(4095)+'🙂'+'b'.repeat(4099)])
  for(const seed of [undefined,null,0,1,-1,1.34,NaN,Infinity,Number.MAX_SAFE_INTEGER])
    for(const fn of ['hash','hash01'])near(P.data[fn](key,seed),B[fn](key,seed),fn,0);

function compare(spec){
  const record=api=>{
    const log=[],emitted=[];
    let previous;
    const sample=(x,y)=>{
      previous=spec.sample(x,y);
      log.push(x,y);
      return previous;
    };
    const accept=(x,y)=>{
      log.push('accept',x,y);
      return spec.accept?spec.accept(x,y):true;
    };
    try{
      const count=api.samplePatch({...spec,sample,accept},(p,x,y)=>{
        assert.equal(p,previous);
        emitted.push([p,x,y]);
      });
      return {log,count,emitted};
    }catch(error){
      if(error.name==='AssertionError')throw error;
      return {log,error:error.message};
    }
  };
  const a=record(P.geometry),b=record(B);
  near(a,b,'sampling order',0);
  return b;
}
const sheet=(u,v)=>[1.3*u-.2*v,u*.5+v,.2*v];
const wave=(u,v)=>[u,.07*Math.sin(6*u-v),v];
const accept=(x,y)=>x*x+y*y<.9;
for(const jitter of [0,.35,1])for(const seed of [0,-1,4294967303]){
  assert.ok(compare({sample:sheet,spacing:.23,jitter,seed}).count);
  assert.ok(compare({sample:wave,spacing:.29,jitter,seed,curvature:.5,u:[-.5,1],steps:[3,2],accept}).count);
}
assert.ok(compare({sample:()=>[0,0,0],spacing:.01,curvature:2}).count);
assert.equal(compare({sample:sheet,spacing:.23,accept:()=>false}).count,0);
for(const settings of [{maxDepth:1},{maxSamples:2},{accept:()=>false,maxSamples:1},
  {sample:()=>[0,NaN,0]},{spacing:0},{steps:[2,0]},{jitter:1.2},{u:[1,1]},{curvature:-1}]){
  assert.ok(compare({sample:sheet,spacing:.2,...settings}).error);
}
assert.throws(()=>B.samplePatch(null),/Invalid parametric/);
report();
