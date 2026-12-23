import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/lattice.mjs';
import {installLattice} from '../web/portcurve.mjs';
const {near,report}=suite('lattice aggregation');
let next;
installLattice({ink:key=>{assert.equal(key,'portcurve_lattice');return I;},
  provide(path,fn){assert.equal(path,'KIT.procedural.growth.aggregate');next=fn;}});
const ref=original.KIT.procedural.growth.aggregate;
const compare=(options,mask)=>{
  const out=[ref,next].map(fn=>{
    const calls=[];
    const result=fn({width:17,height:11,walkers:85,lifetime:36,target:32,...options,
      mask:mask&&((x,z)=>{calls.push([x,z]);return mask(x,z);})});
    assert(Object.isFrozen(result.nodes)&&Object.isFrozen(result.nodes[0])&&Object.isFrozen(result.work));
    return {result,calls};
  });
  near(...out,'walk',0);
};
for(const seed of [0,-1,123,4294967295,Number.MAX_SAFE_INTEGER]){
  for(const maxChecks of [1,2,17,511,512,513,3000]){
    compare({seed,maxChecks,stick:.45,seeds:[[1,2],[4,5],[9,7]],escape:7});
  }
  compare({seed,launch:1,escape:2,stick:0},(x,z)=>x<15&&z>1);
  compare({seed,launch:2,target:20,lifetime:512});
  compare({seed,lifetime:1,target:15});
}
compare({target:1});
compare({width:3,height:3,target:9,walkers:500,lifetime:6});
for(const options of [{width:2},{seeds:[[2,1],[2,1]]},{seeds:[[45,1]]},{stick:2},{mask:()=>false}]){
  const spec={width:7,height:8,...options};
  assert.throws(()=>next(spec),e=>{assert.throws(()=>ref(spec),{name:e.name,message:e.message});return true;});
}
report();
