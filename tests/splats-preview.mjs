import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/preview.mjs';
import {installPreview} from '../web/splats-preview.mjs';
const {near,report,vec}=suite('Clipped preview bounds, tier budgets, camera and retained assets');
const A=original.KIT.procedural.lod.preview,B={};
installPreview({ink:()=>I,load:p=>p.split('.').reduce((v,k)=>v[k],original),provide:(p,f)=>B[p.split('.').pop()]=f});
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const levels=[1,.25,.04,.002].map((feature,i)=>({feature,work:10**i,build:level=>({i,feature:level.feature})}));
const world={cam:{target:[0,0,0],dist:4,yaw:.1,pitch:.25},radius:4};
const frame={width:800,height:600,pixelSize:3};
near(A.camera(world,frame),B.camera(world,frame));
for(const basis of [undefined,[[1,0,0],[0,.8,.6]]]){
  const opts={bounds,levels,basis,minWorldSize:.01,maxWork:130};
  const a=A.create(opts),b=B.create(opts);
  for(const ortho of [true,false])for(let i=0;i<70;i++){
    const [x,y,z]=vec(3,4);
    const view={view:[1,0,0,0,0,.8,-.6,0,0,.6,.8,0,x,y,z,1],width:256,height:144,focal:60,ortho,near:.3,far:3};
    near(A.project(bounds,view,basis),B.project(bounds,view,basis));
    near(a.inspect(view),b.inspect(view));
    near(A.surfaces([a],view),B.surfaces([b],view));
    assert.strictEqual(b.select(view).asset,b.select(view).asset);
  }
}
near(A.menger().levels,B.menger().levels);
const small={bounds,depth:2,build:(layout,level)=>({work:level.work,id:level.id})};
near(A.tiling(small).select(A.camera(world,frame)),B.tiling(small).select(B.camera(world,frame)));
report();
