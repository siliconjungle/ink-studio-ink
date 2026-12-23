import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/cage.mjs';
import {functions as S} from '../build/animation/surface.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as X} from '../build/geometry/spatial.mjs';
import {functions as M} from '../build/portmesh/core.mjs';
import {functions as P} from '../build/splats/provenance.mjs';
import {functions as L} from '../build/lighting/targets.mjs';
import {math} from '../web/geometry.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {selectors} from '../web/lighting-targets.mjs';
import {installProvenance} from '../web/splats-provenance.mjs';
import {install as installMeshes} from '../web/portmesh.mjs';
import {surfaces} from '../web/animation-surface.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {hybridCage} from '../web/animation-cage.mjs';

const {near,report}=suite('Hybrid cage cell folds, stretch diagnostics, splat normals, strand roots and clearance');
const read=path=>path.split('.').reduce((item,key)=>item[key],original);
const paths=new Map([['KIT.procedural.spatial',spatial(X)],['TargetSelectors',selectors(L)]]);
const load=path=>{
  if(paths.has(path))return paths.get(path);
  const original=read(path);
  if(path!=='KIT.procedural.data.clone')assert.notEqual(typeof original,'function',path);
  return original;
};
const provide=(path,fn)=>paths.set(path,fn);
installMeshes({ink:key=>{assert.equal(key,'portmesh_core');return M;},original:read,provide,load:read});
installProvenance({load,provide},P);
const geometry=math(G),deform=deformation(D,geometry);
Object.assign(deform,surfaces(S,{},{},D,deform));
const A=original.KIT.deform.hybridCage,B=hybridCage(I,deform,geometry.V,load);
const bounds={min:[-.1,-.1,-.1],max:[1.1,1.1,1.1]};
const format='ink-studio/hybrid-cage-pose';
const anchor=(triangle,weights=[.25,.35,.4])=>({triangle,weights});
function fixture(api,{extra=false,obstruction=false}={}){
  const points=[],indices=[],uvs=[];
  for(const z of obstruction?[0,1,.45]:[0,1]){
    const n=points.length/3;
    points.push(0,0,z,1,0,z,0,1,z);
    indices.push(n,n+1,n+2);
    uvs.push(0,0,1,0,0,1);
  }
  const mesh=api.create({id:'fold',positions:points,indices,uvs,materials:[{id:'sheet',color:0x7a2371}]});
  const count=6,data=new Float32Array(16*count),normals=new Float32Array(3*count);
  const pix=new Float32Array(count*8),surfaceData=new Float32Array(count*8),packed=new Int8Array(3*count);
  for(let i=0;i<count;i++){
    data.set([i===3?2:.1+i*.1,.2,.1,.8,.03,.01,.01,165,.05,.015,.04,i===2?9:16],i*16);
    normals.set([.1,.2,.64],i*3);
    packed.set([0,32,120],i*3);
    pix.set([1,0,0,0,.5,.5],i*8);
    surfaceData.set([1,0,.8,.2],i*8);
  }
  const world={count,data,meshes:[mesh],pix,surfaceData,gaussianHarmonics:{normals:packed},
    renderMetadata:{normals,shadingNormals:normals.slice()},splatIds:['a','b','dynamic','outside','dup','dup'],
    curveRest:new Float32Array(16),curveLod:[{aggregate:{width:1},shadow:{alpha:1}}]};
  const residuals=[{id:'a',surface:anchor(0)},{id:'b',surface:anchor(extra?77:1)}];
  if(extra)for(const id of ['missing','dup','dynamic','outside'])residuals.push({id,surface:anchor(0)});
  const growth=[{id:'fur',binding:{mesh,poseOnMesh(next,replacement,map){
    assert.notEqual(next.curveLod[0].aggregate,world.curveLod[0].aggregate);
    assert.notEqual(next.curveRest,world.curveRest);
    assert.notEqual(mesh,replacement);
    next.curveRest[0]=3;
    return {strands:[{id:'tip',point:map([.3,.2,.3]),attached:!extra}]};
  }}}];
  const gaps=[{id:'channel',minWidth:.7,probes:[{from:anchor(0),to:anchor(1)},{from:anchor(1),to:anchor(extra?8:0)}]}];
  return {world,opts:{mesh:'fold',bounds,stretchLimit:1.1,residuals,growth,gaps}};
}
const meshes=Object.fromEntries(['create','geometry','pose'].map(key=>[key,load('KIT.sceneMeshes.'+key)]));
const poses=[[],[{handle:'1:1:1',offset:[.13,-.05,.21]}],[{handle:'1:1:1',offset:[-.9,-.85,-.7]}],
  [{handle:'0:0:0',offset:[1.1,.14,.1]}]];
const pose=moves=>({format,version:1,cage:'fold',id:'curl',moves});
for(const options of [{},{extra:true},{obstruction:true}]){
  const a=fixture(original.KIT.sceneMeshes,options),b=fixture(meshes,options),saved=b.world.data.slice();
  for(const size of [[2,2,2],[4,3,2]]){
    const ref=A(a.world,{...a.opts,size}),ink=B(b.world,{...b.opts,size});
    assert.ok(Object.isFrozen(ink));
    for(const moves of poses){
      const input=pose(moves),x=ref.preview(input),y=ink.preview(input);
      near(x.report,y.report,'diagnostics');
      near(original.KIT.sceneMeshes.geometry(x.world.meshes[0]),meshes.geometry(y.world.meshes[0]),'mesh');
      for(const key of ['data','rest','renderMetadata','pix','surfaceData','gaussianHarmonics','curveRest'])
        near(x.world[key],y.world[key],key);
      assert.equal(b.world.curveRest[0],0);
      assert.deepEqual(b.world.data,saved);
      if(x.report.ready)near(ref.apply(input).report,ink.apply(input).report,'apply');
      else assert.throws(()=>ink.apply(input),err=>{near(x.report,err.report,'blocked');return true;});
      assert.equal(ink.preview(pose([])).report.handles[0].id,'0:0:0');
    }
    for(const input of [{...pose([]),version:2},pose([{handle:'missing',offset:[0,0,0]}]),
      pose([...poses[1],...poses[1]]),pose([{handle:'1:1:1',offset:[1e5,1,2]}])])assert.throws(()=>ink.preview(input));
  }
  const live=B(b.world,b.opts),m=b.world.meshes[0];
  meshes.pose(m,meshes.geometry(m).positions);
  assert.throws(()=>live.preview(pose([])),/source changed/);
}
const {world,opts}=fixture(meshes);
for(const bad of [{mesh:'missing'},{bounds:{min:[0,0,0],max:[1,1,.25]}},{size:[9,2,2]},{stretchLimit:1},
  {residuals:[{id:'x',surface:anchor(0,[.2,.2,.2])}]},{gaps:[{id:'g',minWidth:1,probes:[]}]}])
  assert.throws(()=>B(world,{...opts,...bad}),RangeError);
report();
