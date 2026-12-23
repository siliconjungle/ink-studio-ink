import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/portauthor.mjs';

// No generated code is needed for the cold installer check. Every Ink
// function is a trap, including exports enumerated by numericKernels.
const {near,report}=suite('authoring deferred module startup');
const loads=[],registered=new Map();
const tables=['channels','globals','materials','layers','routes'];
function ink(module){
  const trap=name=>(...args)=>{
    loads.push([module,name,...args]);
    if(name==='routes')return {paths:[],kinds:[]};
    if(tables.includes(name))return [];
    throw Error('Unexpected call to '+module+'.'+name);
  };
  return new Proxy(Object.fromEntries(tables.map(key=>[key,trap(key)])),{
    get:(target,key)=>target[key]??trap(key)
  });
}
install({ink,original:key=>key.split('.').reduce((obj,k)=>obj[k],original),
  provide(path,fn){
    assert.equal(registered.has(path),false,path);
    registered.set(path,fn);
  }});
near(0,loads.length,'cold calls',0);
const visual=registered.get('KIT.authoring.assetReferences.visual');
const doc={};
for(const type of ['scene','scene','world','world']){
  assert.equal(visual(doc,type),doc);
  near(type==='scene'?1:2,loads.length,'per-type routes',0);
}
assert.deepEqual(loads,[['portauthor_paths','routes','scene'],['portauthor_paths','routes','world']]);
report();
