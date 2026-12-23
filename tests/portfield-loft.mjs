import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as loft} from '../build/portfield/loft.mjs';
import {installLoft} from '../web/portfield-loft.mjs';
const {near,report}=suite('portfield-loft');
const ref=original.KIT.procedural.surfaceCells,api={};
installLoft({ink:()=>loft,load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide:(k,f)=>api[k.split('.').at(-1)]=f});
const square=[[0,0],[1,0],[1,1],[0,1]];
function run(src,layout,spec){
  const rows=[],builder={triangle(...args){rows.push(args);}};
  assert.equal(src.loft(layout,spec,builder),builder);
  return rows;
}
const layout={cells:[{key:'a',fragments:[square]},{key:'b',fragments:[square.slice().reverse()]}]};
const sample=([x,z],y)=>[x,x*.12+z*.03+y,z];
for(const step of [Infinity,.7,.35]){
  const spec={sample,step,metadata:key=>({key}),levels:[-1,1.2]};
  near(run(ref,layout,spec),run(api,layout,spec));
  for(const planar of [false,true,key=>key==='a']){
    const p={...spec,planar};
    near(ref.prisms(layout,p),api.prisms(layout,p));
  }
}
for(const spec of [{sample,budget:1},{sample,step:0},{sample:()=>null},{sample:()=>[0,0,0]}]){
  for(const key of ['loft','prisms']){
    assert.throws(()=>ref[key](layout,spec),e=>{assert.throws(()=>api[key](layout,spec),{message:e.message});return true;});
  }
}
report();
