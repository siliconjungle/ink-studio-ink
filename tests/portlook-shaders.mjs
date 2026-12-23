import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as shaders} from '../build/portlook/shaders.mjs';
import {functions as material} from '../build/portlook/material.mjs';
import {installShaders} from '../web/portlook.mjs';

const {near,report,vec}=suite('PBR inputs, surface shading and OpenPBR bindings');
const ref=original.KIT.pbr,api={},model=original.KIT.procedural.openPbr,open={};
const load=key=>key.split('.').reduce((v,k)=>v[k],original);
installShaders({ink:key=>({portlook_shaders:shaders,portlook_material:material})[key],load,
  provide(path,fn){
    const k=path.split('.').pop();
    assert.equal(load(path).length,fn.length);
    (path.startsWith('KIT.pbr.')?api:open)[k]=fn;
  }});
const graph=original.KIT.procedural.graphImages;
const color=graph.uniform([.2,.5,.8],2,3,{intent:'color',layout:'rgb'});
const mask=graph.uniform(.4,3,2,{intent:'mask',layout:'r'});
for(const args of [[],[{geometry_normal:[0,1,0],coat_weight:.4,base_color:[1,.1,.4]}],
  [{emission_luminance:120,geometry_thin_walled:true},{base_color:color,base_weight:mask}]]){
  const a=model.define(...args),b=open.define(...args);
  near(a,b,'define',0);
  near(model.read(a),open.read(b),'read',0);
  near(model.describe(a),open.describe(b),'describe',0);
}
for(const run of [s=>s.read({}),s=>s.define({geometry_tangent:[0,0,0]}),s=>s.define({coat_weight:-1}),
  s=>s.define({missing:0}),s=>s.define({},{coat_color:mask}),s=>s.define({},{coat_ior:graph.uniform(0,1,1,{intent:'mask',layout:'r'})})])
  assert.throws(()=>run(model),e=>{assert.throws(()=>run(open),{message:e.message});return true;});
assert.equal(api.prepare(null),null);
const definitions=[
  {materials:{mat:{}},default:'mat'},
  {materials:{paint:{baseColor:'#64aacd',coating:{weight:.35},ior:1.4,anisotropy:.22,
    metalness:.6,emission:[.1,.3,.4],highlight:{color:'#00aa66'}},chalk:{roughness:.8}},default:'paint',
    lights:[{direction:[0,1,0]},{direction:[.2,1,.1],color:'#ffbb77',intensity:.7}],
    projections:[{origin:[0,0,0],material:'paint',u:[1,0,0],v:[0,0,1],channels:{roughness:.3,baseColor:'#558800'}}]}
];
for(const def of definitions)for(const specularSampling of [false,true]){
  const a=ref.prepare({...def,specularSampling}),b=api.prepare({...def,specularSampling});
  const inspect=({resolve,surface,...plan})=>[plan,resolve({}),surface({})];
  near(inspect(a),inspect(b),'prepare',0);
  for(let i=0;i<16;i++){
    const sample={color:[.7,.3,.6],normal:vec(),view:vec(),position:[.25,0,.5],tangent:vec(),
      highlightSamples:[{normal:[0,1,0],view:[0,1,0],coverage:.4,position:[0,0,0]},null]};
    if(i%2)sample.paintedFinish=[7,.2,.7,1,100,.2,.3,.4,.1,.15];
    const run=(lib,plan)=>{
      const directSpecular=[0,0,0];
      return [lib.shade(plan,i%3,{...sample,directSpecular}),directSpecular];
    };
    near(run(ref,a),run(api,b),'shade',0);
  }
}
for(const input of [{materials:{}},{materials:{a:{}},default:'unknown'},{materials:{test:{ior:0}}}])
  assert.throws(()=>ref.prepare(input),e=>{assert.throws(()=>api.prepare(input),{message:e.message});return true;});
report();
