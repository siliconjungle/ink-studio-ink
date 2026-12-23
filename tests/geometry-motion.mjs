import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import studio from '../index.cjs';

const {calls,near,number,random,vec,report}=suite('Periodic coordinates, Hermite loops and surface advection');
const A=original.KIT.procedural,B=studio.load().KIT.procedural;
const periodic=calls(A.periodicCoordinates,B.periodicCoordinates);
for(const period of [1,.1,8,3.2,10**-5,5e5]){
  for(const x of [-0,0,-period,period,1e-20,-1e-20,Number.MAX_VALUE,...vec(37,period*8)]){
    periodic('wrap',x,period);
    for(const origin of [0,x,x-period/2,number(8)])periodic('delta',x,origin,period);
  }
  for(const count of [0,1,2,3,10,60,500])periodic('unwrap',new Float64Array(vec(count,period*4)),period);
}
for(const spans of [1,2,5,80]){
  const parts=Array.from({length:spans},(_,i)=>({key:'part'+i,length:1+random()}));
  const a=A.periodicCoordinates.loop(parts),b=B.periodicCoordinates.loop(parts);
  assert.equal(a.length,b.length);
  const check=calls(a,b);
  for(const {key} of parts)for(const n of [0,1,random(),number(40)])check('locate',check('station',key,n));
  for(const api of [a,b]){
    assert.throws(()=>api.locate(NaN),/finite/);
    assert.throws(()=>api.station('absent',0),/known span/);
  }
}
for(const api of [A,B]){
  const {loop}=api.periodicCoordinates;
  for(const parts of [[],[{key:'a',length:0}],[{key:'k',length:1},{key:'k',length:2}],
    [{key:'a',length:1e80},{key:'b',length:1}]])assert.throws(()=>loop(parts),/loop|spans/);
  const {loopTrajectory}=api.motion;
  for(const points of [[],[[1,2,3]],[[1,2,3],{at:1,point:[1,2,3]}],
    [[1,2,3],{at:1e-11,point:[1,2,3]}],[[1,2,3],[1,2,Infinity]]])
    assert.throws(()=>loopTrajectory(points),/Loop/);
}
for(const n of [2,3,8,128])for(const period of [1,1e-5,2.6,1000]){
  const knots=Array.from({length:n},(_,i)=>({point:vec(),at:(i/n)**2,...(i%3?{}:{velocity:vec()})}));
  const settings={period,tension:random()};
  const a=A.motion.loopTrajectory(knots,settings),b=B.motion.loopTrajectory(knots,settings);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.points));
  near(a.points,b.points,'knots',0);
  const times=[0,-period,period,2*period,1e-12,-1e-12,...vec(50,100*period),...knots.map(k=>k.at*period)];
  for(const t of times)near(a.sample(t),b.sample(t),'trajectory',0);
  assert.throws(()=>b.sample(Infinity),/sample time/);
}

const charts=[
  ({surface})=>surface.plane({id:'panel',origin:[.1,1,.5],u:[2,.3,1],v:[-.4,.5,-3]}),
  ({surface})=>surface.cylinder({id:'tube',origin:[-.1,1,-2],height:3,radius:1}),
  ({surface})=>surface.mobius({halfTwists:3}),
  ({surface})=>surface.kleinBottle(),
  ({surface})=>surface.helicoid(),
  ()=>({sample:([u,v])=>({p:[u,v,u*v],n:[1,0,0],tangent:[1,0,0],du:[1,0,0],dv:[2,0,0]})}),
  ()=>t=>({sample:([u,v])=>({p:[u*t,v,-u],n:[1,0,t]})})
];
for(const make of charts)for(const boundary of ['clamp','stop']){
  const input=[[0,0],[.2,.5],[.999,.6],[1,1],{id:'anchor',data:{name:'persistent'},uv:[.5,.5]}];
  const run=(api,record)=>api.motion.surfaceAdvection(make(api),input,{
    time:.25,step:.12,boundary,
    velocity:(x,y,z,t,o)=>{record.push({x,y,z,t,...o});return [2+z,-.3+x,y-t];}
  });
  const pending=[],observed=[],a=run(A,pending),b=run(B,observed),check=calls(a,b);
  check('snapshot');
  for(const dt of [0,.02,.5,.6,1.2])check('advance',dt);
  near(pending,observed,'velocity callback');
  const reset=check('reset');
  assert.ok(Object.isFrozen(reset.particles[4].data));
  near(reset,b.snapshot(),'reset');
}
for(const api of [A,B]){
  let fail=false;
  const carrier={sample:([u,v],time)=>time>=.1&&fail?null:{p:[u,0,v],n:[0,1,0]}};
  const state=api.motion.surfaceAdvection(carrier,[[.5,.5]],{velocity:()=>[1,0,1],step:.1,maxUpdates:2});
  const before=state.snapshot();
  fail=true;
  assert.throws(()=>state.advance(.1),/finite position and normal/);
  assert.deepEqual(state.snapshot(),before);
  fail=false;
  assert.throws(()=>state.advance(1),/step budget/);
  assert.deepEqual(state.snapshot(),before);
  assert.throws(()=>api.motion.surfaceAdvection(api.surface.mobius(),[[.5,.5]],
    {velocity:()=>[1,0,0],wrap:[true,true]}).snapshot(),/joined axes/);
}
report();
