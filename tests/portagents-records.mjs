import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/records.mjs';
import {installRecords} from '../web/portagents.mjs';
const W=original.KIT.world,B={},ports={}, {near,report}=suite('world records');
let installed=false;
installRecords({ink(name){assert.equal(name,'portagents_records');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){
    const [,,group,key,op]=path.split('.');
    if(op)ports[op.replace('%2E','.')]=fn;
    else (B[group]??={})[key]=fn;
    assert.equal(partial,group==='history'||key==='catalog');
  }});
installed=true;
function compare(a,b,label){assert.deepEqual(b,a,label);near(a,b,label,0);}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
for(const scalar of [true,false]){
  const name=scalar?'sim.worldScalar':'sim.worldRecord';
  const a=W.graphPorts.operations[name].instantiate(),b=ports[name]();
  const options={query:'pose',missing:'hold',...(scalar?{range:[-2,4]}:{})};
  const source=(tick,sample)=>({world:'a',branch:'main',seed:1,tick,samples:{pose:sample}});
  const live=source(3,{status:'ok',value:scalar?.5:{x:[2]}}),absent=source(4,{status:'missing',reason:'absent'});
  function run(frame,time=1,extras={},config=options){
    const args=[{source:frame,options:config},{time,sequence:'a',...extras}];
    const x=a(...args),y=b(...args);compare(x,y,name);return y;
  }
  run(null);run(source(1));run(source(2,{status:'ok',value:null}));
  const first=run(live);
  assert.equal(run(absent).value,first.value);
  if(!scalar)assert(Object.isFrozen(first.value.x));
  run(null);run(absent,0);run(live);run(absent,2,{take:{cut:true}});
  run(live);run(absent,2,{sequence:'b'});run(live);run(source(1));run(live);
  const stream={};W.graphPorts.tagFrame(live,stream);W.graphPorts.tagFrame(absent,stream);
  run(live);run(absent);W.graphPorts.tagFrame(absent,{});run(absent);
  run(live);a.clear();b.clear();run(absent);
  for(const value of [-3,-2,0,4,8,NaN,Infinity,[],new Date()])run(source(5,{status:'ok',value}));
  for(const config of [{},{query:'x',missing:'error'},{query:'x',range:[1,1]},{query:'x',fallback:null}]){
    const attempt=f=>f({source:null,options:config},{time:1});
    compare(fail(()=>attempt(a)),fail(()=>attempt(b)),'bad settings');
  }
}
const world=W.manifest({seed:-32,history:{past:[{id:'older',tick:-32}]}});
const rule={id:'storm',count:24,start:-30,chance:.63,event:{kind:'wind',data:{$choose:['{tick}',{n:'{index}',name:'{id}'}]}},
  edits:[{op:'set',path:['metadata','storm'],value:{$choose:['rain','wind']}}]};
for(const rules of [[],[rule],[{...rule,count:0}],[rule,{...rule,id:'later',interval:0}]]){
  const a=W.history.generate(world,rules),b=B.history.generate(world,rules);compare(a,b,'history');
}
const trace={status:'ok',points:[[0,0,0],[2,0,2]]};
for(const args of [{},{width:2,material:'sand'}])compare(W.history.trail(world,'road',trace,args),B.history.trail(world,'road',trace,args),'trail');
for(const fn of [h=>h.trail(world,'road',trace,{width:0}),h=>h.trail(world,'road',{}),
  h=>h.generate(world,[rule,rule]),h=>h.generate(world,[{...rule,start:0}]),
  h=>h.generate(world,[{...rule,chance:1,event:{kind:'bad',x:{$choose:[]}}}])])
  compare(fail(()=>fn(W.history)),fail(()=>fn(B.history)),'invalid history');
const pack={format:'ink-studio/asset-pack',version:1,id:'wood',title:'Wood',revision:1,
  materials:[{id:'wood/oak',label:'Oak'},{id:'wood/pine',label:'Pine'}]};
const scene={assetPacks:[pack],entities:{log:{materialAsset:'wood/oak',materialWetness:.4}}};
function checkMaterials(M){
  const c=M.catalog(scene);
  assert.equal(c,M.catalog(scene));assert.equal(M.catalog({}),undefined);
  const query={field:name=>({materialProfile:name==='wet'}),probe:name=>({status:name,value:3})};
  return [M.profile(c.getMaterial('wood/oak'),.2),
    ...[{}, {entity:'log'}, {entity:'log',materialAsset:'wood/pine'}, {entity:'log',materialWetness:.8}].map(b=>M.forBody(c,scene,b)),
    M.validateEntity(c,scene.entities.log),M.checkSurface(query,'wet'),M.checkSurface(null),
    ...['ok','invalid',''].map(name=>M.probe(query,name,[0,0,0])),
    fail(()=>M.checkSurface(query,'wrong')),fail(()=>M.validateEntity(c,{materialWetness:1})),
    fail(()=>M.validateEntity(c,{materialAsset:'unknown'})),fail(()=>M.validateEntity(c,{...scene.entities.log,materialWetness:NaN}))];
}
compare(checkMaterials(W.materials),checkMaterials(B.materials),'materials');
report();
