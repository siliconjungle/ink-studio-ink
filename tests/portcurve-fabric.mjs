import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as fabric} from '../build/portcurve/fabric.mjs';
import {functions as weights} from '../build/portcurve/weights.mjs';
import {installFabric} from '../web/portcurve.mjs';

const {near,report}=suite('rational surface documents, trim sampling, textile plans and renders');
const ref=original.KIT.procedural.rationalSurface,cloth=original.KIT.textile;
const surface={},textile={};
let installing=true;
const load=key=>key.split('.').reduce((v,k)=>v[k],original);
installFabric({ink:key=>Object.fromEntries(Object.entries(({portcurve_fabric:fabric,portcurve_weights:weights})[key])
  .map(([k,fn])=>[k,(...args)=>{assert(!installing,k);return fn(...args);}])),load,
  provide(path,fn,meta){
    assert(meta.partial);
    assert.equal(fn.length,load(path).length);
    const k=path.split('.').pop(),api=path.startsWith('KIT.textile.')?textile:surface;
    assert(!api[k]);
    api[k]=fn;
  }});
installing=false;
assert.equal(Object.keys(surface).length,5);
assert.equal(Object.keys(textile).length,5);
const axis={degree:2,knots:[0,0,0,1,1,1]};
const controls=[0,1,2].map(y=>[0,1,2].map(x=>({position:[x,y,x*y*.4],weight:1+x+y})));
const base={format:ref.format,id:'patch',version:1,u:axis,v:axis,controls};
const hole={id:'cut',kind:'hole',degree:1,knots:[0,0,.25,.5,.75,1,1],steps:1,
  controls:[[.2,.2],[.2,.6],[.6,.6],[.6,.2],[.2,.2]].map(position=>({position}))};
for(const input of [base,{...base,trims:[hole]},{...base,controls:controls.map(row=>row.map(()=>({position:[0,0,0]})))}]){
  const run=lib=>{
    const doc=lib.create(input),info=lib.inspect(doc);
    assert.equal(lib.create(doc),doc);
    assert(Object.isFrozen(doc));
    const edit=lib.edit(doc,{revision:info.revision,operations:[{op:'set-control',row:1,column:2,position:[1,2,3],weight:2}]});
    return [doc,info,edit,lib.mesh(doc,{resolution:5}),...[[0,0],[1,1],[.2,.2],[.5,.5],[.25,.7]].map(p=>lib.sample(doc,p))];
  };
  near(run(ref),run(surface),'surface',0);
}
const small={columns:2,rows:2,samples:2};
for(const mode of ['stitch','weave','knit']){
  for(const chart of [undefined,(u,v)=>[u,v,.2*u*v]]){
    const settings={...small,chart,mask:(u,v)=>u-.75,direction:(u,v)=>[1,v]};
    near(cloth[mode](settings),textile[mode](settings),mode,0);
  }
  const render=lib=>{
    const plan=lib[mode](small),builder=original.makeBuilder(1,[0,0xffffff]);
    const appearance={sides:4,color:({index})=>index%2?[20,30,120]:'#af4234'};
    const batch=lib.draw(builder,plan,appearance);
    return [batch,builder.count(),lib.world(JSON.parse(JSON.stringify(plan)),{appearance})];
  };
  assert.deepEqual(render(textile),render(cloth));
}
for(const call of [s=>s.create({}),s=>s.edit(base,{operations:[]}),s=>s.mesh(base,{resolution:1}),s=>s.sample(base,[1,2])])
  assert.throws(()=>call(ref),e=>{assert.throws(()=>call(surface),{message:e.message});return true;});
for(const k of ['knit','weave','stitch'])
  assert.throws(()=>cloth[k]({columns:0}),e=>{assert.throws(()=>textile[k]({columns:0}),{message:e.message});return true;});
report();
