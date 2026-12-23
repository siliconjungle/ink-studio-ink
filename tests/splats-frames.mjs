import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/frames.mjs';
import {frames} from '../web/splats-frames.mjs';

const {near,vec,report}=suite('Packed pose and splat motion');
const {M,splatFrames:A}=original.KIT,B=frames(I,original.SurfaceLook);
const data=new Float32Array(256),pix=new Float32Array(128);
for(let i=0;i<16;i++){
  data.set([1.25,2,-3,.6,1,.1,.2,0xffee00,2,.3,3,i,0,1,.25,-.25],i*16);
  pix.set([1,0,0,1,2,3],i*8);
}
const previous=Float32Array.from(vec(256));
for(let q=0;q<256;q+=16){
  previous[q+3]=q===0?0:1;
  previous[q+11]=q===16?4:data[q+11];
}
for(const alpha of [0,.3,.5,1]){
  const visible=(_,q)=>q!==32;
  const expected=A.interpolatePose(previous,data,alpha,{visible});
  const out=data.slice();
  assert.equal(B.interpolatePose(previous,out,alpha,{out,visible}),out);
  near(expected,out,'packed pose',0);
}
assert.throws(()=>B.interpolatePose(previous,data,.5,{out:previous}),RangeError);
assert.throws(()=>B.interpolatePose(previous,data,NaN),TypeError);
const bones=new Float32Array([1,0,0,0,1,0,0,0,1,1,2,3,0,0,1,0,1,0,-1,0,0,3,2,1]);
const world={data,pix,anim:{bones}};
for(const time of [-2.7,0,.125,1.9]){
  const a=A.create(world,time,M),b=B.create(world,time,M);
  for(let i=0;i<16;i++){
    const u=a(i),v=b(i);
    near(u.normal,v.normal);
    near(u.rest,v.rest);
    for(const key of ['position','opacity','covariance','basis'])near(u[key](),v[key](),key+i);
    for(const key of ['worldCovector','restNormal','worldNormal']){
      const axis=vec();
      near(u[key](axis),v[key](axis),key+i);
    }
    for(const key of ['localDirection','localOffset']){
      const axis=vec();
      near(u[key](...axis),v[key](...axis),key+i);
    }
    const basis=vec(9);
    near(A.covariance(data,16*i,basis,M),B.covariance(data,16*i,basis,M));
  }
}
report();
