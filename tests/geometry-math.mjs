import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math,quaternion} from '../web/geometry.mjs';
import {numberValue} from '../web/numeric-values.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as q} from '../build/geometry/quaternion.mjs';

const {near,calls,random,number,vec,report}=suite('KIT math and quaternions');
const K=math(m),J=original.KIT;
K.Q=quaternion(q,K.V);
const V=calls(J.V,K.V),M=calls(J.M,K.M),Q=calls(J.Q,K.Q),scalar=calls(J,K),ease=calls(J.ease,K.ease);
for(const name of ['V','M','Q','ease'])assert.deepEqual(Object.keys(K[name]).sort(),Object.keys(J[name]).sort());
M('id');Q('id');
M('polar',new Float32Array([.322,.2,.9,-1,.4,.7,.1,.7,.21]));
for(const value of [Infinity,-Infinity,NaN,-0,0]){
  for(const op of ['sin','cos'])assert.equal(numberValue(m[op](value)),Math[op](value));
}
for(const value of [Infinity,-Infinity,NaN,Number.MAX_VALUE,-Number.MAX_VALUE]){
  scalar('wobble',value,2);
  scalar('wobble',.5,value);
  scalar('settle',.5,2,value,1.3);
  for(const args of [[value,1,0],[1,value,0],[1,0,value],[value,value,value]]){
    near(J.hash(...args),numberValue(m.hash(...args)),'non-finite hash');
    near(J.hash(...args),K.hash(...args),'public hash');
  }
}
scalar('hash');
for(let exponent=19;exponent<=1023;exponent+=3)for(const sign of [-1,1]){
  const value=sign*2**exponent*1.2356711;
  near(Math.sin(value),m.sin(value),'wide sine',3e-15);
  near(Math.cos(value),m.cos(value),'wide cosine',3e-15);
}
assert.ok(Object.is(m.abs(0),0));
assert.ok(Object.is(m.abs(-0),0));
V('norm',[0,0,0]);V('norm',[0,0,0],[1,0,0]);V('norm',[1e300,-2e300,3e300]);
M('inv',[1,1,1,1,1,1,1,1,1]);
for(const axis of [[1,0,0],[0,1,0],[0,0,1],J.V.norm([-2,3,1])]){
  for(const a of [0,1e-10,Math.PI-1e-6,Math.PI,-Math.PI]){
    const matrix=J.M.rot(axis,a);
    M('axisAngle',matrix);
    Q('fromMatrix',matrix);
  }
}
for(let i=0;i<320;i++){
  const a=vec(),b=vec(),c=vec(),t=number(2),axis=J.V.norm(a),angle=number(100);
  const A=vec(9),B=vec(9),R=J.M.rot(axis,angle);
  for(const name of ['add','sub','dot','cross','dist'])V(name,a,b);
  for(const name of ['norm','len','perp'])V(name,a);
  V('mul',a,t);V('lerp',a,b,t);V('mad',a,b,t);
  M('rot',axis,angle);M('mul',A,B);M('app',A,a);M('cols',a,b,c);M('axisAngle',R);
  M('aim',axis,J.V.norm(b));M('stretch',axis,t,i%2);
  for(const name of ['det','tr','inv','polar'])M(name,A);
  M('turnOf',A,R,i%11);
  const x=vec(4),y=vec(4);
  for(const name of ['normalize','toMatrix','inverse'])Q(name,x);
  Q('fromMatrix',R);Q('rotate',x,b);Q('angle',x,y);Q('mul',x,y);
  Q('slerp',x,y,t);Q('nlerp',x,y,t);Q('fromAxisAngle',a,angle);
  for(const key of Object.keys(J.ease))ease(key,t);
  scalar('mix',a[0],b[0],t);scalar('clamp',t,-1,1);scalar('frac',t);
  scalar('wobble',t,i%3);scalar('settle',t,2,5,1.3);
  scalar('kf',t,[-1,1,.3,2,'bounce',.9,7,'step',1,6]);
  near(J.hash(...a),K.hash(...a),'hash');
}
for(const seed of [0,-30,18.25,0xffffffff,4294967297]){
  J.seed(seed);K.seed(seed);
  for(let i=0;i<256;i++)scalar('rnd');
}
for(const start of [-1,[1,2],vec(7)]){
  const a=J.spring(start),b=K.spring(start);
  const x=b.x;
  for(let i=0;i<80;i++){
    const target=Array.isArray(start)?vec(start.length):number();
    const dt=random()*.1;
    a.kick(target);b.kick(target);
    near(a.step(target,dt),b.step(target,dt),'spring');
    near(a.v,b.v,'velocity');
    if(Array.isArray(start))assert.equal(b.x,x);
  }
}
for(const method of ['slerp','squad'])for(const closed of [true,false]){
  const keys=Array.from({length:8},()=>vec(4));
  const a=J.Q.spline(keys,{method,closed}),b=K.Q.spline(keys,{method,closed});
  near(a.snapshot(),b.snapshot(),'rotations');
  for(let i=-20;i<=70;i++){
    near(a.sample(i/42),b.sample(i/42),'spline');
    near(a.matrix(i/42),b.matrix(i/42),'spline matrix');
  }
}
for(const run of [Q=>Q.normalize([0,0,0,0]),Q=>Q.normalize([1,2,3]),Q=>Q.fromAxisAngle([0,0,0],0),
  Q=>Q.fromMatrix([1,0,0,0,1,0,0,0,-1]),Q=>Q.spline([]),Q=>Q.slerp(Q.id(),Q.id(),NaN)]){
  assert.throws(()=>run(J.Q),e=>{
    assert.throws(()=>run(K.Q),{name:e.name,message:e.message});
    return true;
  });
}
report();
