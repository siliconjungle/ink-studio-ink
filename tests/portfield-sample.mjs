import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/sample.mjs';
import {sampling} from '../web/portfield-sample.mjs';
const {near,report}=suite('portfield-sample');
const a=original.KIT.procedural.sampling,b=sampling(I);
function compare(key,...args){
  let result;
  try{result=a[key](...args);}catch(e){
    assert.throws(()=>b[key](...args),{name:e.name,message:e.message});return;
  }
  near(result,b[key](...args),key);
}
for(const count of [1,5,50,Number.MAX_SAFE_INTEGER])compare('centeredGridRange',[-2,8],count,[1,7]);
compare('centeredGridRange',[0,0],3);
const bounds={min:[-1,-1],max:[1,1]};
for(const seed of [12,-133,0]){
  compare('patch',{sample:(u,v)=>[u,v,u*v],spacing:.3,seed,steps:[2,2],curvature:1,accept:u=>u<.7});
  compare('grid',{bounds,id:'grid',origin:[.2,.3],step:.4,jitter:.7,seed,accept:p=>p[0]<.6});
  compare('grid',{bounds:{min:[0,0,0],max:[1,1,1]},id:'world',origin:[0,0,0],step:[1,.4,.5],jitter:.33,seed});
  compare('triangles',{positions:new Float32Array([0,0,0,1,0,0,0,1,0,2,0,0,2,1,1,-1,0,0])},{count:24,seed,accept:p=>p.key%2});
}
compare('triangles',Array(9).fill(0),{count:1});
compare('grid',{});compare('patch',{});compare('triangles',[],{});
compare('lloyd',[[0,0],[.5,.2],[-.5,-.3]],{bounds,fixed:[1],density:(x,z)=>x*x+z*z,mask:x=>x<.65,spacing:.2});
compare('lloyd',[[0,0]],{bounds,maxCells:1});
for(const name of ['sphere','surface']){
  for(const density of [undefined,({uv})=>uv[0]>.2?.7:0]){
    const options={capacity:11,axis:[.3,1,1],phase:2.5,resolution:[5,7],density};
    const args=name==='sphere'?[options]:[(u,v)=>[u,v,u*v],options];
    const l=a.phyllotaxis[name](...args),r=b.phyllotaxis[name](...args);
    near(l.area,r.area);near(l.points(),r.points(),name);near(l.at(5),r.at(5));near(l.points(0),r.points(0));
    assert.throws(()=>r.at(-1),RangeError);
  }
}
report();
