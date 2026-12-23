import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/pacing.mjs';
import {installPacing} from '../web/portlens.mjs';
const {near,report}=suite('Frame pacing and spatial grade mask');
const api={},ref=original.KIT.rendering;
installPacing({ink:k=>{assert.equal(k,'portlens_pacing');return I;},provide(path,fn){api[path.split('.').at(-1)]=fn;}});
for(const key of ['sun',null,undefined,{id:2}])near(ref.spatialGrade.mask(key),api.mask(key),'mask',0);
for(const levels of [undefined,[8,4,2],[9]]){
  const a=ref.framePacing.create(levels),b=api.create(levels);
  const seen=new Set();
  let time=0;
  for(const [count,intervals] of [[125,[8.3]],[250,[8,17,8,18]],[1100,[8.2]],[150,[17,8]],[40,[300,0,-3]],
    [350,[24,20,30,21]],[1200,[16.6]],[80,[100]],[500,[10,6.7]],[20,[9,8,10]]]){
    for(let i=0;i<count;i++){
      time+=intervals[i%intervals.length];
      const playing=count!==20;
      near(a.sample(time,playing),b.sample(time,playing),'sample',0);
      near(a.pixels,b.pixels,'pixels',0);
      seen.add(b.pixels);
    }
  }
  assert.equal(seen.size,levels?.length??4);
}
for(const bad of [[1,1],[1,0],[],[2.5]])assert.throws(()=>api.create(bad),RangeError);
report();
