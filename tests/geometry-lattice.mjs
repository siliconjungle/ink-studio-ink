import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/core.mjs';
import * as L from '../build/geometry/lattice.mjs';
import {scene} from '../web/portscene-mesh.mjs';
import {signedFields} from '../web/portscene-sdf.mjs';
import {brickSampler,latticeGrid} from '../web/geometry-lattice.mjs';

const {near,report,vec}=suite('Analytic signed-field lattice batches, sparse brick pruning and shared budgets');
const ref=original.KIT.procedural.sceneGraph;
const adapters=scene(I,original),A=adapters.A;
signedFields(I,original,adapters,L);
const key='KIT.procedural.geometry.sdfSampling.grid';
const unneeded=()=>assert.fail('unexpected host '+key);
const shape=A.shape('sphere',{radius:.62});
assert.equal(brickSampler(shape),shape);
assert.equal(latticeGrid(shape,()=>42),42);
const fields=Array.from({length:10},(_,i)=>A.tagSDF(
  A.shape(['sphere','box','torus','capsule','cylinder'][i%5],{center:[i*.41-1.8,i%2?.1:-.1,0],
    rotation:[0,.2*i,0],radius:.4,half:[.3,.4,.2],round:.08,major:.45,minor:.1}),
  {materialId:'mat'+i,objectId:'id'+i,color:[i/10,.2,.4]}));
const cuts=A.combineSDF(fields,{operation:'union'});
const intersect=A.combineSDF([cuts,A.shape('box',{half:[1.2,.42,.5]})],{operation:'intersection'});
const sub=A.combineSDF([cuts,shape,fields[3]],{operation:'subtract'});
const transformed=A.transformSDF(A.boundSDF(sub,{min:[-2,-1,-1],max:[3,1,1]}),
  {position:[.15,-.2,.4],rotation:[.13,-.6,.4],scale:[-.65,.81,1.2]});
function replay(field){
  const sparse=brickSampler(field),checked=A.sdfSampler(field,.5);
  assert.notEqual(sparse,field);
  const dense=latticeGrid(field,unneeded),charged=latticeGrid(checked,unneeded);
  assert.equal(latticeGrid(field),dense);
  assert.notEqual(latticeGrid(checked),charged);
  const tags=A.sdfTags(field,.5),expectedTags=ref.sdfTags(field,.5);
  near(ref.sdfTagCatalog([field]),A.sdfTagCatalog([field]),'tag catalog',0);
  const xs=Float64Array.from([-.02,-.018,-.016,-.014,.45,.451,.452,.453,8]);
  const ys=[.1,.101,.102,.103],zs=[-.13,-.12,-.11,.05];
  const values=[];
  for(const z of zs)for(const y of ys)for(const x of xs)values.push(field(x,y,z));
  for(const grid of [dense,charged]){
    const out=new Float64Array(values.length);
    grid.fill(xs,ys,zs,out);
    near(values,Array.from(out),'scatter',0);
  }
  for(const p of [field.bounds.min,field.bounds.max,[0,0,0],...Array.from({length:24},()=>vec(3,1.8))]){
    near(field(...p),dense.sample(...p),'dense',0);
    near(field(...p),sparse(...p),'sparse',0);
    near(field(...p),checked(...p),'checked',0);
    near(expectedTags(...p),tags(...p),'tag ownership',0);
  }
  for(let i=0;i<24;i++){
    const x=-.02+i/20000,p=[x,.1,-.11];
    near(field(...p),sparse(...p),'repeated brick',0);
    near(field(...p),charged.sample(...p),'repeated charge',0);
  }
  assert.throws(()=>charged.fill([],[],[],{length:120000000}),/sampling work budget/);
  assert.throws(()=>checked(0,0,0),/sampling work budget/);
  assert.throws(()=>charged.sample(0,0,0),/sampling work budget/);
}
for(const field of [cuts,intersect,sub,transformed])replay(field);

const overlap=A.combineSDF(Array(17).fill(shape));
const grid=latticeGrid(overlap);
const xs=Array(2051).fill(.025);
const out=new Float64Array(xs.length);
grid.fill(xs,[.025],[.025],out);
near(xs.map(x=>shape(x,.025,.025)),Array.from(out),'unpruned spanning pages',0);
const ops=I.sdfCombine(Array.from({length:16},(_,i)=>I.sdfTransform(
  I.sdfPrimitive('sphere',{x:.2,y:0,z:0},0),adapters.types.local({position:[i,0,0]}))),'union').ops;
const selected=L.functions.selectOps(ops,{x:3,y:0,z:0},.1);
assert.ok(selected.length<ops.length&&selected.length>0);
for(const offset of [-.1,0,.1]){
  const p={x:3+offset,y:0,z:0};
  assert.equal(L.functions.sample(selected.map(i=>ops[i]),p),L.functions.sample(ops,p));
}
// Near the composition cap, repeated operands still cost their complete
// declared work. The large program uses the bounded, uncaptured ABI.
const group=A.combineSDF(Array(31).fill(shape));
const family=A.combineSDF(Array(32).fill(group));
const large=A.combineSDF(Array(3).fill(family));
assert.equal(A.sdfSampler(large)(0,0,0),shape(0,0,0));
assert.throws(()=>A.combineSDF([large,family]),/composition budget/);
report();
