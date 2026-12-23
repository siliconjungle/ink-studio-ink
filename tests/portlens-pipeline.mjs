import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/pipeline.mjs';
import {installPipeline} from '../web/portlens.mjs';
const {near,report}=suite('Graph compilation, dependency liveness and editable passes');
const ref=original.KIT.renderGraph,api={},load=p=>p.split('.').reduce((o,k)=>o[k],original);
installPipeline({load,original:load,ink:key=>{assert.equal(key,'portlens_pipeline');return I;},provide(path,fn,{partial}){
  assert(partial);api[path.split('.').at(-1)]=fn;
}});
const passes=[{id:'region',type:'mask',volume:{at:[1,2,3],extent:[2,1,1]}},
  {id:'flip',type:'reflection',mask:'region'},{id:'skip',type:'reflection',enabled:false},
  {id:'a',type:'history',select:{object:'hero'}},{id:'b',type:'frameAge',regions:[
    {mode:'delay',frames:3},{mode:'hold',start:0},{mode:'replay',start:2,frames:4,mask:'region'}]},
  {id:'c',type:'frameBank',tiles:{size:[2,2]},refresh:'region'},
  {id:'d',type:'feedback',warp:{zoom:.99}},{id:'distort',type:'distortion',rows:[{at:0,tint:[1,2,3]}]},
  {id:'join',type:'composite',source:'a'},{id:'final',type:'bloom'}];
function view(plan){
  return plan&&{...plan,lastUse:[...plan.lastUse],captures:[...plan.captures]};
}
for(const output of ['scene','skip','a','final'])for(const capture of [[],['join','region'],['final','skip']]){
  const graph={passes,output};
  near(view(ref.prepare(graph,capture)),view(api.prepare(graph,capture)),'prepare',0);
}
function edit(p){
  const editor=p.create({passes:[{id:'r',type:'reflection'},{id:'a',type:'reflection'}]});
  const calls=[];
  const save=()=>{
    assert(Object.isFrozen(editor.snapshot().passes));
    const plan=p.prepare(editor);
    assert.equal(plan,p.prepare(editor.snapshot()));
    calls.push(view(plan),editor.snapshot());
  };
  save();editor.insert({id:'g',type:'reflection'},1);save();
  editor.move('g',2);save();editor.move('g',0);save();
  editor.remove('r');save();editor.update('g',{axis:'x'});save();
  assert.throws(()=>editor.insert({id:'g',type:'reflection'}));save();
  editor.replace({passes:[]});save();
  return calls;
}
near(edit(ref),edit(api),'edit',0);
const specialized={passes:[{id:'tiles',type:'rasterSchedule',indices:{slot:'art'},palette:['#ff0099'],schedule:[]}]};
near(view(ref.prepare(specialized)),view(api.prepare(specialized)),'specialized',0);
for(const bad of [{passes:[{type:'unknown'}]},{passes,output:'region'},{passes:[...passes,{type:'feedback',id:'more'}]}]){
  assert.throws(()=>ref.prepare(bad),e=>{
    assert.throws(()=>api.prepare(bad),{name:e.name,message:e.message});return true;
  });
}
report();
