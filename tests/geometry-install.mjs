import assert from 'node:assert/strict';
import {original} from './geometry-reference.mjs';
import {install,math} from '../web/geometry.mjs';
import {surfaces} from '../web/geometry-surface.mjs';
import {transforms} from '../web/geometry-spatial.mjs';
import {functions as M} from '../build/geometry/math.mjs';
import {functions as T} from '../build/geometry/spatial.mjs';
import {functions as S} from '../build/geometry/surface.mjs';

// Fail on any compiled call during linking, including prepared ABI access.
// Property reads are cheap because lazyModule supplies the exported names.
const linked=new Set(),modules=new Map();
const originalAt=path=>path.split('.').reduce((v,k)=>v[k],original);
function compiledModule(name){
  if(!modules.has(name))modules.set(name,{
    functions:new Proxy({}, {get:(_,key)=>()=>assert.fail('Eager geometry call '+name+'.'+String(key))}),
    get compiledValues(){assert.fail('Eager compiled values '+name);}
  });
  return modules.get(name);
}
install({ink:name=>compiledModule(name).functions,compiledModule,original:originalAt,load:originalAt,
  provide(path,fn){
    assert.ok(!linked.has(path),path);
    assert.equal(typeof fn,'function');
    linked.add(path);
  }});
assert.ok(linked.has('KIT.rnd'));
assert.ok(linked.has('KIT.procedural.surface.mobius'));
assert.ok(!linked.has('KIT.TAU'));

const calls=[];
function track(module){
  return Object.fromEntries(Object.entries(module).map(([name,fn])=>[name,(...args)=>{
    calls.push(name);
    return fn(...args);
  }]));
}
const kit=math(track(M));
const {api,joinData}=surfaces(track(S),kit,transforms(track(T),kit.M),original.KIT.procedural.data);
assert.deepEqual(calls,[]);
const seeded=math(M);
seeded.seed(0);
for(let i=0;i<8;i++)assert.equal(kit.rnd(),seeded.rnd());
assert.equal(calls.filter(k=>k==='seed').length,1);
const explicit=math(track(M));
explicit.seed(0);
for(let i=0;i<8;i++)explicit.rnd();
assert.equal(calls.filter(k=>k==='seed').length,2);
assert.equal(kit.TAU,original.KIT.TAU);
assert.equal(kit.TAU,original.KIT.TAU);
assert.equal(calls.filter(k=>k==='tau').length,1);
for(const method of ['mobius','kleinBottle','catenoid','helicoid']){
  const a=api[method](),b=api[method]();
  assert.equal(a.topology,b.topology);
  assert.ok(joinData.has(a.topology));
}
assert.equal(calls.filter(k=>k==='topology').length,4);
const spec={id:'c',origin:[0,0,0],radius:1,height:1};
const a=api.cylinder(spec),b=api.cylinder(spec);
assert.equal(calls.filter(k=>k==='local').length,0);
assert.deepEqual(a.closest([.2,.4,.8]),b.closest([.2,.4,.8]));
assert.equal(calls.filter(k=>k==='local').length,1);
console.log(JSON.stringify({linked:linked.size,eagerGeometryCalls:0}));
