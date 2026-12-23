import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/grid.mjs';
import {stageQueries} from '../web/animation-grid.mjs';

const {near,vec,random,report}=suite('Rest grid cell order and live stage ray picking');
const A=original.KIT,B=stageQueries(I);
function scene(N){
  const D=new Float32Array(16*N),bid=new Uint16Array(N);
  for(let i=0;i<N;i++){
    D.set([...vec(3,1.7),i%5?1.25:.95],16*i);
    bid[i]=i%13;
    if(i%19===0)D[i*16+1]=-50.001;
    if(i%23===0)D[i*16+3]=0;
  }
  if(N>513){
    D.set([0,0,.4,1],511*16);
    D.set([0,0,.3,1],512*16);
    D.set([0,0,.3,1],513*16);
  }
  return {N,D,base:D.slice(),rig:{bid}};
}
function hits(g,p,r){
  const out=[];
  g.near(...p,r,(id,d)=>out.push([id,d]));
  return out;
}
for(const N of [0,1,61,517,1033]){
  const st=scene(N);
  for(const cell of [undefined,0,.26,.73]){
    const a=A.grid(st,cell),b=B.grid(st,cell);
    for(const key of ['lo','hi','dim','cell','next','head'])near(a[key],b[key],key,0);
    for(const p of [a.lo,a.hi,[0,0,0],...Array.from({length:18},()=>vec(3,2))])
      near(a.cellOf(...p),b.cellOf(...p),'index',0);
    for(const r of [0,-.2,.33,.9,5]){
      const p=vec();
      near(hits(a,p,r),hits(b,p,r),'visits',0);
    }
  }
  for(let i=0;i<41;i++){
    const o=vec(),d=vec(),reach=i%3?random():0;
    near(A.pick(st,o,d,reach),B.pick(st,o,d,reach),'ray',0);
  }
}
const st=scene(514);
st.D.fill(0,0,511*16);
const origin=[0,0,0],ray=[0,0,1];
assert.equal(B.pick(st,origin,ray).i,512);
st.D[512*16+3]=.95;
assert.equal(B.pick(st,origin,ray).i,513);
st.D[513*16+1]=-50.2;
assert.equal(B.pick(st,origin,ray).i,511);
delete st.rig;
near(A.pick(st,origin,ray),B.pick(st,origin,ray),'part fallback',0);
function edit(K){
  const base=new Float32Array(3*16);
  for(let i=0;i<3;i++)base.set([i*.02,0,0,1],16*i);
  const g=K.grid({N:3,base}),visited=[];
  g.near(0,0,0,.5,(i,d)=>{
    visited.push([i,d]);
    if(i===2)base[16]=2;
  });
  g.next[2]=-1;
  return [visited,hits(g,origin,3)];
}
near(edit(A),edit(B),'live callback edits',0);
report();
