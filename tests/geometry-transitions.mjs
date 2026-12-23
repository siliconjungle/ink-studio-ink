import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {transitions} from '../web/geometry-transitions.mjs';
import {octree} from '../web/geometry-octree.mjs';
import {hermite} from '../web/geometry-hermite.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as I} from '../build/geometry/transitions.mjs';
import {functions as O} from '../build/geometry/octree.mjs';
import {functions as H} from '../build/geometry/hermite.mjs';
import {functions as S} from '../build/geometry/spatial.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';

const {near,report}=suite('Balanced voxel transitions, duplicate shared edges, triangle orientation and budgets');
const P=original.KIT.procedural,A=P.geometry;
const sample=hermite(H,proceduralMesh(M,kitMesh(M,F,L),P.transforms.local,P.data).builder);
const B=transitions(I,sample,P.data,octree(O,sample,P.data,spatial(S)));
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const plane=(x,y,z)=>x-.1+.15*y+.05*z;
const adaptive={maxDepth:3,minDepth:1,tolerance:.5,variation:1.9,normal:()=>[1,.15,.05],
  surfaceDepth:([x,y,z])=>x>0&&y<0&&z<0?3:1};
function describe(result){
  assert.ok(Object.isFrozen(result)&&Object.isFrozen(result.faces));
  const {tree,mesh,...surface}=result;
  return {surface,mesh:mesh({owner:'voxel',material:'stone'}),tree:tree?.work};
}
function replay(field,options){
  function run(api){
    const calls=[];
    const sdf=(...p)=>{calls.push(p);return field(...p);};
    const result=api.adaptiveSurface(sdf,bounds,options);
    assert.equal(result.tree.bounds,result.bounds);
    return {...describe(result),calls};
  }
  const a=run(A),b=run(B);
  near(a,b,'adaptive mesh');
  return b.surface;
}
for(const method of ['surfaceNets','dualContour']){
  const state=replay(plane,{...adaptive,method});
  assert.ok(state.work.transitionFaces>0&&state.work.transitionTriangles>0);
  replay((x,y,z)=>Math.hypot(x,y,z)-.7,{maxDepth:2,minDepth:1,method});
}
replay(()=>1e4,{maxDepth:9});
const tree=A.octree(plane,bounds,adaptive);
function direct(api){
  const calls=[];
  const {find,world}=tree.grid;
  const grid={...tree.grid,
    find(...p){calls.push(['find',...p]);return find(...p);},
    world(p){calls.push(['world',...p]);return world(p);},
    readField(...p){calls.push(['read',...p]);return plane(...p);}
  };
  return {result:describe(api.stitchVoxelLevels({...tree,grid})),calls};
}
near(direct(A),direct(B),'custom grid hooks',0);
function reject(tree,options){
  let failure;
  try{A.stitchVoxelLevels(tree,options);}catch(e){failure=e;}
  assert.ok(failure);
  assert.throws(()=>B.stitchVoxelLevels(tree,options),{name:failure.name,message:failure.message});
}
for(const options of [{method:'invalid'},{maxSamples:1},{maxSegments:1},{maxSegments:0},{maxSamples:14000001}])
  reject(tree,options);
reject(null,{});
reject({...tree,grid:{...tree.grid,readField:()=>Infinity}},{});
const grid=I.grid(512,{x:1,y:1,z:1},0);
const edges=I.seeds(grid,{x:0,y:0,z:0},512,1);
assert.equal(new Set(edges.map(e=>e.key)).size,12);
assert.ok(edges.every(edge=>edge.key>2**32));
report();
