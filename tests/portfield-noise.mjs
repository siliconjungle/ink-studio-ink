import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fields} from '../web/geometry-fields.mjs';
import * as terrain from '../build/geometry/fields.mjs';
import * as module from '../build/portfield/noise.mjs';
import {installNoise} from '../web/portfield-noise.mjs';

const {near,report}=suite('portfield-noise');
const ref=original.KIT.procedural.generator,api={},ctx={seed:-372};
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const {compile}=fields(terrain,read);
installNoise({compiledModule:()=>module,load:path=>path==='KIT.procedural.fields.compile'?compile:read(path),
  provide(path,fn){api[path.split('.').at(-1)==='run'?decodeURIComponent(path.split('.').at(-2)):path.split('.').at(-1)]=fn;}});
for(const definition of [undefined,3,{type:'axis',axis:'z'},{type:'simplex',axes:['x','z']}]){
  for(const [a,b] of [[ref.noise(definition),api.noise(definition)],
    [ref.operations['proc.noise'].run({definition},ctx).value,api['proc.noise']({definition},ctx).value]]){
    near(a.spec,b.spec);
    assert.equal(a.seed,b.seed);
    near(a.sample(.25,.12,4),b.sample(.25,.12,4));
    near(a(-2,4,7),b(-2,4,7));
  }
}
function check(family,options,time=1.23){
  const args={family,options,time};
  let expected;
  try{expected=ref.operations['proc.noiseFamily'].run(args,ctx);}
  catch(e){assert.throws(()=>api['proc.noiseFamily'](args,ctx),{name:e.name,message:e.message});return;}
  const {value:b,info}=api['proc.noiseFamily'](args,ctx),a=expected.value;
  assert.equal(b.spec,info);
  near(expected.info,info,family);
  assert.equal(a.cost,b.cost);
  for(let i=-5;i<6;i++){
    const p=Array.from({length:info.dimension},(_,j)=>.19*i*(j+1)+j);
    near(a.value(...p),b.value(...p),family+JSON.stringify(options));
    near(a(...p,0),b(...p,0),family);
  }
  assert.throws(()=>b.value(1),RangeError);
}
for(const family of ['perlin','simplex','fractal','ridged','white','anisotropic','directional']){
  check(family,{});
  check(family,{periods:[3,null],output:'native'});
  check(family,{periods:[2,4],animationSpeed:-.7,disorder:.12});
  check(family,{dimension:4,periods:[null,3,7,null],disorder:.4});
  check(family,{dimension:3,periods:[null,3,null]});
  check(family,{dimension:9});
}
check('fractal',{carrier:'simplex',periods:[3.125,5],octaveRange:[2,5],gain:.66});
check('ridged',{lacunarity:1.5,periods:[1,2]});
check('directional',{angle:71,wander:0});
check('gaussian',{mean:3});
check('gaussian',{deviation:0});
check('gaussian',{mean:1.5,deviation:2.6,output:'native',periods:[4,19]});
check('blue',{rankSize:[5,7],periods:[5,null]});
for(const family of ['worley','voronoi','cellular']){
  check(family,{});
  check(family,{metric:'manhattan',disorder:.126,periods:[5,null],jitter:.83});
  check(family,{metric:'chebyshev',dimension:3,jitter:0});
  check(family,{dimension:3,periods:[5,null,12],animationSpeed:.3,output:'native'});
}
check('invalid',{});
report();
