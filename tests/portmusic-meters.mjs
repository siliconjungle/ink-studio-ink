import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/meters.mjs';
import {installMeters} from '../web/portmusic-meters.mjs';

const {near,report,number}=suite('production audio meters');
const methods=new Map();
installMeters(I,(path,fn)=>methods.set(path,fn));
assert.equal(methods.size,4);
const clips=[
  [[],1,44100],[[1,2,3],2,48000],[[0,NaN],1,44100],[[Infinity,0],2,8000],[[0,0,0,0],2,48000],[[1],1,8000],[[1,-1,-1,1],2,44100],
  [[1e-8,1e-8,-1e-8],1,48000],[[.2,.3,.4,.1,-.3,.22],3,16000],
  [Float32Array.from({length:640},(_,i)=>i%3?.5:-.75),2,8000],
  [Float32Array.from({length:5107},(_,i)=>i>4010?number():1e-6),1,8000],
  [Float64Array.from({length:9610},(_,i)=>i<4300?0:Math.sin(i*.14)),2,11025]
];
for(const [path,f] of methods){
  const ref=path.split('.').reduce((o,k)=>o[k],original);
  for(const [samples,channels,sampleRate] of clips){
    const audio={samples,channels,sampleRate};
    for(const options of path.endsWith('.meters')?[[],[true]]:[[]]){
      const expected=ref(audio,...options),actual=f(audio,...options);
      near(expected,actual,path+' '+samples.length,0);
      assert.deepEqual(actual,expected);
    }
  }
}
report();
