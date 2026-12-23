import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/tiles.mjs';
import {tileAPI} from '../web/splats-tiles.mjs';
const {near,report}=suite('Footprint atlas pixels, edit invalidation and row remapping');
const A=original.SplatFootprints,B=tileAPI(I);
const specs=['circle','square','wedge',{shape:'star',tips:9,stretch:[2,.2],rotation:.27},
  {shape:'cross',width:.13},{shape:'chip',seed:42},{shape:'chip',seed:0xffffffff},
  {shape:'polygon',vertices:[[-.6,-1],[1,0],[-1,1]]},
  {shape:'mask',mask:{width:7,height:5,alpha:Uint8Array.from({length:35},(_,i)=>i*47)}}];
for(const spec of specs){
  const a=A.prepare(spec),b=B.prepare(spec);
  near(a,b);near(a.matrix,b.matrix);near(a.outline,b.outline);near(a.reach,b.reach);
  assert.strictEqual(b,B.prepare(b));
  assert.strictEqual(B.field(b),B.field(b));
  assert.deepEqual(B.field(b),A.field(a));
}
for(const fill of [0,255]){
  const spec={shape:'mask',mask:{width:3,height:3,alpha:new Uint8Array(9).fill(fill)}};
  assert.deepEqual(B.field(spec),A.field(spec));
}
function run(api){
  const rec=api.recorder();
  rec.record(0,1,specs[1],[1,0,0,0,1,0]);
  rec.record(1,3,specs[2]);
  rec.record(3,5,specs[2]);
  const w={count:6,splatFootprints:rec.finish(6)};
  const first=api.plan(w);
  assert.equal(api.validate(w),w.splatFootprints);
  assert.equal(api.plan(w),first);
  api.setTransform(w,2,{rotation:.9,stretch:[.5,2]});
  const second=api.plan(w);
  assert.equal(first.atlas,second.atlas);
  assert.equal(first.indices,second.indices);
  api.update(w,2,specs[4]);
  const id=api.assign(w,[0,2,4],specs[3]);
  const frames=Float32Array.from({length:36},(_,i)=>i*.02);
  api.setFrames(w,frames);
  const final=api.plan(w);
  const subset=api.subset(w,[3,5,1,2]);
  const joined=api.join([w,{count:4,splatFootprints:subset},{count:2}]);
  const capture=api.captureFrames(w,[3,8,1]);
  const summary=plan=>({params:plan.params,indices:plan.indices,width:plan.width,height:plan.height,reach:plan.reach});
  return {first:summary(first),second:summary(second),final:summary(final),id,subset,joined,capture,atlas:final.atlas};
}
const a=run(A),b=run(B);
assert.deepEqual(a.atlas,b.atlas);
near({...a,atlas:null},{...b,atlas:null});
assert.throws(()=>B.layout(1,[],new Uint16Array([1])),RangeError);
assert.throws(()=>B.layout(1,[],undefined,new Float32Array(6).fill(Infinity)),RangeError);
function large(api){
  const w={count:10003};
  api.assign(w,'all','square');
  api.assign(w,[0,1,2,9999,10000,10000,10002],'circle');
  api.setFrames(w,Float32Array.from({length:w.count*6},(_,i)=>i/10));
  return api.subset(w,[10000,0,1,2,10002,10002,...Array.from({length:2050},(_,i)=>i)]);
}
assert.deepEqual(large(B),large(A));
report();
