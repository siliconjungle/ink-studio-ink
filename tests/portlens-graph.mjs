import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as graph} from '../build/portlens/graph.mjs';
import {installGraphUtilities} from '../web/portlens.mjs';
const api={},ref=original.KIT.renderGraph;
const {near,report}=suite('Render graph resources, owner groups and color cubes');
installGraphUtilities({ink:key=>{assert.equal(key,'portlens_graph');return graph;},
  load:k=>k.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');api[name]=fn;}});
assert.equal(Object.keys(api).length,3);
const quality={scale:.6,maxPixels:117,maxSamples:13};
const specs=[
  {type:'mask',enabled:false},{type:'feedback',budget:quality},{type:'blur',enabled:false},
  {type:'outline',effect:true,budget:quality},{type:'frameAge',slots:5,regions:[1,2]},
  {type:'frameBank',bank:{rules:[1,2,3],refresh:true,grid:{}},budget:quality},
  {type:'motionSmear',motion:{}},{type:'pixelSort',effect:true,span:7,budget:quality},
  {type:'address',address:{filter:'linear'}},{type:'window',window:{place:{size:[7,9]},sourceMask:true,linear:true}},
  {type:'history'},{type:'halation',effect:true,budget:quality}
];
const passes=specs.map((s,i)=>({id:'n'+i,input:i?'n'+(i-1):'scene',enabled:true,
  dependencies:i?[...new Set(['n'+(i-1),...(i===6?['n0','n2']:[])])]:['scene'],...s}));
const lastUse=new Map();
passes.forEach((p,i)=>p.dependencies.forEach(id=>lastUse.set(id,i)));
const plan={passes,lastUse};
for(const dims of [[1,1],[3,700],[550,2],[128,75],[10,17]])
  near(ref.resources(plan,...dims),api.resources(plan,...dims),'layout',0);
for(const name of ['maxWork','maxHistoryPixels','maxTransientPixels']){
  const limited={...plan,budget:{[name]:1}};
  let error;try{ref.resources(limited,24,32);}catch(e){error=e;}
  assert(error);assert.throws(()=>api.resources(limited,24,32),{message:error.message});
}
for(const world of [{count:3},{count:6,renderMetadata:{objectIds:[1,1,0,0,2,0],objects:[null,2,'2'],
  materialIds:[0,0,1,0,0,1],materials:[null,'2'],targetIds:[0,0,0,0,1,0],targets:[null,{entity:'2'}]}}])
  near(ref.ownerGroups(world),api.ownerGroups(world),'owners',0);
const stack={name:'rotate',steps:[{type:'hue',degrees:45}]};
for(const cubeSize of [3,5]){
  const options={stack,cubeSize},a=ref.cube(options),b=api.cube(options);
  near(a.data,b.data,'cube bytes',0);assert.equal(api.cube(options),b);
  for(const p of [[0,0,0],[1,.3,.8],[.1,.7,1]])near(a.sample(p),b.sample(p),'lut',0);
  stack.steps[0].degrees+=5;assert.notEqual(api.cube(options),b);
}
report();
