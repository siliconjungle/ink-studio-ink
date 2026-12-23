import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/filter.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installFilters} from '../web/portpixel-filter.mjs';
const {near,report,random}=suite('pixel filter plans and tiles');
const R=raster(RI,RO);
const ports=new Map(),seen=new Set();
const lookup=path=>path.split('.').reduce((v,k)=>v[decodeURIComponent(k)],original);
installFilters({ink:key=>{assert.equal(key,'portpixel_filter');return I;},
  load:path=>R[path.split('.').at(-1)],
  provide(path,fn){assert.equal(typeof lookup(path),'function');assert.ok(!ports.has(path));ports.set(path,fn);}});
function check(name,...args){
  const path='KIT.procedural.pixelEffects.'+name;
  const ref=lookup(path),fn=ports.get(path);
  let expected;
  try{expected=ref(...args);}catch(error){
    assert.throws(()=>fn(...args),{name:error.name,message:error.message});return;
  }
  near(expected,fn(...args),name,0);seen.add(path);
}
const width=8,height=5;
const source={width,height,channels:4,pivot:[2,.4],data:Uint8Array.from({length:width*height*4},(_,i)=>i%8===3?0:random()*256)};
const other={width,height,channels:2,data:Float64Array.from({length:width*height*2},()=>random()*300-10)};
const path={points:[[0,0],[0,0],[2,-1],[4,3]],closed:true};
for(const edge of ['wrap','clamp','transparent'])for(const tileSize of [false,3,[4,2]]){
  for(const kernel of [{},{radius:0},{radius:3,kind:'box'},{kernel:[[1,2,1],[0,3,5],[0,0,1]]}]){
    const options={tileSize,edge,...kernel};
    check('planKernelBlur',source,options);check('kernelBlur',source,options);
    check('operations.fx%2EkernelBlur.run',{source:other,options});
  }
  for(const filter of ['linear','nearest']){
    const options={edge,tileSize,filter,samples:9,anchor:'center',falloff:'end'};
    check('planPathBlur',source,path,options);check('pathBlur',source,path,options);
    check('operations.fx%2EpathBlur.run',{source:other,path,options});
  }
}
for(const points of [[[1,1],[1,1]],[[0,0],[1e6,-1e6]]]){
  check('planPathBlur',source,points,{tileSize:2});check('pathBlur',source,points,{tileSize:2});
}
for(const opts of [{radius:65},{sigma:0},{kernel:[[0]]},{edge:'mirror'},{tileSize:0}]){
  check('planKernelBlur',source,opts);check('kernelBlur',source,opts);
}
for(const size of [{width:8192,height:8192},{width:3000,height:3000},{width:1024,height:1000}]){
  check('planKernelBlur',size,{radius:64});check('planPathBlur',size,path,{tileSize:false});
}
check('pathBlur',source,[],{});check('planPathBlur',source,path,{samples:1});
assert.equal(seen.size,ports.size);report();
