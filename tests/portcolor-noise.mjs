import assert from 'node:assert/strict';
import {noiseFactory} from '../web/portcolor-dither.mjs';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/noise.mjs';

const {near,report}=suite('art-dither-tile');
for(const seed of [0,-3,123456789]){
  const expected=original.KIT.procedural.materials.blueNoise({seed}).ranks;
  near(expected,Int32Array.from(I.ranks(seed>>>0)),'tile '+seed,0);
}
const before=original.KIT.procedural.materials.blueNoise,after=noiseFactory(I);
for(const options of [{},{width:4,height:5,sigma:8,seed:-4},{width:7,height:9,sigma:.35,density:.49},
  {width:10,height:5,density:.01,attempts:0},{width:16,height:17,seed:7,attempts:3},
  {width:8,height:9,maxWork:15500,density:.22,seed:459},{width:32,height:4,sigma:2.75,density:.45}]){
  function run(fn){
    const tile=fn(options);
    const samples=[[0,0],[.3,1],[-1.8,1.4],[67,-103],[Number.MAX_SAFE_INTEGER,0]].map(p=>tile.sample(...p));
    const ranks=tile.ranks.slice();
    tile.ranks[0]=17;
    return [tile.width,tile.height,ranks,tile.converged,tile.work,samples,tile.sample(0,0),
      Object.isFrozen(tile),Object.isFrozen(tile.work)];
  }
  near(run(before),run(after),'blueNoise',0);
}
for(const options of [{width:3},{width:5,maxWork:12},{sigma:.1},{density:.5},{seed:NaN}, {width:4}]){
  const failure=fn=>{try{fn(options).sample(Infinity,1);}catch(e){return [e.name,e.message];}assert.fail();};
  assert.deepEqual(failure(before),failure(after));
}
report();
