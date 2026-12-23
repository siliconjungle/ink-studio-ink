import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {suite} from './geometry-reference.mjs';
import {functions as portlens_headless} from '../build/portlens/headless.mjs';
import {functions as portlens_capture} from '../build/portlens/capture.mjs';
import {functions as portlens_path} from '../build/portlens/path.mjs';
import {installHeadless,installRenderer} from '../web/portlens.mjs';
const {near,report}=suite('Headless scene, assembly, boundary and audiovisual rendering');
const api={},source={studio,...studio.load()},load=p=>p.split('.').reduce((v,k)=>v[k],source);
installRenderer({load,original:load,ink:k=>({portlens_path,portlens_headless})[k],provide(path,fn){
  if(path==='studio.render') source.studio={...studio,render:fn};
}});
installHeadless({load,ink:k=>({portlens_capture,portlens_headless})[k],provide(path,fn,{partial}){
  assert(partial);assert.equal(typeof load(path),'function');api[path.slice(7)]=fn;
}});
function world(){return {count:1,pal:[0xff8040],cam:{dist:4},radius:2,look:{},fog:{c:0,max:0,start:1},
  data:Float32Array.from([0,0,0,1,.5,.5,.5,0x4080ff,0,0,0,0,0,0,0,1])};}
function compare(name,run) {near(run(studio[name]),run(api[name]),name,0);}
for(const channels of [undefined,['position'],['depth','objectPosition']]){
  compare('renderGraphScene',fn=>{
    const {frame,value,report}=fn(world(),{channels,options:{width:8,height:9,raw:true}});
    return [frame.rgb,value,report];
  });
}
for(const hasReveal of [false,true]) compare('renderAssemblyReview',fn=>{
  const editor={buildAssemblyReview:()=>({world:world(),time:0,review:{
    report:{items:[{kind:'light',revealThrough:true,key:'x',point:[0,0,0]}],preset:{revealOpacity:.6}},
    scoped:false,visible:()=>true,reveal:()=>true,hasReveal,studio:true}})};
  const {frame,report}=fn(editor,{}, {w:16,h:16});
  assert.equal(report.frame.locators.length,1);
  return [frame.rgb,report];
});
assert.deepEqual(portlens_capture.reveal([0,0,0],[255,255,255],[0],[1],[103,219,238],1),[0,171,235,246]);
compare('renderBoundaryShot',fn=>{
  const events=[],scene=world();
  const result=fn({width:8,height:9,count:2,settings:{},draw:(i,o,stage,passes)=>
    studio.render(scene,{...o,t:i/24,passes,raw:true}),output:(i,o)=>events.push([i,Object.getOwnPropertySymbols(o).length]),
    progress:(...args)=>events.push(args)});
  return [events,result];
});
for(const startSample of [0,1997,4020,9000]) compare('renderAudiovisualTake',fn=>{
  const graph={plan:()=>({inputs:{}}),run(){},clip({from,to,clock},{frameInputs}){
    const timeline=source.KIT.timeDomains.take(clock),frames=[];
    for(let frame=from;frame<to;frame++)frames.push({frame,...frameInputs(timeline.at(frame))});
    return {report:{frames},artifacts:[]};
  }};
  const samples=Float64Array.from({length:6000},(_,i)=>Math.sin(i/31));
  const audio={mix:{startSample,audio:{channels:2,sampleRate:48000,samples}}};
  const result=fn({from:1,to:3,picture:{output:'main'}},{graph,audio});
  assert.deepEqual(result.artifacts[0].bytes.subarray(0,4).toString(),'RIFF');
  return [result.report,Array.from(result.artifacts[0].bytes)];
});
for(const [name,args] of [
  ['renderBoundaryShot',[{width:8,height:8,count:1}]],
  ['renderGraphScene',[world(),{options:{width:2048,height:2048}}]],
  ['renderAssemblyReview',[{buildAssemblyReview:()=>({review:{}})},null,{w:12}]],
  ['renderAudiovisualTake',[{}]]]){
  assert.throws(()=>studio[name](...args),error=>{
    assert.throws(()=>api[name](...args),{name:error.name,message:error.message});return true;
  });
}
report();
