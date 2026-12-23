import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/footprints.mjs';
import {functions as tiles} from '../build/splats/tiles.mjs';
import {installFootprints} from '../web/splats-footprints.mjs';

const {near,calls,number,vec,report}=suite('SplatFootprints geometry and raster coverage');
const J=original.SplatFootprints,K={},partial=[];
installFootprints({
  ink:()=>tiles,
  original:path=>path.split('.').reduce((o,k)=>o[k],original),
  provide(path,fn,options){
    const [group,name]=path.split('.');
    assert.equal(group,'SplatFootprints');
    assert.equal(typeof J[name],'function');
    assert(!Object.hasOwn(K,name));
    if(options?.partial)partial.push(name);
    K[name]=fn;
  }
},I);
assert.deepEqual(partial,[]);
const compare=calls(J,K);
const center=[.15,-.1,-3],origin=[0,0,0],frame=[-.9,.1,.02,.3,.7,-.04];
const view={view:new Float32Array([1,0,0,0,0,1,0,0,0,0,1,0,.01,.2,0,1]),
  width:321,height:201,tangent:.72,clipNear:.01};
const cov=[.4,.03,.01,.25,-.03,.2];
for(const spec of [
  'circle',{shape:'square',softness:0},'wedge',{shape:'star',tips:7,depth:'plane'},
  {shape:'cross',rotation:.7,stretch:[.7,1.2]}, {shape:'chip',seed:4294967295},
  {shape:'polygon',vertices:[[-1,-1],[.9,-.2],[.7,.8],[-.3,.4]]},
  {shape:'mask',mask:{width:3,height:2,alpha:[255,127,128,0,255,0]}}
]){
  const p=J.prepare(spec);
  compare('frameTransform',p,1,2,2,4);
  compare('frameTransform',p,0,1,1e-11,0);
  compare('transform',p,0,0,0);
  compare('sample',p,null,1,1);
  for(const x of [-2,-1.5,-1,0,.4,1,1.5,2])compare('distance',p,x,-x);
  const map=compare('frameTransform',p,-.7,.2,.3,1);
  compare('transform',p,.45,-.08,.2);
  for(let i=0;i<48;i++){
    const x=number(1.6),y=number(1.6);
    compare('coverage',p,x,y);
    compare('sample',p,map,x,y);
    const camera={...view,ortho:!!(i&1),snap:!!(i&2)};
    compare('rayCoverage',p,cov,center,origin,[x/3,y/3,-1],camera,i&4?frame:undefined);
  }
  for(const api of [J,K]){
    assert.throws(()=>api.rayCoverage(p,cov,center,origin,[0,0,-1],{...view,variance:-1}),TypeError);
  }
  // Compare whole scanlines to catch mirrored silhouettes and half-pixel shifts.
  const scan=api=>Uint8Array.from({length:129},(_,i)=>Math.round(255*api.sample(p,map,(i-64)/48,.17)));
  near(scan(J),scan(K),p.shape);
  for(const ray of [[0,0,1],[1,0,0]])compare('rayCoverage',p,cov,center,origin,ray,view);
  compare('rayCoverage',p,cov,[0,0,0],origin,[0,0,-1],view);
}
for(const direction of [[0,0,-1],[0,0,1],[.2,.1,-1]]){
  compare('planeSample',center,frame,origin,direction);
  compare('planeSample',Float32Array.from(center),Float32Array.from(frame),Float32Array.from(origin),direction);
  compare('planeSample',center,[1,0,0,2,0,0],origin,direction);
}
const axes=vec(9),frames=Float32Array.from(frame);
for(const api of [J,K])assert.equal(api.posedFrame({splatFootprints:{frames}},2),null);
const carried=api=>{
  const out=Float32Array.from([...frame,1,2,3]);
  api.carryFrame(out,2,out,0,axes,-.7);
  return out;
};
near(carried(J),carried(K),'overlapping frame storage');
const separate=api=>{
  const out=new Float64Array(10);
  assert.equal(api.carryFrame(out,1,frames,0,axes),undefined);
  return out;
};
near(separate(J),separate(K),'separate frame storage');
for(const kind of [0,2,3,5,12,13,32768]){
  const data=new Float32Array(16);
  data.set([kind,0,-.7,1.3,.4],11);
  const rest=data.slice();
  rest[11]=12;
  const world={data,rest,splatFootprints:{frames},anim:{bones:Float32Array.from(axes)}};
  for(const time of [-.73,0,.8]){
    compare('posedFrame',world,0,time);
    compare('posedFrame',world,0,time,0);
    compare('posedFrame',{...world,rest:null},0,time);
  }
}
report();
