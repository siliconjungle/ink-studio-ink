import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as D} from '../build/portgraph/dispatch.mjs';
import {functions as R} from '../build/portfield/raster.mjs';
import {functions as O} from '../build/portfield/ops.mjs';
import {functions as A} from '../build/portfield/atlas.mjs';
import {functions as B} from '../build/portfield/budget.mjs';
import {installRaster} from '../web/portfield-raster.mjs';
import {installDispatch} from '../web/portgraph-dispatch.mjs';
import {literal} from '../web/portgraph.mjs';

const {near,report}=suite('portgraph-dispatch'),P=original.KIT.procedural;
const overrides=new Map(),nodes=new Map(),calls=new Map(),tested=new Set(),loaded=new Set();
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const monitor=Object.fromEntries(Object.entries(D).map(([name,fn])=>[name,(...args)=>{
  calls.set(name,(calls.get(name)??0)+1);
  return fn(...args);
}]));
const root='KIT.procedural.',media=root+'mediaGraph.';
installDispatch({ink:name=>{assert.equal(name,'portgraph_dispatch');return monitor;},
  load(path){loaded.add(path);return overrides.get(path)??get(path);},
  provide(path,fn,{partial}){
    const name=path.split('.')[4].replaceAll('%2E','.');
    assert(path.startsWith(root+'graph.operations.'));
    assert(!nodes.has(name));
    assert.equal(typeof get(path),'function',path);
    assert.equal(fn.length,get(path).length,name);
    assert.equal(partial,!['music.instrumentLibrary','music.instrumentPresets','fx.signalRecovery'].includes(name));
    if(/^(audio|music)\./.test(name))assert.equal(get(path),P.mediaGraph.operations[name].run);
    nodes.set(name,{ref:get(path),fn});
  }},literal);
assert.equal(nodes.size,25);
assert.equal(calls.size+loaded.size,0);
// These have independent installers. Only a shared operation object (not
// merely a matching run function) will be propagated by the Studio linker.
for(const [family,names] of Object.entries({
  audio:['auditionInstrumentSession','auditionRack','buildSampleInstrument','reconformEditorial',
    'renderEditorial','renderRack','reviseEditorial','spotFoley'],
  music:['auditionAtmosphere','auditionResamplingJam','branchResamplingJam','compareCritiqueEdits',
    'inspectCritiqueAudio','planTimbreOrchestration','prioritizeListeningQuestions','renderAtmosphere',
    'renderEditSession','renderResamplingJam','renderTransitions','suggestProduction'],
  sim:['worldRecord','worldScalar']
})){
  for(const key of names){
    const name=family+'.'+key;
    const owner=family==='sim'?original.KIT.world.graphPorts:P.mediaGraph;
    assert(!nodes.has(name));
    assert(P.graph.operations[name]);
    assert.equal(P.graph.operations[name],owner.operations[name],name);
  }
}
function compare(name,run,success=false){
  const {ref,fn}=nodes.get(name);
  let expected;
  try{expected=run(ref);}
  catch(error){
    if(success)throw error;
    assert.throws(()=>run(fn),{name:error.name,message:error.message},name);
    tested.add(name);
    return;
  }
  const value=run(fn);
  assert.deepEqual(value,expected,name);
  near(expected,value,name,0);
  tested.add(name);
  return value;
}
// Exercise the native service (including its error contract) before replacing
// it with an argument recorder. Distinct handles catch positional mistakes.
const direct={
  'audio.buildInstrumentSession':'instrumentSession.build source assets options',
  'audio.fitInstrument':'instrumentFit.fit source options',
  'audio.renderMixer':'mixer.render source assets',
  'audio.repairDialogue':'repairDialogue source options',
  'music.auditionPlayableSound':'playableSound.audition workshop assets options',
  'music.keepDiscoveredSound':'soundDiscovery.keep bank libraries selection',
  'music.planTimbreEvolution':'timbreEvolution.plan profile production settings assets',
  'music.renderLockedArrangement':'musicProduction.renderLockedArrangement source assets options',
  'music.renderProduction':'musicProduction.render source assets options',
  'music.renderSampleKit':'sampleKit.render source assets events options',
  'material.measure':'measuredMaterials.recover captures settings',
  'material.scanProcess':'scanProcessing.process source options defects illumination validity',
  'material.smartMask':'smartMasks.evaluate recipe bakes options add remove',
  'draw.fontText':'fontResources.render text faces options'
};
for(const [name,spec] of Object.entries(direct)){
  const [service,...keys]=spec.split(' ');
  const path=(/^(audio|music)\./.test(name)&&!service.startsWith('musicProduction.')?media:root)+service;
  const input=Object.fromEntries(keys.map(key=>[key,{}]));
  compare(name,run=>run(input));
  const output={};
  overrides.set(path,function(...args){
    assert.equal(this,get(path.slice(0,path.lastIndexOf('.'))),name);
    assert.equal(args.length,keys.length);
    keys.forEach((key,i)=>assert.equal(args[i],input[key],name));
    return output;
  });
  assert.equal(nodes.get(name).fn(input,{}),output);
  overrides.clear();
}
for(const key of ['instrumentLibrary','instrumentPresets']){
  const name='music.'+key;
  compare(name,run=>run().value===P.musicProduction[key],true);
  assert.equal(nodes.get(name).fn({},{}).value,P.musicProduction[key]);
}
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const source={arrangement,patches:{glass:P.musicProduction.instrumentPresets['glass-reed']},tracks:{lead:{patch:'glass'}}};
const options={sampleRate:8000,end:.06};
compare('music.renderProduction',fn=>fn({source,assets:{},options}),true);
const a={},b={};
compare('palette.recipe',run=>run({definition:{}}));
compare('material.paint',run=>run({source:{},session:{}}));
compare('material.validate',run=>run({source:{},profile:{}}));
compare('material.openPbr',run=>run({parameters:{},maps:{}}),true);
overrides.set('KIT.palette.recipe',definition=>({palette:a,roles:definition}));
const palette=nodes.get('palette.recipe').fn({definition:b});
assert.equal(palette.value.roles,palette.roles);
assert.equal(palette.roles,b);
overrides.set(root+'materialPaint.apply',(...args)=>args);
for(const diagnostic of [undefined,false,true]){
  const actual=nodes.get('material.paint').fn({source:a,session:b,tick:3,diagnostics:'ignore'},
    diagnostic===undefined?undefined:{materialDiagnostics:diagnostic});
  assert.deepEqual(actual,[a,b,{tick:3,diagnostics:diagnostic??false}]);
}
overrides.set(root+'materialValidation.inspect',(s,p)=>({report:{valid:p,source:s}}));
assert.deepEqual(nodes.get('material.validate').fn({source:a,profile:false}),{report:{valid:false,source:a},passed:false});
overrides.clear();
for(const names of [[],['a'],['a','a'],Array.from({length:33},(_,i)=>String(i))])
  compare('font.stack',fn=>fn({names,resources:{a:{}}}));
compare('font.resolve',fn=>fn({name:'toString',resources:{}}));
overrides.set(root+'graphTypes.validator',type=>v=>type==='fontResource'&&(v===a||v===b));
assert.equal(nodes.get('font.resolve').fn({name:'b',resources:{a,b}}).value,b);
assert.deepEqual(nodes.get('font.stack').fn({names:['b','a'],resources:{a,b}}).value,[b,a]);
overrides.clear();

for(const pixel of [true,false]){
  const name=pixel?'image.pixelProcessor':'image.fxMap',field=pixel?'program':'map';
  const descriptor={intent:'data',precision:'unorm8',layout:'r'};
  const definition=pixel?{format:P.pixelProcessor.format,version:1,precision:'f32',outputs:{tone:{descriptor}},result:{tone:['u']}}:
    {format:P.fxMap.format,version:1,root:'root',nodes:{root:{kind:'quadrant'}}};
  const node={inputs:{[field]:{value:definition}}};
  compare(name,fn=>fn({inputs:{[field]:{input:'bad'}}}));
  compare(name,fn=>{
    const {run,...schema}=fn(node);
    return {schema,result:run({[field]:definition,width:3,height:2},{time:1,seed:12})};
  },true);
  const sockets={ink:'grayImage',base:'colorImage',light:{type:'number'}};
  overrides.set(root+(pixel?'pixelProcessor':'fxMap')+'.compile',doc=>{
    assert.equal(doc,definition);
    return {sockets,ports:{},readsTime:true,report:{resources:['ink','base'],readsTime:true,readsSeed:true},
      run(request){assert.equal(this.sockets,sockets);return request;}};
  });
  const plan=nodes.get(name).fn({params:{[field]:definition}});
  const request=plan.run({[field]:definition,width:3,height:4,ink:a,base:b,light:5,
    ...(!pixel&&{background:a,options})},{time:12,seed:5,functionExecution:{system:{seed:0xffffffff}}});
  assert.deepEqual(request,{width:3,height:4,time:12,parameters:{light:5},...(pixel?{seed:-1,resources:{ink:a,base:b}}:
    {seed:5,background:a,options,images:{ink:a,base:b}})});
  overrides.clear();
}
installRaster({ink:key=>({portfield_raster:R,portfield_ops:O,portfield_atlas:A,portfield_budget:B})[key],provide:(path,fn)=>{
  if(['KIT.procedural.raster.rgba','KIT.procedural.raster.canvas'].includes(path))overrides.set(path,fn);
}});
compare('fx.signalRecovery',fn=>{
  const run=fn(),options={lockFrames:2,lossFrames:1},result=[];
  const image=P.raster.canvas({width:2,height:2});
  for(let i=0;i<15;i++){
    if(i===13)run.clear();
    result.push(run({source:i===4?null:image,options:i===14?{}:options,reset:i===8,available:true,
      quality:i===5?.2:1,tracks:[]},{time:i/10,take:{cut:i===10},sequence:i<6?0:1}));
  }
  return result;
},true);
compare('fx.signalRecovery',fn=>fn()({options:{lockFrames:0}},{time:0}));
for(const blendSeconds of [0,.5,1]){
  compare('fx.signalRecovery',fn=>{
    const run=fn(),trace=[],options={lossFrames:2,lockFrames:2,blendSeconds,trackId:3};
    const base=P.raster.canvas({width:8,height:3,color:[239,20,4,150]});
    const next=P.raster.canvas({width:8,height:3,color:[4,0,255,70]});
    base.data[3]=next.data[3]=0;
    const fallback=P.raster.canvas({width:8,height:3,color:[200,55,2,250]});
    for(let i=0;i<34;i++){
      const source=i===0?base:i<4?null:next;
      const tracks=i===5?[]:[{id:3,confidence:i===6?.3:1}];
      const result=run({source,options,tracks,fallback},{time:i/10,sequence:1});
      assert(Object.isFrozen(result.events)&&Object.isFrozen(result.status));
      trace.push(result);
      if(i===10){
        const cached=run({source:null,options},{time:i/10,sequence:1});
        assert.notEqual(cached.value.data,result.value.data);
        assert.equal(cached.status,result.status);
      }
    }
    return trace;
  },true);
}
compare('fx.signalRecovery',fn=>fn()({options:{trackId:1},tracks:[{id:1,confidence:3}]},{time:0}));
compare('fx.signalRecovery',fn=>fn()({options:{},source:{}},{time:0}));
compare('fx.signalRecovery',fn=>{
  const run=fn(),options={lossFrames:1,lockFrames:1,blendSeconds:1};
  const small=P.raster.canvas({width:1,height:1,color:[0,200,40,128]});
  const large=P.raster.canvas({width:2,height:1,color:[100,42,0,100]});
  const take=(source,time,quality=1,fallback=null)=>run({source,options,quality,fallback},{time});
  return [take(null,0),take(small,1,0),take(null,2,1,small),take(small,3),take(small,3.5),
    take(large,3.5),take(null,3),take(null,4,1,large)];
},true);
assert(!loaded.has(root+'signalRecovery.create'));
assert(calls.get('graph_fade')>0);
assert(calls.get('graph_signal')>0);
assert.deepEqual([...tested].sort(),[...nodes.keys()].sort());
for(const key of Object.keys(D).filter(k=>k.startsWith('graph_program__')))assert.equal(calls.get(key),1,key);
report();
