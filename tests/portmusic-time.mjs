import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {musicalTime,sampleIndex} from '../web/portmusic-time.mjs';

const {near,report}=suite('music exact sample boundaries');
const ref=original.KIT.procedural.takeTime;
let calls=0;
const take=musicalTime(path=>{
  assert.equal(path,'KIT.procedural.takeTime');
  calls++;
  return timecode(I,()=>assert.fail('issued frames must resolve in the shared adapter'));
});
assert.equal(calls,0);
const T=take();
const values=[0,-.0000001,.137,.3,1/3,Number.MIN_VALUE,{numerator:-1,denominator:3},
  {numerator:'99999999999999999999999999999999999999999',denominator:'100000000000000000000000000000000000000000'}];
const fps={numerator:30000,denominator:1001};
for(const rate of [8000,44100,48000,96000,192000]){
  const at=sampleIndex(take(),rate);
  const clock=T.create({fps,sampleRate:rate});
  const reference=ref.create({fps,sampleRate:rate});
  for(const frame of [0,1,2,23,301,12345]){
    const current=clock.at(frame),expected=reference.at(frame);
    const a=T.requireFrame(current),b=ref.requireFrame(expected);
    near(b.start,a.start,'issued boundary',0);
    near(expected.firstSample,T.index(T.roundDown(T.mul(a.start,[BigInt(rate),1n]))),'frame sample',0);
  }
  for(const value of [...values,{numerator:19,denominator:rate}]){
    const raw=ref.read(value);
    near(ref.index(ref.roundDown(ref.mul(raw,[BigInt(rate),1n]))),at(value),'sample floor',0);
    near(ref.div(raw,[3n,2n]),T.div(T.read(value),[3n,2n]),'swung scaling',0);
  }
}
assert.equal(calls,1);
report();
