import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import * as module from '../build/portagents/mesh.mjs';
import {installMeshContacts} from '../web/portagents.mjs';

const {near,report}=suite('mesh contacts'),P=original.KIT.procedural,api={};
installMeshContacts({compiledModule(key){assert.equal(key,'portagents_mesh');return module;},
  load(key){assert.equal(key,'KIT.procedural.data.freeze');return P.data.freeze;},
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(path,'KIT.procedural.contacts.'+key);assert.equal(partial,key==='index');assert(!api[key]);api[key]=fn;
  }});
function check(key,run){
  const expected=run(P.contacts),actual=run(api);
  assert.deepEqual(actual,expected,key);near(expected,actual,key,0);
}
function fail(run){try{run();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
function cube(x=0,y=0,z=0,split=false){
  const p=[[-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1],[-1,-1,1],[1,-1,1],[1,1,1],[-1,1,1]]
    .map(([a,b,c])=>[a+x,b+y,c+z]);
  const faces=[[0,3,2,1],[4,5,6,7],[0,1,5,4],[3,7,6,2],[0,4,7,3],[1,2,6,5]];
  const positions=Float64Array.from(faces.flatMap(([a,b,c,d])=>[a,b,c,a,c,d].flatMap(i=>p[i])));
  const groups=faces.map((_,i)=>({start:6*i,count:6,surface:split?'f'+i:'shell',owner:'side'+i}));
  return {positions,groups};
}
const empty={positions:[],groups:[]},origin=[0,0,0],far=[5,0,0],left=[-5,0,0];
function probes(index){
  const {triangles,bounds}=index;
  assert(Object.isFrozen(index)&&Object.isFrozen(triangles));
  if(bounds)assert(Object.isFrozen(bounds));
  const results=[];
  for(const region of [{min:[-5,-5,-5],max:[5,5,5]},{min:origin,max:[1,1,1]},{min:origin,max:origin}])
    results.push(index.query(region).map(face=>triangles.indexOf(face)));
  for(const p of [origin,far,[1,1,1],[1.000001,0,0],[1.00002,0,0],[.31,.21,-.4],[-.33,1,.25],[-1,0,0]]){
    results.push(index.onSurface(p),index.contains(p),index.contains(p,false),index.contains(p,'surface'));
  }
  for(const [a,b] of [[left,far],[left,origin],[[0,1,-2],[0,1,2]],[[2,2,2],[-2,-2,-2]],[far,far]])
    results.push(index.crossings(a,b));
  for(const [p,d,max] of [[left,[3,0,0],4],[origin,[1,1,1],10],[origin,[0,0,1],.1],
    [left,origin,20],[far,[-.71,.07,0],10],[[1,1,1],[1,0,0],.1]]){
    const hit=index.raycast(p,d,max);
    if(hit)assert(!Object.isFrozen(hit.n));
    results.push(hit);
  }
  return {triangles,bounds,results};
}
for(const filter of [undefined,[],['f1'],['f3','f5']])
  check('index',C=>{
    const mesh=cube(0,0,0,true),index=C.index(mesh,{surfaces:filter});
    mesh.positions.fill(9);mesh.groups[0].owner='changed';
    return probes(index);
  });
check('degenerate',C=>probes(C.index({positions:Array(9).fill(0),groups:[{start:0,count:3}]})));
check('intersections',C=>{
  const a=C.index(cube()),b=C.index(cube(.5,.4,.6)),split=C.index(cube(.5,.4,.6,true));
  const plane=C.index({positions:[-3,0,-3,3,0,-3,0,0,4],groups:[{start:0,count:3,surface:'plane'}]});
  return [C.intersections(a,b),C.intersections(b,a),C.intersections(a,split),C.intersections(plane,a),
    C.intersections(a,a),C.intersections(plane,plane),C.intersections(C.index(empty),a),
    C.intersections(C.index(cube(8)),a),fail(()=>C.intersections(a,b,{maxPairs:1}))];
});
check('shared surface labels',C=>{
  const a=cube(),b=cube(.45,.51,.8);
  const names=['z','a','😀','z',undefined,{layer:1}];
  a.groups.forEach((g,i)=>{g.surface=names[i];});
  b.groups.forEach((g,i)=>{g.surface=names[5-i];});
  const left=C.index(a),right=C.index(b);
  return [C.intersections(left,right),C.intersections(right,left)];
});
check('clipCurve',C=>{
  const a=C.index(cube()),b=C.index(cube(1)),e=C.index(empty);
  const solids=[{id:'😀',index:a},{id:'￿',index:a},{id:'a',index:a},{id:'z',index:a},{id:'a',index:a},{id:'y',index:b},{id:'empty',index:e}];
  return [C.clipCurve([left,far],solids),C.clipCurve([left,origin,far,far,left],solids),
    C.clipCurve([origin,far],solids),C.clipCurve([left,left,far],[]),C.clipCurve([origin,[.2,0,0]],solids),
    ...[true,false].map(boundaryInside=>C.clipCurve([[-3,1,0],[3,1,0]],[{id:'a',index:a,boundaryInside}]))];
});
check('validation',C=>{
  const index=C.index(cube());
  return [()=>C.index(null),()=>C.index(empty,{maxTriangles:0}),()=>C.index(empty,{surfaces:[1]}),
    ()=>C.index(cube(),{maxTriangles:1}),()=>C.index({...cube(),groups:[{start:1,count:3}]}),
    ()=>index.query({min:far,max:origin}),()=>index.raycast(origin,far,-1),()=>index.onSurface([1,2]),
    ()=>index.contains(null),()=>index.crossings(origin,[]),()=>C.intersections({...index},index),
    ()=>C.intersections(index,index,{maxPairs:0}),()=>C.clipCurve([],[]),()=>C.clipCurve([left,far],[{index,id:''}]),
    ()=>C.clipCurve([left,far],[{index:{...index},id:'x'}])].map(fail);
});
report();
