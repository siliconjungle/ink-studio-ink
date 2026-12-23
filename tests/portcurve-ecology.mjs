import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/ecology.mjs';
import {installEcology} from '../web/portcurve.mjs';
const {near,report}=suite('dispersal and succession');
const ref=original.KIT.procedural.growth,next={};
installEcology({ink:name=>{assert.equal(name,'portcurve_ecology');return I;},
  provide(path,fn){next[path.split('.').at(-1)]=fn;}});
const exact=(a,b,label)=>near(a,b,label,0);
for(const model of ['gaussian','exponential'])for(const radius of [1,4,12,36]){
  const spec={model,radius,angle:-.48,spread:radius*.3,drift:[-radius*.4,radius*.26],aspect:2.5};
  const a=ref.dispersal(spec),b=next.dispersal(spec);
  assert(Object.isFrozen(b)&&Object.isFrozen(b[0]));
  exact(a,b,model);
}
exact(ref.dispersal(),next.dispersal(),'default');
function simulate(api,settings){
  const calls=[];
  const result=api.succession({width:9,height:7,
    species:[
      {id:'oak',maturity:1,lifespan:7,immigration:.02,habitat:(x,z)=>{calls.push([x,z]);return (x+z)/15;}},
      {id:'grass',maturity:0,lifespan:3,survival:.4,fecundity:20,competition:.7,
        kernel:{radius:2,model:'exponential',angle:.5,aspect:2},immigration:.1},
      {id:'moss',maturity:0,fecundity:0,competition:0,immigration:.4}
    ],
    initial:[{x:1,z:2,species:'oak',age:4},{x:4,z:2,species:'grass'},{x:2,z:2,species:'moss'}],
    mask:(x,z)=>x!==3||z===2,...settings});
  const {sample,...data}=result;
  assert(Object.isFrozen(result)&&Object.isFrozen(data.timeline)&&Object.isFrozen(data.timeline[0]));
  return {data,calls,samples:[[1,2],[0,0],[4,2],[9,1],[3,6],[1.1,1]].map(p=>sample(...p))};
}
for(const seed of [0,-37,212,4294967298])for(const settings of [
  {years:0},{years:1},{years:19},{maxWork:200},{maxWork:5000},{maxWork:50000,years:140}
]){
  const spec={seed,...settings};
  exact(simulate(ref,spec),simulate(next,spec),'population');
}
for(const [name,spec] of [['dispersal',{spread:.01}],['dispersal',{radius:37}],
    ['succession',{width:2,height:3,species:[{id:'a'},{id:'a'}]}],
    ['succession',{width:2,height:3,species:[{id:'a',habitat:()=>2}]}],
    ['succession',{width:2,height:3,species:[{id:'a'}],initial:[{x:0,z:0,species:'b'}]}]]){
  assert.throws(()=>next[name](spec),e=>{assert.throws(()=>ref[name](spec),{name:e.name,message:e.message});return true;});
}
report();
