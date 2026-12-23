import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as dispatch} from '../build/portmedia/dispatch.mjs';
import {functions as locked} from '../build/portmedia/locked.mjs';
import {install} from '../web/portmedia.mjs';
import {productionPaths} from '../web/portmedia-production.mjs';

const {near,report}=suite('mediaGraph.production');
const P=original.KIT.procedural,ops=P.mediaGraph.operations;
const ports=new Map(),tested=new Set();
let ready=false;
install({ink(name){
  if(name==='portmedia_core')return {};
  assert.ok(ready);
  if(name==='portmedia_locked')return locked;
  assert.equal(name,'portmedia_dispatch');
  return dispatch;
},original:path=>assert.fail(path),load(path){
  assert.ok(ready);
  assert.match(path,/^KIT\.procedural\.(musicArrangementLocks|musicProduction\.(compile|renderCompiled|meters|instrumentPresets|instrumentLibrary))$/);
  return path.split('.').reduce((o,k)=>o[k],original);
},provide(path,fn,{partial}){
  if(!productionPaths.includes(path.slice('KIT.procedural.mediaGraph.'.length)))return;
  assert.equal(partial,true);
  const name=path.split('%2E')[1].split('.')[0];
  assert.equal(fn.length,ops['music.'+name].run.length);
  ports.set(name,fn);
}});
ready=true;
function compare(key,...args){
  const before=ops['music.'+key].run,after=ports.get(key);
  tested.add(key);
  let expected;
  try{expected=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=after(...args);
  near(expected,actual,key,0);
  assert.deepEqual(actual,expected);
  return actual;
}
for(const key of ['instrumentLibrary','instrumentPresets']){
  assert.equal(compare(key).value,P.musicProduction[key]);
  assert.equal(compare(key,null).value,P.musicProduction[key]);
}
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const source={arrangement,patches:{glass:P.musicProduction.instrumentPresets['glass-reed']},tracks:{lead:{patch:'glass'}}};
const options={sampleRate:8000,stems:true,end:1.42};
assert.ok(compare('renderProduction',{source,options}));
compare('renderProduction',{source:{},options});
const edit={format:'ink-studio/locked-arrangement',version:1,id:'swap',source,
  production:{...source,tracks:{lead:{patch:'glass',gain:-9}}},range:{from:0,to:3}};
const run=(source=edit,settings=options)=>compare('renderLockedArrangement',{source,options:settings});
assert.ok(run().report.edit.replacementSamples>8192);
assert.ok(run({...edit,locks:{regions:[{id:'hold',from:.3,to:.6}]}},{...options,start:.1,layers:{lead:.8}}));
assert.ok(run({...edit,production:source,fade:0,locks:{tracks:{lead:'all'}}},{...options,stems:false}));
run({},options);
run(edit,{...options,layers:{missing:1}});
run({...edit,range:{from:2,to:1}});
run({...edit,locks:{tracks:{lead:'all'}}});
assert.deepEqual(tested,new Set(ports.keys()));
assert.equal(tested.size,4);
assert.equal(locked.clipped([1,0,-1,0,0,-1.1,2,2]),2);
report();
