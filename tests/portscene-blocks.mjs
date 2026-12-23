import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/core.mjs';
import {functions as B} from '../build/portscene/blocks.mjs';
import {install} from '../web/portscene.mjs';

const {near,report}=suite('voxel surface');
const A={},N=original.KIT.voxelSurface;
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
install({ink:name=>({portscene_blocks:B,portscene_core:I})[name],load:lookup,original(path){
    assert.ok(!path.startsWith('KIT.voxelSurface'));
    return lookup(path);
  },
  provide(path,fn,{partial=false}={}){
    if(!path.startsWith('KIT.voxelSurface.'))return;
    const name=path.split('.').at(-1);
    assert.equal(partial,!['fromSdf','fromMask','groups'].includes(name));
    A[name]=fn;
  }});
assert.equal(Object.keys(A).length,7);
function equal(fn){
  const expected=fn(N),actual=fn(A);
  assert.deepStrictEqual(actual,expected);
  near(expected,actual,'voxel',0);
}
function fail(name,...args){
  let e;
  try{N[name](...args);}catch(error){e=error;}
  assert.ok(e,name);
  assert.throws(()=>A[name](...args),{name:e.name,message:e.message});
}
const grid={dims:[5,4,3],min:[-2,1,-3],size:[.3,.4,.5],origin:[.1,-.2,.3],orientation:[.3,.04,-.1]};
const mask=Uint8Array.from({length:60},(_,i)=>Number(i%5!==1&&i%7!==3&&i%9!==0));
for(const mode of ['slabs','columns','relief','cubes'])for(const axis of [0,1,2]){
  for(const [side,gap] of [[1,0],[-1,.21]])equal(api=>api.fromMask(mask,grid,{axis,mode,side,gap,thickness:.84}));
  equal(api=>api.fromMask(new Uint8Array(60).fill(1),grid,{mode,axis}));
}
equal(api=>api.fromMask(new Uint8Array(60),grid));
fail('fromMask',mask,grid,{maxBlocks:1});
fail('fromMask',mask,grid,{maxFaces:1});
fail('fromMask',mask,grid,{samples:61});
fail('fromMask',Array.from(mask),grid);
fail('fromMask',mask,{...grid,dims:[-1,1,1]});
const bounds={min:[-.5,-.5,-.5],max:[.5,.5,.5]};
equal(api=>{
  const calls=[];
  const plan=api.fromSdf({sd(x,y,z){calls.push([x,y,z]);return x*x+y*y+z*z-.18;}},
    {bounds,size:.3,orientation:grid.orientation,mode:'columns'});
  assert.ok(Object.isFrozen(plan)&&Object.isFrozen(plan.faces[0].points[0]));
  return {calls,plan};
});
fail('fromSdf',()=>NaN,{bounds});
fail('fromSdf',()=>0,{bounds,maxSamples:1});
const tiny=api=>api.fromMask(Uint8Array.of(1,1),{...grid,dims:[2,1,1]},{closed:true});
equal(api=>api.toMesh(tiny(api),{color:(block,face)=>[11,face.block,100]}));
equal(api=>api.toMesh(JSON.parse(JSON.stringify(tiny(api)))));
equal(api=>{
  const plan=tiny(api),B=original.makeBuilder(1,[0,0xffffff]);
  const batch=api.draw(B,plan);
  const groups=api.groups(batch,{prefix:'piece',strength:.1});
  const world=B.finish({});
  api.bind(world,batch,{pose:(b,t,i)=>({scale:1.1,translation:[i,t,.5],rotation:[0,1,0,-1,0,0,0,0,1]})});
  world.anim.update(.1,.7);
  return {batch,groups,data:world.data,bones:world.anim.bones};
});
equal(api=>{
  const {data,count,cam,radius}=api.world(tiny(api),{camera:{dist:10}});
  return {data,count,cam,radius};
});
const serialized=JSON.parse(JSON.stringify(tiny(A)));
serialized.faces=[];
serialized.blocks[0].id='custom';
equal(api=>api.toMesh(serialized));
const [first,second]=serialized.blocks;
fail('toMesh',{...serialized,blocks:[first,first]});
fail('toMesh',{...serialized,blocks:[first,{...second,index:first.index}]});
fail('toMesh',{...serialized,mode:'bad'});
fail('toMesh',{});
fail('world',{},{background:'?'});
fail('draw',{},tiny(A));
fail('groups',{closed:false,blocks:[]});
fail('bind',{},null,{});
report();
