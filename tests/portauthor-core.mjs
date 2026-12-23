import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/core.mjs';
import {installCore as install} from '../web/portauthor.mjs';

const {near,report,vec,number}=suite('authoring construction planes and object points');
const api=new Map(), covered=new Set();
const lookup=path=>path.split('.').reduce((o,k)=>o[k],original);
install({ink:key=>{assert.equal(key,'portauthor_core');return I},original:lookup,
  provide(path,fn,{partial}){
    assert.ok(!api.has(path));
    assert.equal(partial,!['point','project','quantize','transform','read','socketFrames'].includes(path.split('.').at(-1)));
    api.set(path,fn)
  }});
assert.equal(api.size,16);
function compare(domain){
  return (name,...args)=>{
    const path='KIT.authoring.'+domain+'.'+name;
    const ref=lookup(path), fn=api.get(path);
    assert.equal(fn.length,ref.length,path);
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),e=>e.constructor===error.constructor&&e.message===error.message&&e.code===error.code,path);
      return;
    }
    const actual=fn(...args);
    near(expected,actual,path,0);
    assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
    covered.add(path);
    return actual;
  };
}
const plane=compare('constructionPlane'), points=compare('objectPoints');
const identity=plane('resolve');
const camera={eye:[2,3,4],right:[1,0,0],up:[0,1,0],back:[0,0,1]};
for(const raw of [null,{x:1},{grid:0},{grid:[1,-1]},{lock:'y'},{lock:'w'},{up:[0,0,0]},
  {right:[1,1,0]},{rounding:'ceil'},{edgeAnchor:{}},{up:[0,1,NaN]},{right:[1e308,0,0]}])plane('resolve',raw);
for(const lock of [undefined,null,'x','y','z','q']){
  plane('pick',{},camera,{lock});
  plane('pick',{lock:'z'},{...camera,back:[0,0,-1],right:[-1,0,0]},{lock});
}
plane('pick',{},null);
plane('resolve',{right:[Number.MAX_VALUE,Number.MAX_VALUE,0]});
plane('resolve',{right:[0,0,0]});
plane('project',plane('resolve',{grid:Number.MIN_VALUE}),[2,0,0],'grid');
plane('quantize',identity,[1.5,2.4],NaN);
plane('quantize',identity,[1.5,2.4],Infinity);
for(const at of [[1,2],[1.5,2]])plane('quantize',{plane:{grid:1,rounding:'bad'}},at);
plane('pick',{}, {...camera,right:[Math.SQRT1_2,0,-Math.SQRT1_2],back:[Math.SQRT1_2,0,Math.SQRT1_2]});
for(const rounding of ['nearest','floor','ceiling']){
  for(let i=0;i<48;i++){
    const [x,y]=vec(2,3);
    const frame=plane('resolve',{right:[x,y,0],up:[-y,x,0],origin:vec(3,1e5),grid:i%2?[.125,3]:.25,rounding});
    const at=vec(2,16), world=plane('point',frame,at);
    plane('project',frame,world);
    plane('project',frame,vec(3,100),'grid');
    plane('quantize',frame,at);
    plane('quantize',frame,[1-Number.EPSILON,-2-1e-9],1e6);
    plane('quantize',frame,[-1.5,-.5]);
  }
}
for(const at of [[],[NaN,0],null,[0,1,2],new Array(2)]){
  plane('point',identity,at);
  plane('quantize',identity,at);
}
plane('point',plane('resolve',{grid:2}),[Number.MAX_VALUE,0]);
plane('project',identity,[1,2,3],'bad');
plane('project',identity,[Infinity,0,0]);
for(const request of [{kind:'module'},{kind:'module',moduleSize:[3,4]},{kind:'module',moduleSize:-1},
  {kind:'texel'},{kind:'brick'},{kind:'brick',tileset:'missing'},{}])plane('gridPreset',{},request,{projectTexelsPerUnit:32});

const vertices=['a','b','c'].map((id,i)=>({id,position:[[0,0,0],[4,0,0],[1,2,0]][i]}));
const document={id:'mesh',vertices,faces:[{id:'face',corners:vertices.map(({id})=>({id:'corner'+id,vertex:id}))}]};
const mesh=original.KIT.meshTopology.create(document);
const local={position:[2,0,1],direction:[0,4,3]};
const scene={id:'work',topologyMeshes:{mesh:{document,points:{tip:local}}}};
const edge=mesh.edges.find(e=>e.vertices.includes('a')&&e.vertices.includes('b')).id;
const tilt={object:'mesh',edge,from:'a',degrees:30,at:.25};
const anchored={...scene,constructionPlane:plane('tilt',scene,tilt).plane};
plane('forScene',scene);
plane('forScene',anchored);
plane('forScene',{constructionPlane:anchored.constructionPlane});
plane('tilt',anchored,{degrees:-450,from:'b'});
for(const degrees of [-90,0,45,135,360,1e10])plane('tilt',scene,{...tilt,degrees});
plane('snapTo',{constructionPlane:anchored.constructionPlane},{target:[2,0,1]},{detachEdge:true});
for(const change of [{at:2},{from:'c'},{referenceUp:[1,0,0]},{edge:'unknown'},{degrees:NaN}])
  plane('tilt',scene,{...tilt,...change});
for(const target of [[2,0,0],[2,1,0],[-1,0,0]]){
  plane('snapTo',anchored,{target});
  plane('snapTo',anchored,{target},{detachEdge:true});
}
plane('snapTo',scene,{target:[0,0,0]},{detachEdge:1});
for(const request of [{kind:'vertex',object:'mesh',vertex:'b'},{kind:'object-point',object:'mesh',id:'tip'},
  {kind:'vertex',object:'mesh',vertex:'none'},{kind:'average',object:'mesh',selection:original.KIT.meshTopology.select(mesh,{domain:'vertices',ids:['a','b','c']})},
  {kind:'bounds',object:'mesh',selection:original.KIT.meshTopology.select(mesh,{domain:'faces',ids:['face']})},null]){
  plane('originTarget',scene,request);
  plane('snapOrigin',scene,request);
}
points('read');
for(const name of ['_tip','0', '.bad','a.b-c','constructor','prototype','__proto__','A'.repeat(96),'a'.repeat(97),'ž']){
  points('read',{[name]:local});
  points('socketFrames',{[name]:local});
}
for(const map of [null,{p:local},{p:{position:[1e9,0,0]}},{p:{position:[1,2,3],direction:[0,0,0]}},
  {'':local},Object.fromEntries(Array.from({length:129},(_,i)=>['p'+i,local]))]){
  points('read',map);
  points('socketFrames',map);
}
for(let i=0;i<50;i++){
  const row={position:vec(),direction:vec(3,10)};
  points('socketFrames',{first:row,second:{position:vec()}});
  points('transform',row,{matrix:vec(9,2),position:vec(3,number(10))});
}
assert.equal(points('transform',local).direction,local.direction);
points('transform',{position:local.position},{matrix:Array(9).fill(0),position:vec()});
for(const id of ['tip','missing'])points('resolve',scene,{}, {kind:'object-point',object:'mesh',id});
for(const edits of [undefined,{tip:null},{tip:local,next:{position:[0,0,0]}},{bad:{}},null])
  points('plan',scene,{}, {object:'mesh',points:edits});
points('plan',scene,{}, {instance:'unknown'});
assert.deepEqual([...api.keys()].filter(key=>!covered.has(key)),[]);
report();
