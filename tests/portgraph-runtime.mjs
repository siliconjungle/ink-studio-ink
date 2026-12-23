import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/runtime.mjs';
import {functions as G} from '../build/portgraph/groups.mjs';
import {functions as C} from '../build/portgraph/core.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {installRuntime} from '../web/portgraph-runtime.mjs';
import {installCore,valid,literal} from '../web/portgraph.mjs';
import {installGroups} from '../web/portgraph-groups.mjs';

const {near,report}=suite('portgraph-runtime');
const P=original.KIT.procedural,reference=P.graph.create;
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const calls=new Map(),methods=new Map(),loaded=new Set();
const monitor=api=>Object.fromEntries(Object.entries(api).map(([key,fn])=>[key,(...args)=>{
  calls.set(key,(calls.get(key)??0)+1);
  return fn(...args);
}]));
const modules={portgraph_runtime:monitor(I),portgraph_core:monitor(C),portgraph_groups:monitor(G)};
let kit;
const bridge={ink:name=>modules[name],original:get,load:path=>{
  loaded.add(path);
  return path==='KIT'?kit:methods.get(path)??get(path);
},provide:(path,fn,options)=>{
  if(path==='KIT.procedural.graph.create')assert(options.partial);
  methods.set(path,fn);
}};
installRuntime(bridge);
installGroups(bridge,{valid,literal});
installCore(bridge);
assert.equal(calls.size,0);
assert.equal(loaded.size,0);
const create=methods.get('KIT.procedural.graph.create');
assert.equal(typeof create,'function');
const linked=timecode(T,get);
const patch=(object,path,names)=>({...object,...Object.fromEntries(names.map(name=>[name,methods.get(path+'.'+name)]))});
const math=()=>({...P.graph.operations['fn.math'],specialize:methods.get('KIT.procedural.graph.operations.fn%2Emath.specialize')});
const graph={...patch(P.graph,'KIT.procedural.graph',['create','operationSchema','group']),
  operations:{...P.graph.operations,'fn.math':math()}};
const functions={...P.graphFunctions,operations:{...P.graphFunctions.operations,'fn.math':math()}};
kit={...original.KIT,procedural:{...P,graph,graphFunctions:functions,takeTime:linked,
  graphTypes:patch(P.graphTypes,'KIT.procedural.graphTypes',['validator','compatible','conversion','description'])}};
assert.notEqual(graph.operations['fn.math'],functions.operations['fn.math']);
function compare(run){
  const a=run(reference),b=run(create);
  assert.deepEqual(b,a);
  near(a,b,'runtime',0);
  return b;
}
function fails(run){
  assert.throws(()=>run(reference),e=>{
    assert.throws(()=>run(create),{name:e.name,message:e.message});
    return true;
  });
}
function describe(result,name){
  const stage=result.stage(name);
  if(stage.receipt){
    assert(stage.receipt.computeMs>=0);
    stage.receipt={...stage.receipt,computeMs:0};
  }
  return stage;
}
const number={type:'number',default:1};
const pure={inputs:{x:number},result:'number',nodes:{sum:{op:'fn.math',inputs:{a:{input:'x'},b:2}}},
  outputs:{result:{node:'sum'}}};
compare(make=>{
  const run=make(pure),first=run.evaluate({x:2},{trace:true}),second=run.evaluate({x:2},{trace:true});
  assert.equal(first.outputs.result,4);
  assert.equal(second.stage('sum').outputs,first.stage('sum').outputs);
  assert(Object.isFrozen(run)&&Object.isFrozen(run.spec.nodes));
  return [run.plan({bindings:true}),run.sockets('sum'),run.parameters(),describe(first,'sum'),describe(second,'sum'),
    first.preview('sum'),first.outputSource('result'),first.outputSource('missing')];
});
assert(calls.get('graph_add')>0,'stock function evaluation must execute the linked Ink operation');
compare(make=>{
  const group=(make===reference?P.graph:graph).group(pure);
  const groups={adder:group};
  const parent=make({inputs:{x:number},nodes:{child:{op:'adder',inputs:{x:{input:'x'}}}},
    outputs:{result:{node:'child',port:'result'}},result:'number'},{groups});
  const record=run=>[run.outputs,run.preview('child/sum'),run.inspectGroup('child').outputs,
    describe(run,'child'),describe(run,'child/sum')];
  const first=parent.evaluate({x:3},{trace:true}),cached=parent.evaluate({x:3},{trace:true});
  const changed=parent.evaluate({x:5},{trace:true});
  assert.equal(cached.stage('child/sum').status,'cached');
  assert.equal(first.preview('child/sum'),5);
  return [record(first),record(cached),record(changed),parent.plan({bindings:true})];
});
// A kernel registry can retain its original operation even though the bound
// table has a new implementation. Exercise the real graph constructor here.
const kernel='kernel.contact-exciter.v1',stock=P.graph.operations[kernel];
let opens=0;
graph.operations[kernel]={...stock,instantiate(){opens++;return stock.instantiate();}};
compare(make=>{
  const args=stock.example.project.nodes.example.inputs;
  const inputs=Object.fromEntries(Object.entries(args).map(([key,value])=>[key,{value}]));
  const kernelGraph=make({nodes:{solver:{op:kernel,inputs}},outputs:{state:{node:'solver',port:'checkpoint'}}});
  return kernelGraph.evaluate().outputs;
});
assert.equal(opens,1);
const override={inputs:{},outputs:{value:'number'},run:()=>({value:42})};
const overridden=create({nodes:{solver:{op:kernel}},outputs:{n:{node:'solver'}}},{operations:{[kernel]:override}});
assert.equal(overridden.evaluate().outputs.n,42);
assert.equal(opens,1);
const plus={inputs:{a:'number',b:number},outputs:{value:'number'},run:({a,b})=>({value:a+b})};
const operations={plus,clock:{...plus,time:true,run:({a,b},{time,seed})=>({value:a+b+time+(seed%1000)})},
  system:{...plus,system:true},local:{...plus,workerLocal:true}};
const source={inputs:{x:number},nodes:{a:{op:'plus',inputs:{a:{input:'x'}}},b:{op:'clock',inputs:{a:1}},
  c:{op:'plus',inputs:{a:{node:'a'},b:{node:'b'}}},d:{op:'plus',inputs:{a:{node:'b'}}},
  e:{op:'system',inputs:{a:{node:'d'}}},f:{op:'local',inputs:{a:{node:'c'}}},
  g:{op:'local',inputs:{a:{node:'d'}}}},outputs:{left:{node:'f'},right:{node:'g'},total:{node:'e'},input:{input:'x'}}};
for(const workersEnabled of [false,true])for(const failWave of [true,false]){
  const log=compare(make=>{
    const calls=[],run=make(source,{operations});
    const workers={enabled:workersEnabled,permits(config){calls.push(config.name);return config.name!=='e';},
      runWave(rows,complete){
        calls.push(rows.map(row=>row.config.name));
        if(failWave)throw Error('worker refused');
        for(const row of rows)complete(row);
      },cancel(){calls.push('cancel');}};
    const sequence={},history=[];
    for(const [x,time,seed,seq] of [[1,0,1,sequence],[1,0,1,sequence],[1,0,1,{}],[2,.5,-3,sequence],[3,.5,-3,sequence]]){
      const result=run.evaluate({x},{time,seed,workers,trace:true,sequence:seq});
      history.push([result.outputs,result.status,...Object.keys(source.nodes).map(name=>describe(result,name))]);
    }
    run.clear();
    const last=run.evaluate({x:1},{time:3,workers});
    return [run.readsSystem,run.plan(),history,last.outputs,last.status,calls];
  });
  if(workersEnabled)assert(log.at(-1).some(Array.isArray));
}
const frame=P.takeTime.create({fps:24}).at(2),inkFrame=linked.create({fps:24}).at(2);
compare(make=>{
  const run=make(source,{operations});
  return [frame,frame,make===reference?P.takeTime.create({fps:24}).at(2):inkFrame].map(take=>{
    const result=run.evaluate({x:2},{take,trace:true});
    return [result.outputs,describe(result,'b')];
  });
});
const animated={nodes:{sample:{op:'vector',inputs:{a:{mode:'vector',keys:[{time:0,value:[1,2]},{time:1,value:[2,1]}]}}}},
  outputs:{v:{node:'sample'},constant:{value:'tag'}}};
const vector={inputs:{a:'vec2'},outputs:{value:{type:'any',typeFrom:'a'}},run:({a})=>({value:a})};
compare(make=>{
  const run=make(animated,{operations:{vector}});
  return [run.plan({bindings:true}),...[0,0,.5,1].map(time=>describe(run.evaluate({},{time,trace:true}),'sample'))];
});
for(const bad of [null,{}, {...pure,result:'bad'},{...pure,nodes:{sum:{op:'missing'}}},
  {...pure,nodes:{sum:{op:'fn.math',inputs:{a:1}}}},
  {...pure,nodes:{sum:{op:'fn.math',inputs:{a:'bad',b:2}}}},
  {...pure,nodes:{sum:{op:'fn.math',inputs:{a:{node:'sum'},b:2}}}},
  {...pure,nodes:{sum:{op:'fn.math',inputs:{a:{input:'missing'},b:1}}}},
  {...pure,outputs:{result:{node:'sum',port:'typo'}}}])fails(make=>make(bad));
fails(make=>make(pure,{operations:{'fn.math':{...P.graph.operations['fn.math']}}}));
fails(make=>make(pure,{planOnly:true}).evaluate());
fails(make=>make(pure).evaluate({x:'bad'}));
fails(make=>make(pure).evaluate({},{seed:NaN}));
fails(make=>make(pure).evaluate({},{take:frame,time:42}));
fails(make=>make(pure).evaluate().stage('unknown'));
fails(make=>make(pure).evaluate().preview('unknown'));
fails(make=>make(pure).sockets('unknown'));
const job={inputs:{x:number},nodes:{work:{op:'job',inputs:{x:{input:'x'}}}},outputs:{value:{node:'work'}}};
compare(make=>{
  let count=0,clears=0;
  const operation={inputs:{x:'number'},outputs:{value:'number'},instantiate(){
    const run=({x})=>{count++;if(x<0)throw Error('bad x');return {value:x};};
    run.clear=()=>{clears++;};
    return run;
  }};
  const run=make(job,{operations:{job:operation}});
  const first=run.evaluate({x:1});
  assert.throws(()=>run.evaluate({x:-1},{materialDiagnostics:true}),e=>e.graphMaterialNode==='work');
  const next=run.evaluate({x:1});
  assert.equal(next.status.work,'cached');
  run.clear();
  return [first.outputs,next.status,run.evaluate().outputs,count,clears];
});
const asyncResults=[];
for(const make of [reference,create]){
  let release;
  const delayed={inputs:{x:'number'},outputs:{value:'number'},run:({x})=>Promise.resolve({value:x})};
  const run=make(job,{operations:{job:delayed}});
  assert.throws(()=>run.evaluate(),/asynchronous evaluation/);
  delayed.run.async=({x})=>new Promise(resolve=>{release=()=>resolve({value:x+1});});
  const pending=run.evaluateAsync({x:2},{trace:true,profile:true});
  assert.throws(()=>run.clear(),/Cannot clear/);
  assert.throws(()=>run.evaluate(),/already running/);
  await assert.rejects(run.evaluateAsync(),/already running/);
  release();
  const result=await pending;
  assert(result.timings.work>=0);
  const cached=await run.evaluateAsync({x:2});
  await assert.rejects(run.evaluateAsync({},{workers:{enabled:true}}),/serial schedule/);
  asyncResults.push([result.outputs,describe(result,'work'),cached.status]);
}
assert.deepEqual(...asyncResults);
// A parent must specialize before its first child and instantiate only once
// all dependencies are ready. Socket order can differ from declaration order.
const dag={nodes:{
  root:{op:'join',tag:'root',inputs:{b:{node:'right'},a:{node:'left'}}},
  right:{op:'join',tag:'right',inputs:{a:{node:'shared'},b:3}},
  left:{op:'join',tag:'left',inputs:{a:{node:'shared'},b:2}},
  shared:{op:'join',tag:'shared',inputs:{a:{value:4,node:'root'},b:1}},
  unused:{op:'join',tag:'unused',inputs:{a:1,b:2}}
},outputs:{value:{node:'root'}}};
function trace(make,doc){
  const events=[];
  const join={specialize({tag}){
    events.push('open '+tag);
    return {inputs:{a:'number',b:'number'},outputs:{value:'number'},instantiate(){
      events.push('close '+tag);
      return ({a,b})=>({value:a+b});
    }};
  }};
  try{
    const runtime=make(doc,{operations:{join}});
    return [events,runtime.evaluate().outputs];
  }catch(e){return [events,e.name,e.message];}
}
assert.deepEqual(compare(make=>trace(make,dag))[1],{value:15});
for(const ref of [{node:'root'},{node:'left'},{node:'missing'},{node:undefined},{input:'bad',node:'root'}]){
  const bad={...dag,nodes:{...dag.nodes,shared:{...dag.nodes.shared,inputs:{a:ref,b:1}}}};
  compare(make=>trace(make,bad));
}
fails(make=>make({...dag,nodes:{},outputs:{v:{node:'missing'}}}));
function chain(count){
  return {nodes:Object.fromEntries(Array.from({length:count},(_,i)=>['v'+i,
    {op:'step',inputs:{a:i+1<count?{node:'v'+(i+1)}:0}}])),outputs:{total:{node:'v0'}}};
}
const steps={operations:{step:{inputs:{a:'number'},outputs:{value:'number'},run:({a})=>({value:a+1})}}};
compare(make=>make(chain(80),steps).evaluate().outputs);
// Regression for deep graphs at the public node limit. The reference may
// exhaust the JS stack here, so check the exact result independently.
assert.equal(create(chain(2000),steps).evaluate().outputs.total,2000);
for(const name of ['graph_walk','graph_link','graph_pure','graph_configuration','graph_dispatch','graph_invalidate','graph_layout','graph_hash'])
  assert(calls.get(name)>0,name);
report();
