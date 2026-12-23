import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/tex.mjs';
import {textures} from '../web/portcolor-tex.mjs';
const {near,report,vec}=suite('tex');
const before=original.KIT.tex,after=textures(I);
const points=[[0,0,0],[.5,.5,.5],[-1,-1,-1],[.1,-.2,.3],...Array.from({length:18},()=>vec(3,12))];
const frame={t:.5};
function compare(name,...args){
  const a=before[name](...args),b=after[name](...args);
  assert.equal(a.length,b.length);
  for(const point of points)near(a(...point,frame),b(...point,frame),name,0);
}
for(const scale of [-1.2,0,1,4]){
  compare('checker',scale);
  compare('white',scale);
  for(const oct of [undefined,-1,0,1,3.5,9])compare('noise',scale,oct);
  for(const options of [null,{warp:2,sharp:.45,dir:[1,.5,-2]},{sharp:-.125}])compare('wave',scale,options);
  compare('brick',scale,2);
  compare('brick',2,scale,{dir:'z',mortar:0,offset:-.75});
}
const field=(x,y,z,A)=>{assert.equal(A,frame);return x+y-z+A.t;};
for(const lo of [-2,2,8])compare('range',field,lo,2,8,-4);
compare('gradient',[1,1,1],[1,1,1]);
compare('gradient',[3,4,1],[-3,2,.5]);
compare('curve',field,[[-1,0],[0,.5],[0,1],[2,1.2]]);
compare('curve',field,[[0,2]]);
compare('step',field,new Set([4,0,1,-2]));
compare('step',field,[]);
const a=[1,0,0],b=[3,2,1],left=before.gradient(a,b),right=after.gradient(a,b);
a[0]=-1;b[2]=9;
near(left(1,1,1),right(1,1,1),'live origin',0);
assert.throws(()=>after.curve(field,[])(0,0,0,frame),TypeError);
report();
