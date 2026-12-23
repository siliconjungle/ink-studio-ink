import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {connect,inventory} from '../web/bridge.mjs';
import {createStudio} from '../build/studio.mjs';
const require=createRequire(import.meta.url);
const original=require('ink-studio');

test('the Ink package preserves the pinned Studio callable surface',()=>{
  const before=inventory(original),kit=original.load(),dot=kit.KIT.V.dot;
  const math=require.resolve('../build/geometry/math.mjs');
  assert.equal(require.cache[math],undefined);
  const runtime=createStudio(original),studio=runtime.studio;
  assert.equal(original.load().KIT.V.dot,dot);
  assert.notEqual(studio.load().KIT.V.dot,dot);
  // Include kernels resolved through symlinks in isolated link checks.
  const opened=Object.keys(require.cache).filter(path=>/[/\\]build[/\\][^/\\]+[/\\][^/\\]+\.mjs$/.test(path));
  assert.deepEqual(opened,[],'all linked kernels must wait for their first call');
  assert.equal(studio.load().KIT.V.dot([2,4,6],[3,5,7]),68);
  assert.equal(studio.load().KIT.clamp(1,0,2),1);
  assert.ok(require.cache[math]);
  assert.deepEqual(inventory(studio),before);
  assert.deepEqual(inventory(require('..')),before);
  assert.equal(studio.load(),studio.load());
  assert.equal(studio.load().SCENES,kit.SCENES);
  assert.equal(runtime.load('KIT.V.dot'),studio.load().KIT.V.dot);
  assert.equal(runtime.original('KIT.V.dot'),dot);
  for(const path of before){
    assert.equal(typeof runtime.load(path),'function',path);
    assert.equal(typeof runtime.original(path),'function',path);
  }
  for(const path of Object.keys(runtime.coverage))assert.ok(before.includes(path),path);
});

test('frozen branches, aliases, getter laziness and factory properties',()=>{
  let gets=0;
  const fn=Object.freeze(Object.assign(function factory(){return 1;},{static:()=>3,other:()=>4}));
  const branch=Object.freeze({create:fn,alias:fn,get lazy(){gets++;return 1;}});
  const base=Object.freeze({load:()=>Object.freeze({KIT:branch})});
  const result=connect(base,{},{
    geometry({provide,load}){
      provide('KIT.create',()=>2,{partial:true});
      provide('KIT.create.static',()=>load('KIT.alias')()+7);
    }
  });
  const kit=result.studio.load().KIT;
  assert.equal(gets,0);
  assert.ok(Object.isFrozen(kit)&&Object.isFrozen(kit.create));
  assert.equal(kit.create(),2);
  assert.equal(kit.create.static(),8);
  assert.equal(kit.create.other(),4);
  assert.equal(kit.alias,fn);
  assert.equal(fn.static(),3);
  assert.equal(result.coverage['KIT.create'].partial,true);
  assert.throws(()=>connect(base,{},[({provide})=>provide('KIT.typo',()=>0)]),/Unknown Studio path/);
  assert.throws(()=>connect(base,{},[({provide})=>{provide('KIT.create',fn);provide('KIT.create',fn);}]),/Duplicate/);
});

test('a synchronous Studio import delays compiled support until first use',async()=>{
  const {lazyModule}=await import('../web/lazy.mjs');
  let opened=0;
  const data={functions:{step:x=>x+1},compiledValues:{step:1},
    prepareCompiled:(...args)=>args,callPreparedCompiled:(key,args)=>[key,...args]};
  const module=lazyModule(()=>{opened++;return data;},['step']);
  const step=module.functions.step;
  assert.equal(opened,0);
  assert.equal(step(42),43);
  assert.equal(module.compiledValues.step,1);
  assert.deepEqual(module.prepareCompiled('step',[]),['step',[]]);
  assert.deepEqual(module.callPreparedCompiled('step',[34]),['step',34]);
  assert.equal(step(10),11);
  assert.equal(opened,1);
  assert.equal(module.functions.missing,undefined);
});

test('graph aliases share a method only on the same receiver and property',()=>{
  let touched=false;
  const original=()=>0;
  const shared={run:original,other:original,get lazy(){touched=true;return 4;}};
  shared.loop=shared;
  Object.freeze(shared);
  const operation=Object.freeze({'color.blend':shared});
  const base=Object.freeze({load:()=>({graph:operation,image:operation,copy:{run:original}})});
  const result=connect(base,{},{
    images({provide}){provide('image.color%2Eblend.run',()=>11,{partial:true});}
  });
  const {graph,image,copy}=result.studio.load();
  assert.equal(graph['color.blend'].run,image['color.blend'].run);
  assert.equal(graph['color.blend'].run(),11);
  assert.equal(image['color.blend'].other,original);
  assert.equal(copy.run,original);
  assert.deepEqual(result.coverage['graph.color%2Eblend.run'],
    {part:'images',partial:true,aliasOf:'image.color%2Eblend.run'});
  assert.equal(touched,false);
});

test('the linked Studio shares the exact registered method across discovered aliases',()=>{
  const runtime=createStudio(original);
  let count=0;
  for(const [path,entry] of Object.entries(runtime.coverage)){
    const target=entry.aliasOf;
    if(!target)continue;
    assert.equal(runtime.original(path),runtime.original(target),path);
    assert.equal(runtime.load(path),runtime.load(target),path);
    assert.equal(runtime.coverage[target].partial,entry.partial,path);
    count++;
  }
  assert.ok(count>0);
});
