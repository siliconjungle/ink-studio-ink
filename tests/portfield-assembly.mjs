import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as assembly} from '../build/portfield/assembly.mjs';
import {installAssembly} from '../web/portfield-assembly.mjs';
const ref=original.KIT.procedural.grammar.assemble;
const {near,report}=suite('portfield-assembly');
let assemble;
installAssembly({load:path=>path.split('.').reduce((v,k)=>v[k],original),ink:()=>assembly,provide:(k,f)=>{assemble=f;}});
const route=original.KIT.procedural.routes.polyline([[0,0,0],[2,0,0],[2,0,6]]);
const panel={id:'panel',length:1.5,min:1,max:2,reversible:true,cost:2};
const parts=[panel,{id:'bar',length:.75,min:.7,max:1,cost:.6}];
const pins=[{id:'left',at:.25,socket:'default'},{id:'right',at:.7,socket:'default'}];
for(const seed of [0,-17])for(const maxChecks of [1,5,11,26,45,100,7000])
  for(const options of [{},{pins},{pins,maxParts:4},{start:'bad'},{end:'other',joins:[['default','other']]}]){
    const opts={seed,maxChecks,...options};
    near(ref(route,parts,opts),assemble(route,parts,opts));
  }
const typed=[{...panel,in:'a',out:'b'},...parts.slice(1)];
near(ref(route,typed,{start:'b',end:'a'}),assemble(route,typed,{start:'b',end:'a'}));
for(const options of [{pins:[...pins,pins[0]]},{maxParts:0},{maxChecks:-1}]){
  assert.throws(()=>ref(route,parts,options),e=>{assert.throws(()=>assemble(route,parts,options),{message:e.message});return true;});
}
report();
