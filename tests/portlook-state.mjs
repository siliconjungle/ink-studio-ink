import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlook/state.mjs';
import {installState} from '../web/portlook.mjs';

const {near,report}=suite('portlook-state');
const S=original.SpriteSurface,A={},used=new Set();
const lookup=path=>path.split('.').reduce((o,k)=>o[k],original);
installState({ink(name){assert.equal(name,'portlook_state');return I;},original:lookup,load:lookup,
  provide(path,fn,{partial}){
    assert.equal(typeof lookup(path),'function');assert.equal(partial,path!=='SpriteSurface.samplingPlan');
    const key=path.split('.')[1];A[key]=(...args)=>{used.add(key);return fn(...args);};
  }});
function check(name,f){
  const expected=f(S),actual=f(A);
  assert.deepStrictEqual(actual,expected,name);
  near(expected,actual,name);
}
function fails(f){
  try{f();}catch(e){return [e.name,e.message];}
  assert.fail('Expected failure');
}
const frame=[[0,0,0],[2,.2,0],[0,1,0]];
const paint=(x,y)=>[0x123456,0xabcdef,0x55aabb,null][(x+y)%4];
const edits=[{face:'panel',flipU:true,to:{x:0,y:0,width:1,height:2}}];
const key=Symbol.for('ink-studio.spriteSurface.uvSlip');
function build(api,subdivisions=2){
  const q=api.make(6,12);
  const r=q.reserve(4,3,paint,{normal:(x,y)=>x?[x,y,-1]:null});
  q.faceRegion(...frame,r,{id:'panel',castsShadow:true,shadowShell:.1,sampling:{protect:[0x123456]},
    projection:{subdivisions,mapping:'affine',vertexSnap:.5}});
  q.face(...frame,3,2,paint,{id:'edge',sampling:true});
  const mesh={points:[0,0,0,1,0,0,0,1,0],uvs:[0,0,1,0,0,1],triangles:[0,1,2],restPoints:[0,0,0,1,0,0,0,2,0]};
  q.mesh(mesh,1,2,paint,{projection:{subdivisions}});
  q.meshRegion(mesh,r);
  return q.finish();
}
for(const n of [1,2,3,5])check('subdivision '+n,a=>build(a,n));
check('overflow and recovery',a=>{
  const q=a.make(2,1);
  const errors=[fails(()=>q.reserve(1,1,()=>-1)),fails(()=>q.reserve(3,1)),fails(()=>q.reserve(1,1,paint,{normal:()=>[0,0,0]}))];
  q.reserve(2,1,undefined,{rgba:new Uint8Array(8).fill(5),normal:new Uint8ClampedArray(8)});
  errors.push(fails(()=>q.reserve(1,1)));
  return {errors,atlas:q.finish()};
});
function plan(api,atlas){
  const rows=api.samplingPlan(atlas);
  assert.equal(api.samplingPlan(atlas),rows);
  return rows.map(({filter,...row})=>{
    if(!filter)return row;
    const {sample,...data}=filter;
    const values=[[0,0,0,0,0,0],[1,1,2,0,0,2],[2,.7,2,3,-2,4],[.5,1,.5,.6,-1.5,.1],[10,10,2,0,0,2],[256.5,1,9,-.25,1,3],[127,1,260,0,0,4]].map(args=>sample(...args));
    return {...row,data,values};
  });
}
check('sampling across prefix blocks',a=>{
  const width=259,height=3,pixels=new Uint8Array(width*height*4);
  for(let p=0;p<pixels.length;p+=4)pixels.set([p%8,0,255,p%20?128:127],p);
  const region={x:1,y:0,width:258,height};
  const atlas={width,height,pixels,vertices:new Float32Array(60),paletteSampling:[
    {first:0,end:3,region,rule:true},{first:6,end:12,region,rule:{protect:[255,0x0400ff]}}
  ]};
  return plan(a,atlas);
});
check('faces, shells and slips',a=>{
  const atlas=build(a),copy=a.forkGeometry(atlas);
  assert.notEqual(atlas.vertices,copy.vertices);assert.notEqual(atlas.normalPixels,copy.normalPixels);
  a.setShadowShell(copy,'panel',{front:Array.from({length:12},(_,i)=>i/10),back:-.2});
  const before=plan(a,copy);
  a.uvSlip(copy,edits);const ranges=copy[key].ranges,after=plan(a,copy);
  a.uvSlip(copy,[{first:0,count:3,from:{x:0,y:0,width:1,height:1},cells:[1,1],flipV:true}]);
  const explicit=copy[key].ranges;
  a.uvSlip(copy);assert.equal(copy[key],undefined);
  return {atlas,copy,before,ranges,after,explicit,errors:[fails(()=>a.setShadowShell(copy,'edge',1)),
    fails(()=>a.uvSlip(copy,[...edits,...edits])),fails(()=>a.uvSlip(copy,[{face:'bad'}]))]};
});
check('mixed history',a=>{
  const atlas=build(a);
  const rect={x:1,y:1,width:2,height:2},rgba=Uint8Array.from({length:16},(_,i)=>i);
  const before=a.samplingPlan(atlas);
  a.update(atlas,rect,{w:2,h:2,rgba});
  assert.notEqual(a.samplingPlan(atlas),before);
  a.markGeometryDirty(atlas);
  const results=[S.updatesSince(atlas,0),S.geometryUpdatesSince(atlas,0)];
  for(let i=0;i<36;i++){
    const source=i===20?S:a;
    source.markDirty(atlas,rect);
    source.markGeometryDirty(atlas,{first:3,count:3});
  }
  for(const rev of [0,4,5,19,23,36,37,40]){
    results.push(a.updatesSince(atlas,rev),a.geometryUpdatesSince(atlas,rev));
  }
  return {atlas,results,errors:[fails(()=>a.markGeometryDirty(atlas,{count:2})),
    fails(()=>a.markDirty(atlas,{...rect,x:-1})),fails(()=>a.update(atlas,rect,{}))]};
});
check('foreign named faces',a=>{
  const atlas=a.forkGeometry(build(S));a.uvSlip(atlas,edits);a.setShadowShell(atlas,'panel',false);
  return [atlas,atlas[key].ranges];
});
assert.equal(used.size,10);
report();
