import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/shared.mjs';
import {installPipe} from '../web/portcurve.mjs';
const {near,number,random,vec,report}=suite('shared shape fields');
let pipe;
installPipe({ink:name=>{assert.equal(name,'portcurve_shared');return I;},provide(path,fn){
  assert.equal(path,'KIT.procedural.growth.pipe');pipe=fn;
}});
const ref=original.KIT.procedural.growth.pipe;
for(const n of [1,5,120,900]){
  const nodes=Array.from({length:n},(_,i)=>({parent:Math.floor(random()*(i+1))-1}));
  for(const options of [undefined,{tipRadius:.002,exponent:.75},{tipRadius:20,exponent:12}]){
    const actual=pipe(nodes,options);
    assert(Object.isFrozen(actual));
    near(ref(nodes,options),actual,'pipe',0);
  }
}
for(const nodes of [[],[null],[{parent:0}],new Array(1)]){
  assert.throws(()=>pipe(nodes),e=>{assert.throws(()=>ref(nodes),{name:e.name,message:e.message});return true;});
}
for(let i=0;i<60;i++){
  const scale=number(5),octaves=2+i%2,p=vec(4,15);
  near(original.KIT.tex.noise(scale,octaves)(...p),I.texture(scale,octaves,...p.slice(0,3)),'noise',0);
}
report();
