import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as swatches} from '../build/portlook/swatches.mjs';
import {functions as patterns} from '../build/portlook/patterns.mjs';
import {installSwatches} from '../web/portlook.mjs';
const {near,report}=suite('material synthesis, harmonic gratings and lighting ramps');
const ref=original.KIT.procedural.materials,api={lightingRamps:{}};
const load=path=>path.split('.').reduce((v,k)=>v[k],original);
let installing=true;
installSwatches({load,ink:name=>Object.fromEntries(Object.entries(({portlook_swatches:swatches,portlook_patterns:patterns})[name])
  .map(([k,fn])=>[k,(...args)=>{assert(!installing,k);return fn(...args);}])),
  provide(path,fn){
    const target=path.includes('lightingRamps')?api.lightingRamps:api,k=path.split('.').pop();
    assert(!target[k]);
    assert.equal(load(path).length,fn.length);
    target[k]=fn;
  }});
installing=false;
const check=(k,...args)=>near(ref[k](...args),api[k](...args),k,0);
for(const channels of [1,3,4]){
  const image=(width,height)=>({width,height,channels,data:Float32Array.from({length:width*height*channels},(_,i)=>Math.sin(i*12)*.75)});
  const a=image(7,6),b=image(5,4);
  check('raster',a);
  assert.equal(api.raster(a).data,a.data);
  for(const maxWork of [1,500000]){
    check('quilt',a,{width:11,height:10,patch:4,overlap:2,seed:19,maxWork});
    check('patchMatch',a,b,{radius:1,iterations:2,seed:-15,maxWork,weights:Array.from({length:20},(_,i)=>(i%5)*.2)});
    for(const blend of ['sample','average'])
      check('synthesize',a,b,{mask:Array.from({length:20},(_,i)=>i%3===1),radius:1,iterations:1,cycles:2,blend,maxWork});
  }
}
for(const layers of [[{}],[{kind:'dot',frequency:[2,3],drift:[.3,-.5],opacity:.45},{kind:'line',frequency:2.1}],
  [{kind:'polar',frequency:1,spokes:7,sharpness:3},{kind:'polar',origin:[1,-1],spokes:2}]]){
  for(const mode of ['ink','product']){
    const run=lib=>{
      const g=lib.gratings({layers,mode});
      const frame=g.frame(.3);
      assert.equal(frame,g.frame(.3));
      const out=[];
      for(const footprint of [undefined,.25,[.2,.4],[[1,.2],[-.3,.1]]])for(const [x,y] of [[0,0],[.05,.05],[1,-2]]){
        out.push(g.sample(x,y,{time:.3,footprint}),frame.sample(x,y,{detail:.3,footprint}));
      }
      return out;
    };
    near(run(ref),run(api),'gratings',0);
  }
}
const settings={palette:['#020406','#333333','#aa3355','#858585','#ffeedd','#ffffff'],materials:{skin:{base:2},stone:{base:3}}};
const draft=ref.lightingRamps.suggest(settings);
near(draft,api.lightingRamps.suggest(settings),'suggest',0);
near(ref.lightingRamps.approve(draft),api.lightingRamps.approve(draft),'approve',0);
for(const call of [s=>s.raster({width:1,height:1,channels:1,data:[Infinity]}),s=>s.quilt({}),s=>s.patchMatch({}),
  s=>s.synthesize({}),s=>s.gratings({layers:[{kind:'fake'}]}),s=>s.lightingRamps.suggest({}),s=>s.lightingRamps.approve({})])
  assert.throws(()=>call(ref),e=>{assert.throws(()=>call(api),{message:e.message});return true;});
report();
