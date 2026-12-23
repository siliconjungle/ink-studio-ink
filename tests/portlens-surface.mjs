import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/surface.mjs';
import {installSurface} from '../web/portlens.mjs';
const {near,report}=suite('Materialisation splat frames and rig transforms');
const ref=original.KIT.materialisation.anchors,load=p=>p.split('.').reduce((o,k)=>o[k],original);
let splats;
installSurface({load,ink:k=>{assert.equal(k,'portlens_surface');return I;},provide(path,fn,{partial}){
  assert(partial);assert.equal(load(path),ref.splats);splats=fn;
}});
function run(make,live,stage,selection){
  const count=6,data=new Float32Array(16*count),pix=new Float32Array(count*8),
    surfaceData=new Float32Array(count*8),normals=new Float32Array(count*3);
  for(let i=0;i<count;i++)data.set([i,2,-2,1.6,.4,.02,-.01,0x004422,.5,.003,1,i===5?1:0,0,0,0,0],16*i);
  pix.set([1,0,0,3,-1,.1]);normals.set([1,2,3,-2,.1,1]);surfaceData.set([1,.1,.2,1],16);
  const W={data,count,pix,surfaceData,renderMetadata:{normals}};
  const rig={bid:[1,1,2,1,0,1],M:new Float64Array(36)};
  rig.M.set([0,2,0,1,0,0,0,.4,-.5,4,2,3],12);
  rig.M.set([1,0,0,0,1,0,0,0,0,-2,3,1],24);
  const base=data.slice(),events=[];
  data[0]=44;
  const p=make(stage?{W,rig,base}:W,selection,{live,pose(t){events.push(t);data[0]+=t;rig.M[21]+=t;}});
  assert(ref.is(p));assert(Object.isFrozen(p));
  const out=[];
  for(const time of [0,.1,.1,1])for(let i=0;i<p.count;i++){
    const row=p.sample(i,time);
    const restore=new Float32Array(16);
    p.restore(i,restore);
    out.push([row,[...restore]]);
  }
  return {out,events};
}
for(const live of [false,true])for(const stage of [false,true])
  for(const ids of [{first:0,count:6},new Uint16Array([3,0,1])])
    near(run(ref.splats,live,stage,ids),run(splats,live,stage,ids),'splats',0);
for(const make of [splats,ref.splats]){
  assert.throws(()=>make({},[0]),TypeError);
  for(const ids of [[1,1],[2],[-1],[],null])assert.throws(()=>make({data:new Float32Array(32),count:2},ids),RangeError);
}
report();
