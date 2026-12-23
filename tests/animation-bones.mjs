import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/bones.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as linked} from '../build/studio/linked.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {bones} from '../web/animation-bones.mjs';

const {near,vec,report}=suite('GPU bone tagging, blended skinning, impact clocks, world warps and CPU covariance');
const K=original.KIT,A=K.bones,geometry=math(G),deform=deformation(D,geometry);
const B=bones(I,deform,path=>{
  if(path==='KIT.acts.kick')return linked.impactKick;
  if(path==='KIT.acts.ACTION')return K.acts.ACTION;
  throw Error('Unexpected dependency '+path);
});
function source(n){
  const data=Float32Array.from(vec(n*16));
  for(let i=0;i<n;i++){
    const k=i*16;
    data[k+11]=i%6===1?27:i%6===2?6:i%6===3?16:i%6===4?0:i%6===5?11:0;
    if(i%6===1)data.set([1,1.9,.022],k+12);
    if(i%6===4)data.set([.25,.32,0,-161291.375],k+12);
  }
  return {count:n,data};
}
function recipe(n){
  const ids=Array.from({length:n},(_,i)=>i);
  return {ids,bid:Uint16Array.from(ids,i=>i%4),bid2:Uint16Array.from(ids,i=>(i+1)%4),
    w2:Float32Array.from(ids,i=>i%3===0?0:(i%13)/13)};
}
function transforms(time){
  const out=new Float32Array(5*12);
  for(let i=0;i<5;i++){
    const axis=K.V.norm([Math.cos(i),1,Math.sin(i)]);
    const turn=K.M.rot(axis,time*.5+i);
    out.set([...K.M.mul(turn,[1.05,0,0,0,1,.1,0,0,.85]),.25*i,.5*time,i-.1],i*12);
  }
  return out;
}
for(const n of [1,6,257,521]){
  const a=source(n),b=structuredClone(a),{ids,bid,bid2,w2}=recipe(n);
  const repeated=ids.concat(0);
  const l=A.tag(a,repeated,bid,bid2,w2),r=B.tag(b,repeated,bid,bid2,w2);
  near(l,r,'tag',0);
  near(a.data,b.data,'packed stream',0);
  assert.equal(B.posed(b),b.data);
  a.anim={bones:transforms(.2),boned:l.boned};
  b.anim={bones:transforms(.2),boned:r.boned};
  const expected=A.posed(a),actual=B.posed(b);
  near(expected,actual,'baked positions and covariance',0);
  assert.equal(B.posed(b),actual);
  a.data[11]=b.data[11]=5;
  near(A.posed(a),B.posed(b),'already released',0);
}
function actor(api,world,definition){
  const log=[],M=transforms(0);
  const anim=api.bind(world,{...definition,M,react:true,pose(time,dt){log.push(['pose',time,dt]);M.set(transforms(time));},
    meshBindings:[{pose(m){log.push(['mesh',m[1]]);}}],
    curveBindings:[{pose(w,{bones,time,dt,rows}){assert.equal(w,world);log.push(['curve',time,dt,rows[0],bones[7]]);}}],
    correctPose(m){log.push(['correct',m[2]]);return m;}
  });
  assert.equal(anim,world.anim);
  anim.physicsOwned=new Uint8Array(world.count);
  if(world.count>5)anim.physicsOwned[5]=1;
  return {log,M,anim};
}
for(const n of [8,521]){
  const left=source(n),right=structuredClone(left),definition=recipe(n);
  const a=actor(A,left,definition),b=actor(B,right,definition);
  near(a.anim.base,b.anim.base,'base',0);
  near(a.anim.size,b.anim.size,'size',0);
  near(a.anim.boned,b.anim.boned,'gpu rows');
  near(a.anim.poke([100,100,50],[1,0,0]),b.anim.poke([100,100,50],[1,0,0]),'miss');
  const hit=Array.from(A.posed(left).subarray(0,3));hit[2]-=1;
  near(a.anim.poke(hit,[0,0,1]),b.anim.poke(hit,[0,0,1]),'nearest poke',0);
  let time=0;
  const warp=([x,y,z])=>[x+.03*y,y-.015*z,z+x*.025];
  for(const dt of [0,.015,.02,.02,.02,.3,.3,.01,.06,.2,.42,.2]){
    time+=dt;
    if(time>.2&&time<1)a.anim.warp=b.anim.warp=warp;
    if(time>=1)a.anim.warp=b.anim.warp=null;
    if(dt===.01){
      a.anim.flinch(null,{kind:'tree',k:.4});
      assert.equal(b.anim.flinch(null,{kind:'tree',k:.4}),b.anim);
    }
    near(a.anim.update(dt,time),b.anim.update(dt,time),'updated');
    near(a.anim.bones,b.anim.bones,'palette',0);
    near(a.anim.rows,b.anim.rows,'dirty pages',0);
    near(a.anim.kick,b.anim.kick,'kick');
    assert.deepEqual(right.data,left.data,'CPU transformed rows '+time);
    assert.deepEqual(B.posed(right),A.posed(left),'GPU readback '+time);
  }
  near(a.log,b.log,'binding clocks and callback order',0);
}
report();
