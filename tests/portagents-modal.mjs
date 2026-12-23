import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/modal.mjs';
import {installModal} from '../web/portagents.mjs';

const A=original.KIT.world.modalMesh,B={}, {near,report,vec}=suite('modal mesh eigensolver');
installModal({ink(name){assert.equal(name,'portagents_modal');return I;},
  provide(path,fn,{partial}){const key=path.split('.').pop();assert.equal(path,'KIT.world.modalMesh.'+key);assert(!partial&&!B[key]);B[key]=fn;}});
function domain(vertices,elements){
  const faces=[],dimension=elements[0].length-1;
  const cells=elements.map(ids=>({faces:ids.map((_,k)=>faces.push({
    vertices:ids.filter((x,i)=>i!==k),neighbor:null,region:k===0?'base':'side'})-1)}));
  return {format:'ink-studio/compiled-discretization',version:1,kind:'mesh',dimension,vertices,cells,faces,boundaries:{base:{},side:{}}};
}
function compare(key,...args){
  const expected=A[key](...args),actual=B[key](...args);
  near(expected,actual,key,0);assert.deepEqual(actual,expected);return actual;
}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const triangle=[[0,0,0],[1,0,0],[0,2,0]],tetra=[...triangle,[0,0,3]];
const plate=domain([...triangle,[1,2,.1],[.48,1,0]],[[0,1,4],[1,3,4],[3,2,4],[2,0,4]]);
const solid=domain(tetra,[[0,1,2,3]]);
for(const dim of [2,3]){
  const ids=dim===2?[0,1,2]:[0,1,2,3];
  for(let i=0;i<18;i++){
    const vertices=ids.map(()=>vec(3,8));
    const cell=compare('simplex',vertices,ids,dim);
    assert.equal(cell.point,vertices[0]);assert.equal(cell.gradients[1],cell.tails[0]);
    if(i<4)compare('solve',domain(vertices,[ids]),{fixed:[],speed:42,density:.87,decayPerHz:.023});
  }
}
const options={speed:17,fixed:[],density:1.25,decayPerHz:.02};
for(const mesh of [plate,solid,domain(triangle,[[0,1,2]])]){
  for(const change of [{},{count:1},{fixedVertices:[0,2,0]},{tolerance:1e-12,speed:22,decay:0}]){
    const result=compare('solve',mesh,{...options,...change});
    assert.equal(result.geometry.vertices,mesh.vertices);
  }
}
compare('solve',solid,{...options,fixed:['base']});
for(const fn of [m=>m.simplex([...triangle,triangle[1]],[0,1,3],2),m=>m.simplex([...triangle,triangle[1]],[0,1,2,3],3),
  m=>m.solve(plate),m=>m.solve(plate,{speed:3}),m=>m.solve(null,options),
  m=>m.solve({...plate,vertices:[...plate.vertices,[1,1,1]]},options),
  m=>m.solve({...solid,cells:[{faces:[1,1,1,1]}]},options),
  ...[{speed:0},{fixed:['invalid']},{fixedVertices:[5]},{maxWork:1},{maxSweeps:1},{residualTolerance:1e-24},
    {speed:Number.MAX_VALUE,decayPerHz:1e5}].map(patch=>m=>m.solve(plate,{...options,...patch}))])
  near(fail(()=>fn(A)),fail(()=>fn(B)),'solver errors',0);
report();
