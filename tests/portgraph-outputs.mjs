import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/outputs.mjs';
import {installOutputs} from '../web/portgraph-outputs.mjs';
import {literal} from '../web/portgraph.mjs';
const {near,report}=suite('portgraph-outputs');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
const linkedTime=timecode(T,path=>get(path));
const linkedFrame=frame=>linkedTime.create({fps:frame.fps}).at(frame.frame);
const load=path=>path==='KIT.procedural.takeTime'?linkedTime:
  path.startsWith('KIT.procedural.takeTime.')?linkedTime[path.split('.').at(-1)]:get(path);
const paths=new Map(),used=new Set();
installOutputs({ink:name=>{assert.equal(name,'portgraph_outputs');return I;},original:get,load,
  provide(path,fn,{partial}){
    assert.equal(partial,/valueProcessor|anim%2E|sim%2E(outputEvents|define|run|mpm|model|world)/.test(path));
    assert.equal(typeof get(path),'function',path);
    const parent=path.slice(0,path.lastIndexOf('.'));
    const owner={feedback:'procedural.rasterSimulation',model:'procedural.rasterSimulation',
      frameBank:'procedural.frameBanks',datamosh:'procedural.datamosh',subjectFeedback:'procedural.subjectFeedback',
      world:'world.graphPorts',worldPulse:'world.graphPorts',toSeconds:'procedural.conversions',
      toFrames:'procedural.conversions'}[parent.split('%2E')[1]];
    if(owner)assert.equal(get(parent),get(parent.replace('procedural.graph',owner)),path);
    assert(!paths.has(path));
    paths.set(path,[get(path),fn]);
  }},literal);
function compare(path,invoke){
  used.add(path);
  const [before,after]=paths.get(path);
  let expected;
  try{expected=invoke(before);}
  catch(e){assert.throws(()=>invoke(after),{name:e.name,message:e.message},path);return;}
  const actual=invoke(after);
  assert.deepStrictEqual(actual,expected,path);
  near(expected,actual,path);
  return actual;
}
const run=(key,source,options)=>compare('KIT.procedural.graph.operations.'+key.replace('.','%2E')+'.run',fn=>fn({source,options}));
const sim=(key,...args)=>run('sim.'+key,...args);
for(const shape of [[5],[3,2],[2,3,4]]){
  for(const components of [1,2,4]){
    const data=Float32Array.from({length:shape.reduce((a,b)=>a*b,components)},(_,i)=>i*.25-1);
    const {value}=sim('outputField',{shape,data,components},{unit:'kg'});
    assert.notEqual(value.data,data);
    for(const axis of [undefined,'x','y','z','bad'])for(const component of [undefined,0,1,4]){
      const spec={axis,index:axis?1:0,component};
      for(const share of [true,false]){
        const slice=sim('fieldRaster',value,{...spec,share});
        if(slice)assert.equal(slice.value.data.buffer===value.data.buffer,Boolean(slice.report.borrowed));
      }
      sim('fieldMesh',value,{...spec,heightScale:-.5,heightOffset:.1});
    }
  }
}
const raster={width:2,height:2,data:new Uint8Array([1,2,3,4]),colorSpace:'none',pivot:[1,2]};
const {value:grid}=sim('outputField',raster);
assert.deepEqual(grid.origin,[.5,.5]);
assert.equal(sim('fieldMesh',grid).value.tri.length,6);
sim('fieldRaster',{...grid,data:[1,2,3,4]},{share:true});
sim('fieldRaster',grid,{share:1});
sim('fieldMesh',grid,{heightScale:1e9});
sim('fieldMesh',grid,{heightScale:NaN});
for(const key of ['outputField','outputRaster']){
  const wrapped={status:'ok',value:{'a/b':{'~':[raster]}}};
  for(const path of ['/a~1b/~0/0',['a/b','~',0],'/missing','bad','/constructor','/~3',[]])sim(key,wrapped,{path});
  for(const source of [raster,{...raster,width:1.5},{status:'bad',reason:'not ready'},null,{},[0,1],{shape:[2],data:[0,NaN]}])
    sim(key,source);
  sim(key,raster,{bad:true});
}
for(const source of [[],[1,2,3],new Float32Array([1,2,3,4,5,6]),[[1,2],[3,4,5]],
  [{position:[1,2],velocity:[0,1],id:'left'},{point:[4,5,6]}],
  {positions:[1,2,3],velocities:[0,0,1],velocityValid:[0],ids:[42]},
  {positions:[1,2,3],velocities:[0,0,1]},[{point:[1]}],{positions:[2,3]},
  [{point:[1,2],id:'a'},{point:[3,4],id:'a'}],{positions:[1,2,3],velocityValid:[1]},null]){
  const out=sim('outputPoints',source);
  if(out)assert.ok(sim('pointRecords',out.value));
}
sim('pointRecords',{count:0});
const mesh={points:[[0,0,1],[1,0,1],[1,1,1]],faces:[[0,1,2]],mats:[{name:'x',rgb:'#4a31fe'}],
  vcol:[1,0,0,0,1,0,0,0,1],uvs:[0,0,1,0,1,1]};
for(const source of [mesh,{positions:mesh.points.flat(),indices:new Uint32Array([2,1,0])},
  {...mesh,faces:[[0,0,1]]},{...mesh,faces:[]},{...mesh,mats:[{name:'x',rgb:'#no'}]},
  {...mesh,normals:[]},{...mesh,points:[[9e6,0,0],...mesh.points.slice(1)]},null,{}]){
  sim('outputMesh',source);
}
const pcm={sampleRate:48000,channels:2,samples:new Float32Array([-.5,.25,0,-0,1,.25])};
const raw={sampleRate:44100,startSample:12,channels:{left:[.1,.2,.3],right:{samples:[1,0,-1],unit:'FS'}}};
const base={version:1,start:7,end:9,info:{sampleRate:8000}};
const native=(key,row)=>({...base,format:'ink-studio/'+key,...row});
const series={L:[1,2],R:[-3,4]};
for(const [source,options] of [[raw,{}],[pcm,{}],[native('wave-trace',{pressure:series}),{}],
  [native('wave-trace',{flow:series}),{measure:'flow'}],[native('resonant-mode-trace',{pickups:series}),{unit:'m'}],
  [native('coupled-resonant-mode-trace',{velocities:{body:series}}),{track:'body',measure:'velocity'}],
  [native('sensor-report',{kind:'wave',readings:{a:[0,.1]},rig:{sensors:{a:{quantity:{unit:'Pa'}}}}}),{}],
  [native('contact-excitation-trace',{tracks:{hit:{force:[1,2,3,4,5,6]}}}),{track:'hit'}]]){
  const {value}=sim('outputTrace',source,options);
  sim('outputTrace',value);
  const a=value.startSample,b=a+value.frames;
  for(const opts of [{},{from:a,to:b-1},{from:b,to:b},{from:a-1},{to:b+1},{from:b,to:a},{other:1}])
    sim('traceWindow',value,opts);
  const names=Object.keys(value.channels);
  for(const opts of [{},{gain:.1},{gain:0,channels:names.reverse(),startSample:1},{gain:1,channels:['bad']},
    {gain:100},{gain:1,startSample:Number.MAX_SAFE_INTEGER},{gain:1,channels:[names[0],names[0]]}])sim('outputAudio',value,opts);
}
for(const source of [pcm,{audio:pcm,startSample:2},{...pcm,channels:0},{...raw,frames:1},{...raw,channels:{}},
  native('wave-trace',{pressure:series}),native('sensor-report',{}),native('contact-excitation-trace',{}),null]){
  sim('outputTrace',source,{measure:'bad'});
  sim('outputAudio',source);
  sim('traceWindow',source);
}
for(const branch of ['graph','graphFunctions']){
  const path='KIT.procedural.'+branch+'.operations.fn%2EvalueProcessor.specialize';
  const program={format:'ink-studio/value-processor',version:1,precision:'f32',outputs:{t:'f32',s:'i32'},
    result:{t:['time'],s:['seed']}};
  const result=compare(path,fn=>{
    const {run,...schema}=fn({inputs:{program:{value:program}}});
    return {schema,value:run({program},{time:1.1,seed:3,functionExecution:{system:{seed:4294967295}}})};
  });
  assert.equal(result.value.s,-1);
  compare(path,fn=>fn({params:{program:{}}}));
}
for(const branch of ['graph','graph.arrays']){
  const data='KIT.procedural.'+branch+'.operations.data%2E';
  compare(data+'collect.run',fn=>fn({source:{get a(){this.b=2;return 1;}},keys:['a','b']}));
  for(const keys of [['a','b','a'],['toString'],['foo'],[],['__proto__'],['b','a','foo'],['a',,'b']]){
    const source=Object.create(null);
    source.a={id:1};source.b=undefined;source.__proto__='safe';
    const out=compare(data+'collect.run',fn=>fn({source,keys}));
    if(out&&keys[0]==='a')assert.equal(out.value[0],source.a);
    compare(data+'get.run',fn=>fn({record:source,key:keys[0]}));
  }
  for(const node of [{},{params:{a:2,b:1},inputs:{a:'number',x:'any'}},{params:{['__proto__']:0,constructor:2}},
    {inputs:{5:'x','0':'ok'},params:{a:1,'2':2}}]){
    compare(data+'record.specialize',fn=>{
      const {run,...schema}=fn(node);
      assert.equal(run(node).value,node);
      return schema;
    });
  }
}
const operation=name=>'KIT.procedural.graph.operations.'+name.replace('.','%2E')+'.run';
for(const fps of [24,30,{numerator:30000,denominator:1001},0,null]){
  for(const frame of [-8,0,1,2,99,.1]){
    const out=compare(operation('time.toSeconds'),fn=>fn({frame,fps}));
    for(const time of [out?.value,1/48,-1/48,1e20,-.1])for(const rounding of ['floor','ceil','nearest','exact','bad'])
      compare(operation('time.toFrames'),fn=>fn({time,fps,rounding}));
  }
}
const events=[{time:1},{at:0},{tick:1},{timecode:{numerator:1,denominator:2}},
  {timing:{format:'ink-studio/event-time',time:.5,sample:2,fraction:.25}},{time:.3333333333333333}];
const {value:log}=sim('outputEvents',events,{dt:.5,sampleRate:8});
assert.equal(log.entries.length,events.length);
sim('outputEvents',log);
for(const input of [[{time:-1}],[{tick:1}],[{time:NaN}],{},[{timing:{format:'ink-studio/event-time'}}]])
  sim('outputEvents',input);
const clock=original.KIT.procedural.takeTime.create({fps:24});
for(const take of [undefined,clock.at(0),{}])for(const options of [{},{from:0,to:.5},{from:1,to:0},{from:0},{from:.5,to:.5}]){
  const result=compare(operation('sim.eventWindow'),fn=>fn({source:log,options},{take}));
  if(result?.events.length)assert.equal(result.events[0],result.value.entries[0].event);
}
const [jsWindow,inkWindow]=paths.get(operation('sim.eventWindow')),firstTake=clock.at(0);
for(const source of [null,{}, {...log,dropped:-1},{...log,entries:[{at:0,event:{},exact:{numerator:'-1',denominator:'1'}}]},
  {...log,entries:[{at:{numerator:1,denominator:0},event:{}}]}])
  compare(operation('sim.eventWindow'),fn=>fn({source,options:{from:0,to:1}},{}));
assert.deepEqual(inkWindow({source:log,options:{}},{take:linkedFrame(firstTake)}),
  jsWindow({source:log,options:{}},{take:firstTake}));
const blockPcm={sampleRate:44100,channels:3,samples:new Float32Array(65538)};
blockPcm.samples.set([.1,-.5,1,.5,0,-1],blockPcm.samples.length-6);
// Inspect the transfer boundary without recursively comparing large arrays.
compare(operation('sim.outputTrace'),fn=>{
  const {value}=fn({source:blockPcm});
  return Object.values(value.channels).map(row=>row.samples.slice(-2));
});
const define=args=>compare(operation('sim.define'),fn=>fn(args,{seed:4}));
for(const args of [{kind:'bad'},{kind:'particles',settings:{a:undefined}},{kind:'mpm',clock:{dt:1}},
  {kind:'smoke',settings:{b:new Float32Array([-0,.5]),a:[true,2]},clock:{seed:-5}}])define(args);
for(const kind of ['particles','mpm']){
  const settings={width:8,height:8,...(kind==='mpm'?{bodies:[{points:[[4,4]]}]}:{limit:3})};
  const {value:recipe}=define({kind,settings,clock:{dt:1/48,maxTicks:8}});
  assert.ok(original.KIT.procedural.data.isImmutable(recipe));
  const path='KIT.procedural.graph.operations.sim%2E'+(kind==='mpm'?'mpm':'run')+'.instantiate';
  const result=compare(path,instantiate=>{
    const evaluate=instantiate(),args={recipe,checkpoint:{},options:{every:1,cache:2}};
    const start=evaluate(args,{time:0}),second=evaluate(args,{time:1/48});
    const rewind=evaluate(args,{time:0}),taken=evaluate(args,{time:0,take:clock.at(1)});
    const resumed=evaluate({...args,checkpoint:second.checkpoint,options:{time:1/48}},{time:0,take:{}});
    return {start,second,rewind,taken,resumed};
  });
  assert.equal(result.second.report.tick,1);
  assert.equal(result.rewind.report.tick,0);
  assert.equal(result.taken.report.tick,2);
  const sample=paths.get(path)[1]();
  assert.equal(sample({recipe,checkpoint:{},options:{}},{time:0,take:linkedFrame(clock.at(1))}).report.tick,2);
  assert.equal(result.resumed.report.tick,1);
  for(const time of [-1,100])compare(path,fn=>fn()({recipe,checkpoint:{},options:{}},{time}));
  compare(path,fn=>fn()({recipe:{},checkpoint:{},options:{}},{time:0}));
}
const service=(key,branch='anim')=>'KIT.procedural.graph.operations.'+branch+'%2E'+key+'.instantiate';
const frames=Array.from({length:3},(_,i)=>({width:3,height:2,channels:4,
  data:Uint8Array.from({length:24},(_,j)=>j%4===3?255:(j*13+i*50)%256)}));
for(const [name,settings] of Object.entries({datamosh:{},frameBank:{tiles:{size:[1,1]},history:3},
  subjectFeedback:{width:3,height:2}})){
  const path=service(name);
  const result=compare(path,create=>{
    const sample=create(),sequence={},observed=[];
    const capture=(i,time,seq,cut=false,options=settings)=>{
      const row=sample({source:frames[i],options,masks:{},reset:false},{time,take:{cut},sequence:seq});
      observed.push(row);
    };
    capture(0,0,sequence);capture(1,.1,sequence);capture(2,.1,sequence);capture(0,.2,sequence,true);
    capture(1,.3,{});capture(2,.4,sequence,false,{...settings});
    sample.clear();
    capture(0,0,sequence);
    return observed;
  });
  assert.equal(result.length,7);
  for(const reset of [1,true])compare(path,fn=>fn()({source:frames[0],reset,options:settings},{time:0}));
  compare(path,fn=>fn()({source:null,options:{unsupported:true}},{time:0}));
}
const feedback=service('feedback'),input={frames,flow:[],options:{dt:1/48,maxTicks:10}};
const echo=compare(feedback,fn=>{
  const evaluate=fn(),s={};
  return [0,1,3,2,4].map((tick,i)=>evaluate(input,{time:tick/48,seed:4,sequence:i?s:undefined}));
});
assert.equal(echo.at(-1).report.tick,4);
compare(feedback,fn=>fn()({...input,frames:[]},{time:0,seed:2}));
const model={format:'ink-studio/simulation-model',version:1,id:'test',revision:1,seed:1,numerics:{dt:1/48},
  domain:{},parameters:{},initial:{},boundaries:{},operators:{board:{kind:'reservations',revision:1,config:{}}},
  inputs:{},outputs:{},probes:{}};
const modelPath=service('model','sim'),args={model,commands:[],checkpoint:{},options:{}};
assert.equal(get(modelPath)()(args,{time:0}).value.tick,0);
const samples=compare(modelPath,fn=>{
  const run=fn();
  return [run(args,{time:0}),run(args,{time:.05}),run({...args,options:{tick:1}},{time:0})];
});
assert.equal(samples[2].value.tick,1);
for(const options of [{tick:-1},{invalid:true}])compare(modelPath,fn=>fn()({...args,options},{time:0}));
for(const [path,args] of [[feedback,input],[modelPath,{model,commands:[],checkpoint:{},options:{}}]]){
  const [js,ink]=paths.get(path);
  assert.deepEqual(ink()(args,{time:0,seed:4,take:linkedFrame(clock.at(1))}),js()(args,{time:0,seed:4,take:clock.at(1)}));
}
const worldPath=service('world','sim'),worldArgs={source:model,commands:[],options:{}};
const worldFrames=compare(worldPath,fn=>{
  const run=fn();
  const samples=[0,1/48,3/48,2/48,-1].map(time=>run(worldArgs,{time}));
  run.clear();
  return [...samples,run(worldArgs,{time:0,take:clock.at(1)})];
});
assert.equal(worldFrames.at(-1).report.tick,2);
const [worldJs,worldInk]=paths.get(worldPath);
assert.deepEqual(worldInk()(worldArgs,{time:0,take:linkedFrame(clock.at(1))}),
  worldJs()(worldArgs,{time:0,take:clock.at(1)}));
for(const options of [{tick:-1},{bad:1},{tick:0,eventFrom:2},{tick:1,queries:{bad:{}}}])
  compare(worldPath,fn=>fn()({...worldArgs,options},{time:0}));
for(const source of [{},{format:'bad'}])compare(worldPath,fn=>fn()({...worldArgs,source},{time:0}));
const pulsePath=operation('sim.worldPulse');
const frame={...worldFrames.at(-1).value,events:[{tick:1,kind:'ping',system:'board'},{tick:2,kind:'pong',system:'board'}]};
for(const source of [null,worldFrames[0].value,frame])for(const options of [{},{kind:'ping'},{system:'other'},
  {branch:'main'},{story:'a/b'},{missing:'error'},{missing:'bad'}])
  compare(pulsePath,fn=>fn({source,options}));
const eventsOut=compare(pulsePath,fn=>fn({source:frame,options:{kind:'ping'}}));
assert.equal(eventsOut.report.count,1);
assert.deepEqual(used,new Set(paths.keys()));
assert.equal(paths.size,32);
report();
