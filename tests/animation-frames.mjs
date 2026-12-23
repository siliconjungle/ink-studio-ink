import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/frames.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {frameSystems} from '../web/animation-frames.mjs';

const {near,report}=suite('Frame splat pool, snapshots, swept geometry, paged vortices and dirty rows');
const A=original.KIT,B=frameSystems(I,deformation(D,math(G)));
function builder(count=3){
  const calls=[];
  return {P:[[0,0,0],[127,56,226],[16,28,99]],count:()=>count,iso(...args){calls.push(args);count++;},calls};
}
function stage(N){
  const D=new Float32Array(N*16).fill(-.25),rows=new Uint8Array(Math.ceil(N/512)),touched=[];
  return {D,N,rows,base:D.slice(),physicsOwned:{4:true,278:true,527:true},touched,
    touch(id){rows[id>>9]=1;touched.push(id);}};
}
function pool(K){
  const b=builder(),s=stage(9),p=K.pool(b,6,i=>({nd:!!i,id:i}));
  const ids=[];
  for(let i=0;i<22;i++){
    const j=p.take();ids.push(j);
    p.put(s,j,i,i*.2,-i,.1,12345,1.3,i%2?[.1,.4,.2]:null,i*.2);
  }
  p.hide(s,4);p.hide(s,7);
  return {calls:b.calls,ids,live:p.live,D:s.D,rows:s.rows,base:s.base};
}
near(pool(A),pool(B),'pool',0);
const origin=[1,.25,-.125],center=[1,2,3],matrix=[.7,-.1,.15,.4,.9,0,.1,.11,1.2];
function setup(K){
  const count=296,data=new Float32Array(16*count);
  for(let i=0;i<count;i++)data.set([.12*i,i%3,-i*.3,i%11?.93:0,.3,.02,.1,i+16,.5,.13,.7,65535-i],i*16);
  const model=K.frameSplats.capture({data,count},origin),small=K.frameSplats.capture({data,count},undefined,{indices:[1,3,11,1,5]});
  assert.ok(Object.isFrozen(model));
  data.fill(0);
  const b=builder(),cap=1200,s=stage(cap+3),ok=[];
  let captured,render;
  const system=K.frameSplats(b,cap,(draw,dt,t)=>{
    captured=draw;
    render(draw,dt,t);
    ok.push(draw.count);
  });
  assert.throws(()=>system.update(0,0,s));
  assert.throws(()=>system.bind({...s,N:cap}));
  system.bind(s);assert.throws(()=>system.bind(s));
  function run(callback){
    s.rows.fill(0);
    ok.length=s.touched.length=0;
    render=(draw,dt,time)=>callback(draw,ok,{model,small,system,s,dt,time});
    system.update(.025,.3,s);
    assert.throws(()=>captured.count);
    return {ok,D:s.D,base:s.base,rows:s.rows,touched:s.touched};
  }
  return {run,model,b};
}
const a=setup(A),b=setup(B);
assert.equal(a.model.count,b.model.count);
assert.equal(a.b.calls.length,b.b.calls.length);
const sections=[{base:[0,0,0],tip:[1,0,0]},{base:[0,1,0],tip:[1,1,0]}];
const repeated=[sections[0],sections[0],{base:center,tip:center},sections[1]];
const cases=[
  (d,o,{system,s,dt,time})=>{
    assert.throws(()=>system.update(0,0,s));
    o.push(dt,time,d.point(center),d.point(origin,{density:0}),d.streak(center,origin,{rgb:[.4,.5,.25],depth:true}),
      d.streak(origin,center,{color:2,width:.2,density:3.4,emissive:false}));
  },
  (d,o)=>o.push(d.vortex(center,{arms:4,segments:141,axis:[1,.5,.15],turns:-1.3,phase:2}),
    d.vortex(origin,{arms:2,segments:58,radius:.64,depth:true}),d.vortex(center,{segments:220})),
  (d,o)=>o.push(d.sweep(sections,{spacing:.05}),d.sweep(sections,{spacing:.05}),d.count,
    d.sweep(sections,{density:0}),d.sweep(repeated,{spacing:.12})),
  (d,o,{model,small})=>{
    o.push(d.model(model,origin,{matrix,opacity:.7}),d.model(model,center,{color:2}),d.model(model,origin,{opacity:0}));
    const map=p=>{o.push(d.count);return [p[0]**2,p[1]+.2,p[2]-.1*p[0]];};
    o.push(d.model(small,origin,{deform:map,matrix,opacity:.5}));
    map.jacobian=p=>[2*p[0],0,0,0,1,0,-.1,0,1];
    o.push(d.model(small,center,{deform:map,matrix,color:1}));
  },
  (d,o)=>o.push(d.sweep(repeated,{spacing:.16,emissive:true}),d.vortex(origin,{arms:1,segments:1,height:0,radius:0})),
  d=>{
    for(const invoke of [()=>d.streak(origin,[NaN,2,3]),()=>d.point(origin,{color:3}),()=>d.point(origin,{width:0}),
      ()=>d.vortex(center,{axis:[0,0,0]}),()=>d.sweep([]),()=>d.model({},center)])assert.throws(invoke);
  }
];
for(const [i,callback] of cases.entries()){
  const before=a.run(callback),after=b.run(callback);
  for(const key of ['ok','rows','touched'])near(before[key],after[key],key+i,0);
  for(const key of ['D','base'])for(let k=0;k<before[key].length;k++)
    near(before[key][k],after[key][k],key+i+'.'+k,0);
}
for(const api of [A,B]){
  assert.throws(()=>api.frameSplats(builder(),-1,()=>{}));
  assert.throws(()=>api.frameSplats.capture({count:1,data:new Float32Array(12)}));
  assert.throws(()=>api.frameSplats.capture({count:1,data:new Float32Array(16)},origin,{indices:[1]}),RangeError);
}
report();
