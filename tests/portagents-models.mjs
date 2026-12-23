import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/models.mjs';
import {installModels} from '../web/portagents.mjs';

const W=original.KIT.world,{near,report}=suite('simulation model interfaces');
const api={},pending=new Set();
installModels({ink(key){assert.equal(key,'portagents_models');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const name=path.split('.').at(-1);
    assert.equal(partial,name!=='system');assert(!api[name]);api[name]=fn;pending.add(name);
  }});
function attempt(call){try{return {value:call()};}catch(e){return {error:[e.name,e.message]};}}
function compare(name,call){
  const before=attempt(()=>call(name==='manifest'?W.manifest:W.models[name])),after=attempt(()=>call(api[name]));
  assert.deepEqual(after,before,name);near(before,after,name,0);
  if(!before.error)pending.delete(name);
  return after.value;
}
const check=(name,...args)=>compare(name,fn=>fn(...args));
const kind='portagents-model-fixture';
W.kernels.register(kind,{inputs:{x:'number'},outputs:{y:'number'},prepare({gain}){
  let y=0;
  return {reset(){y=0;return {y};},advance({input}){y+=gain*input.x;return {y};},
    snapshot(){return {buffers:{acc:new Float64Array([y])}};},restore({buffers}){y=buffers.acc[0];}};
}});
const model={format:W.models.format,version:1,id:'fixture',revision:1,seed:43,numerics:{dt:.1},
  domain:{'x/y':{'~':4}},boundaries:{},initial:{x:3},parameters:{gain:2},
  parameterSchema:{gain:{type:'number',min:1,max:3,choices:[1,2,3]}},
  inputs:{input:'op/x'},outputs:{output:'op/y'},probes:{},
  operators:{op:{kind,revision:1,config:{gain:{$model:'/parameters/gain'},other:[{$model:'/domain/x~1y/~0'}]}}},
  commands:[{tick:1,input:'input',value:{$model:'/initial/x'}}]};
for(const options of [undefined,{drive:['input'],seed:0},{parameters:{gain:3}}]){
  const system=check('system',model,options);assert.equal(system.config.model,model);
}
check('system',{});
for(const options of [{},{parameters:{gain:1},seed:-1},{parameters:{gain:3}},{parameters:{gain:2.5}},
  {parameters:{gain:0}},{parameters:{typo:2}},{seed:1.5}])check('instantiate',model,options);
const source={modules:{source:model},instances:{child:{module:'source',parameters:{gain:{$model:'/parameters/gain'}}}}};
assert.equal(check('expand',source,model).systems.child.config.parameters.gain,2);
check('expand',{...source,systems:{child:{}}},model);
check('expand',{...source,instances:{other:{module:'missing'}}});
const plain={id:'plain'};assert.equal(check('expand',plain),plain);
for(const input of [{},{dt:0},{seed:1.5},{entities:{a:{parent:'b'},b:{parent:'a'}}},
  {entities:{a:{tags:['  ']}}},{entities:{a:{sockets:{left:[1,2,3]}},b:{anchor:{entity:'a',socket:'left'}}}},
  {entities:{a:{parent:'missing'}}},{prefabs:{x:{revision:0}}}])check('manifest',input);
const world=check('compile',model);
assert.equal(world.systems.op.config.other[0],4);assert(Object.isFrozen(world));
for(const patch of [{seed:null},{numerics:{dt:.1,blockSize:0}},{operators:{}},{inputs:{bad:'wrong'}},
  {probes:{probe:{field:'a',at:{point:[1,2,3],socket:'test'}}}},{parameterSchema:{gain:{type:'number',min:4,max:2}}},
  {parameterSchema:{gain:{type:'number',max:null}}},{...source}])check('compile',{...model,...patch});
for(const path of ['/unknown/key','/initial/bad','/parameters/constructor','bad','/initial/~9'])
  check('compile',{...model,commands:[{tick:1,input:'input',value:{$model:path}}]});
const ports={inputs:{'op/x':{}},outputs:{'op/y':{}}};
check('checkInterface',world,ports,new Set(),{});
check('checkInterface',world,ports,new Set(['op/x']),{});
check('checkInterface',world,{...ports,outputs:{}},new Set(),{});
const value={n:[1,2]};
assert.notEqual(check('command',world,'input',value,3).args.value,value);
check('command',world,'wrong',1,0);
check('sample',{view:()=>({world:{}})});
compare('sample',fn=>{
  const calls=[],signal={n:4};
  const simulationModel={...world.simulationModel,outputs:{a:'op/y',b:'op/y',missing:'missing'},
    probes:{test:{field:'f',at:[0,0,0],args:{x:1}}}};
  const result=fn({view:()=>({world:{simulationModel},tick:1,time:.1,signals:{'op/y':signal}}),
    query:()=>({probe(...args){calls.push(args);return 5;}})});
  assert.equal(result.outputs.a,signal);return {calls,result};
});
const playback=compare('session',fn=>{
  const session=fn(model,{commands:[{tick:2,input:'input',value:7}],checkpointEvery:2});
  session.seek(3);
  const saved=session.checkpoint();
  return {signals:session.view().signals,checkpoint:saved,resumed:fn(model,{checkpoint:saved}).view().signals};
});
assert(playback);
check('session',model,{checkpoint:{}});
assert.deepEqual([...pending],[]);
report();
