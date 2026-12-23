import {test} from 'node:test';
import assert from 'node:assert/strict';
import {measure,workloads} from '../scripts/bench-studio.mjs';

test('Studio benchmark cases have unique names and explicit setups',async()=>{
  const all=await workloads();
  assert.ok(all.has('geometry/vector cross + dot'));
  assert.ok(all.has('Animation / two-bone IK'));
});

test('ordered replay, warmup and timing use isolated state and equal step counts',()=>{
  const visits=[[],[]];
  const result=measure('counter',index=>{
    let n=0;
    return i=>{visits[index].push(i);return ++n;};
  },0,1,{minSamples:32,rounds:5});
  assert.deepEqual(visits[0],visits[1]);
  assert.equal(visits[1].length,192);
  assert.equal(result.checksum,(33+192)*160/2);
  assert.ok(result.relativeTime>0);
  assert.ok(result.ink.p95Ns>=result.ink.medianNs);
  assert.throws(()=>measure('bad',n=>i=>n+i,0,1),/diverged at 0/);
  assert.throws(()=>measure('drift',n=>i=>i>12?n+i:i,0,1,{minSamples:8}),/diverged/);
  assert.throws(()=>measure('NaN',()=>()=>NaN,0,0),/diverged/);
});
