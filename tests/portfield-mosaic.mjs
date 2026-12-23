import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as disk} from '../build/portfield/disk.mjs';
import {functions as substitution} from '../build/portfield/substitution.mjs';
import {functions as mosaic} from '../build/portfield/mosaic.mjs';
import {functions as boundary} from '../build/portfield/boundary.mjs';
import {installMosaic} from '../web/portfield-mosaic.mjs';
const {near,report}=suite('portfield-mosaic');
const ref=original.KIT.procedural.tiles,api={};
installMosaic({ink:key=>({portfield_boundary:boundary,portfield_disk:disk,portfield_substitution:substitution,portfield_mosaic:mosaic})[key],
  load:path=>path.split('.').reduce((v,k)=>v[k],original),provide(path,fn){api[path.split('.').at(-1)]=fn;}});
function both(key,options){
  let a;
  try{a=(key==='levels'?ref.quasiperiodic.levels:ref[key])(options);}catch(e){
    assert.throws(()=>api[key](options),{name:e.name,message:e.message});return;
  }
  const b=api[key](options);
  if(key!=='quasiperiodic'){near(a,b,key);return;}
  const {at,...left}=a,{at:after,...right}=b;
  near(left,right,key);
  for(const address of [[0],[1,1],[0,0,0],[9,9],[],[10]]){
    let expected;
    try{expected=at(address);}catch(e){assert.throws(()=>after(address),{name:e.name,message:e.message});continue;}
    near(expected,after(address));
  }
}
for(const options of [{depth:0},{p:6,q:4,depth:2,edgeSegments:2},{p:4,q:5,depth:4,maxTiles:32,rotation:.3},
  {p:3,q:7,depth:5,center:[2,-4],radius:6,edgeSegments:1},{p:3,q:3},{depth:17},{radius:-2}])
  both('hyperbolic',options);
for(const family of ['penrose','ammannBeenker','bad']){
  for(const depth of [0,1,2,3,12])both('levels',{family,depth,radius:4});
  for(const depth of [0,1,2,3])both('quasiperiodic',{family,depth,center:[-2,1],rotation:.4,radius:3});
  both('quasiperiodic',{family,depth:4,maxPieces:20});
  both('quasiperiodic',{family,depth:2,boundary:[[-.5,-.5],[.5,-.5],[.5,.5],[-.5,.5]]});
}
for(const boundary of [[],[[0,0],[1,0],[2,0]],[[1,0],[0,0],[0,1]],[[3,3],[3,5],[5,5]],
  [[0,0],[1,0],[.2,.2],[0,1]],[[0,0],[1,0],[0,1],[0,0]],[[0,0],[1,0],[1,0],[0,1]]])
  both('quasiperiodic',{depth:3,boundary});
report();
