import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/signals.mjs';
import {installSignals} from '../web/portagents.mjs';

const {near,report}=suite('physical and picture signals'),K=original.KIT,W=K.world,api={};
installSignals({ink(key){assert.equal(key,'portagents_signals');return I;},
  original(key){assert.equal(key,'KIT');return K;},
  load(key){assert.equal(key,'KIT.procedural.mediaGraph.pcmReader');return K.procedural.mediaGraph.pcmReader;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');assert.equal(partial,key!=='pcm');
    assert(!api[group]?.[key]);(api[group]??={})[key]=fn;
  }});
function check(label,run){
  const expected=run(W),actual=run(api);
  assert.deepEqual(actual,expected,label);near(expected,actual,label,0);return actual;
}
function fail(run){try{run();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const signal={format:W.physicalSignals.format,version:1,kind:'displacement',quantity:{unit:'m'},sampleRate:8000,startSample:3,
  previous:.01,beforePrevious:.03,samples:Float64Array.from([.1,.25,.4,.3,.2,.1,0,-.1,-.2,-.3,-.4,.1])};
check('inspect',w=>{
  const {track,convert}=w.physicalSignals.inspect(signal);
  assert.equal(track,signal);assert.equal(w.physicalSignals.validate(signal),signal);
  return [convert(.5),convert(0)];
});
for(const changes of [{samples:[]},{samples:[null]},{startSample:-1},{kind:'other'},{quantity:{unit:'s'}},
  {samples:[NaN]},{sampleRate:1.5},{previous:undefined},{extra:true}])
  check('validate',w=>fail(()=>w.physicalSignals.validate({...signal,...changes})));
const base={version:1,start:2,end:5,info:{sampleRate:8000}},values={test:Float32Array.of(.25,.5,1)};
const wave={...base,format:W.waveNetworks.traceFormat,pressure:values,flow:values};
const modal={...base,format:W.resonantModes.traceFormat,pickups:values};
const coupled={...base,format:W.resonantModes.coupledTraceFormat,velocities:{body:values},pickups:{body:values}};
const sensor={...base,format:W.virtualSensors.reportFormat,kind:'wave',sampleRate:8000,readings:values,
  rig:{sensors:{test:{kind:'microphone',quantity:{unit:'Pa'}}}}};
for(const [trace,selection] of [[wave,{}],[wave,{channel:'flow'}],[modal,{metersPerUnit:.01}],
  [coupled,{channel:'velocity',body:'body',metersPerUnit:2}],[sensor,{}]])
  check('fromTrace',w=>{
    const value=w.physicalSignals.fromTrace(trace,{name:'test',previous:.2,beforePrevious:.1,...selection});
    assert.equal(value.samples===values.test,selection.metersPerUnit===undefined);
    return value;
  });
for(const [trace,selection] of [[wave,{channel:'bad'}],[wave,{name:'other'}],[modal,{}],[coupled,{metersPerUnit:1}],[null,{}]])
  check('bad trace',w=>fail(()=>w.physicalSignals.fromTrace(trace,{name:'test',...selection})));
const pcm={startSample:2,audio:{sampleRate:8000,channels:2,samples:Float64Array.of(.5,-.5,1,0,.3,-.1,.2,.4,.4,.9,-.2,.1)}};
check('pcm',w=>{const result=w.pictureSignals.pcm(pcm);assert.equal(result.audio,pcm.audio);return result;});
for(const samples of [[1,2],[1],[NaN,0],['0',0]])
  check('bad pcm',w=>fail(()=>w.pictureSignals.pcm({audio:{...pcm.audio,samples}})));
const controls={x:.3,y:-4},template={a:[1,null],b:{'c/d':3}};
const targets=[{control:'x',path:'/a/1'},{control:'y',path:['b','c/d']}];
check('bind',w=>w.pictureSignals.bind(template,controls,targets));
assert.equal(template.a[1],null);
for(const path of ['/a/1','/a/01','/a/3','/b/c~9d','/unknown/1','/constructor'])
  check('bad bind',w=>fail(()=>w.pictureSignals.bind(template,controls,[...targets,{control:'x',path}])));
const take=K.procedural.takeTime.create({fps:1000,sampleRate:8000});
const binding=source=>({source,input:[-.5,.5],output:[0,1],shape:'smoothstep',fallback:.25});
const bindings={};
for(const stat of ['mean','peak','rms','first','last','min','max']){
  bindings['a'+stat]=binding({kind:'audio',name:'music',stat});
  bindings['p'+stat]=binding({kind:'physical',name:'pickup',stat,window:'previous'});
}
bindings.mono=binding({kind:'audio',name:'music',channel:1,stat:'mean'});
bindings.trace=binding({kind:'trace',name:'readings',stat:'min'});
bindings.field=binding({kind:'world',field:'level',path:'/v'});
bindings.port=binding({kind:'world',signal:'meter/x'});
const trace={format:'ink-studio/sample-trace',version:1,sampleRate:8000,startSample:2,frames:3,
  channels:{measure:{samples:values.test,unit:'m'}}};
const sources={audio:{music:pcm},signals:{pickup:signal},traces:{readings:trace}};
check('prepare',w=>{
  const model=w.pictureSignals.prepare(bindings,sources),calls=[];
  const world={world:{tick:5,signals:{'meter/x':.2}},query:{field:()=>true,probe(...args){calls.push(args);return {status:'ok',value:{v:-.1}};}}};
  const results=[0,1,2,5].map(i=>model.sample(take.at(i),world));
  return {calls,results};
});
const source={signal:'pickup',pcmPerUnit:.25,pan:-.2};
const plan={format:W.physicalAudio.format,version:1,id:'speaker',sampleRate:8000,frames:28,
  sources:{direct:source,v:{...source,pickup:'velocity',pcmPerUnit:.00001,offsetSamples:1},
    a:{...source,pickup:'acceleration',pcmPerUnit:1e-9,pan:1}},
  paths:{echo:{source:'direct',gain:.5,delaySamples:2.25,pan:.7},blocked:{source:'v',acoustic:{audible:false}},
    reflection:{source:'a',delaySeconds:.0001,acoustic:{audible:true,gain:.75,delaySeconds:.0003}}},mix:{dry:.5,wet:.3}};
for(const sampleRate of [8000,4800,12000])for(const channels of [1,2])
  check('render',w=>{
    const result=w.physicalAudio.render({...plan,sampleRate,channels},{pickup:signal});
    assert.equal(result.value,result.mix);
    return result;
  });
check('block carry',w=>{
  const samples=Float64Array.from({length:2060},(_,i)=>.1*Math.sin(i*.1));
  const output=w.physicalAudio.render({...plan,frames:2060,sampleRate:7999},{pickup:{...signal,samples}});
  return [output.report,...['source','propagation','mix'].map(key=>output[key].samples.slice(4080))];
});
for(const change of [{sources:{}},{frames:0},{monitorGain:99999},{paths:{p:{source:'direct',delaySamples:-1}}}])
  check('bad render',w=>fail(()=>w.physicalAudio.render({...plan,...change},{pickup:signal})));
report();
