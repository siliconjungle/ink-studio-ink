import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {routes} from '../web/geometry-routes.mjs';
import * as module from '../build/geometry/routes.mjs';

const P=original.KIT.procedural,A=P.routes,B=routes(module,P.data);
const {near,vec,report}=suite('Measured paths, closest frames, perimeter offsets and fitted intervals');
function same(a,b){
  let expected;
  try{expected=a();}catch(error){
    assert.throws(b,{name:error.name,message:error.message});
    return null;
  }
  return [expected,b()];
}
function paths(pair){
  if(!pair)return;
  const [a,b]=pair;
  assert.deepEqual(Object.keys(b),Object.keys(a));
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.points)&&Object.isFrozen(b.points[0]));
  for(const key of ['length','points','bounds','breaks'])near(a[key],b[key],key);
  for(const t of [0,1,1.2,-1,.5,...a.breaks.slice(0,24),...vec(15)])near(a.sample(t),b.sample(t),'station');
  for(const p of [[0,0,0],...a.points.slice(0,8),...Array.from({length:8},()=>vec(3,10))])
    near(a.closest(p),b.closest(p),'closest');
  assert.throws(()=>b.sample(Infinity),/finite arc coordinate/);
  assert.throws(()=>b.closest([1,2,NaN]),/finite point/);
}
for(const count of [2,3,4,5,17,31,106,1025]){
  const points=Array.from({length:count},(_,i)=>i<2?[0,i,0]:vec(3,5));
  const opts={up:count%2?[0,1,0]:vec()};
  const a=A.polyline(points,opts),b=B.polyline(points,opts);
  points[0].fill(10);
  paths([a,b]);
  if(count>31)continue;
  for(const distribution of ['floor','round','ceil'])for(const preserveCorners of [true,false]){
    const options={key:'桥',pitch:a.length/7.5,preserveCorners,distribution,gap:.002,from:.12,to:.83};
    const rows=same(()=>A.layout(a,options),()=>B.layout(b,options));
    if(rows){near(rows[0],rows[1],'layout');assert.ok(Object.isFrozen(rows[1]));}
  }
}
const square=[[1,-1],[1,1],[-1,1],[-1,-1]];
for(const outline of [square,[...square].reverse(),[[0,3],[1,2],[3,0],[0,-3],[-3,0]],
  Array.from({length:27},(_,i)=>[Math.cos(2*Math.PI*i/27),Math.sin(2*Math.PI*i/27)])]){
  for(const direction of ['forward','backward','shortest','longest']){
    for(const offset of [0,.13]){
      const options={direction,offset};
      const start=vec(3,4),end=vec(3,4);
      paths(same(()=>A.aroundConvex(outline,start,end,options),()=>B.aroundConvex(outline,start,end,options)));
    }
  }
}
paths([A,B].map(R=>R.aroundConvex(square,[1,1,0],[1,1.4,0])));
for(const action of [
  R=>R.polyline([[0,1,1]]),R=>R.polyline([[0,0,0],[0,0,0]]),
  R=>R.polyline([[0,0,0],[0,0,1]],{up:[0,0,0]}),
  R=>R.aroundConvex(square,[1,0,0],[1,0,0]),
  R=>R.aroundConvex([[0,0],[0,1],[0,3]],vec(),vec()),
  R=>R.aroundConvex([...square,square[0]],vec(),vec()),
  R=>R.aroundConvex([...square,[0,0]],vec(),vec()),
  R=>R.layout({length:2,sample(){},breaks:[.1,.1]},{pitch:1}),
  R=>R.layout(R.polyline([[0,0,0],[1,1,0]]),{pitch:1e-6,budget:10}),
  R=>R.layout(R.polyline([[0,0,0],[1,1,0]]),{pitch:1,gap:1})
])assert.equal(same(()=>action(A),()=>action(B)),null);
for(const distribution of ['floor','round','ceil']){
  const run=R=>{
    const calls=[];
    const sample=t=>{calls.push(t);return {point:[t,t*2,1],extra:{t}};};
    const out=R.layout({sample,length:6,breaks:[.25,.5]},{pitch:.44,distribution,from:.2,to:.88});
    return {calls,out};
  };
  near(run(A),run(B),'custom station ordering',0);
}
report();
