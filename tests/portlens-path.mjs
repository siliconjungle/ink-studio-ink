import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {suite} from './geometry-reference.mjs';
import {functions as portlens_path} from '../build/portlens/path.mjs';
import {functions as portlens_headless} from '../build/portlens/headless.mjs';
import {functions as portlens_project} from '../build/portlens/project.mjs';
import {functions as portlens_core} from '../build/portlens/core.mjs';
import {functions as portlens_scalar} from '../build/portlens/scalar.mjs';
import {functions as portlens_stages} from '../build/portlens/stages.mjs';
import {functions as portlens_targets} from '../build/portlens/targets.mjs';
import {overlay} from '../web/portlens-overlay.mjs';
import {installRenderer,installCamera,installStages} from '../web/portlens.mjs';
const {near,report}=suite('Path Ink sampling and headless frame options');
const api={},source={studio,...studio.load()},load=p=>p.split('.').reduce((v,k)=>v[k],source);
source.CameraLens={...source.CameraLens};
source.RenderStages={...source.RenderStages};
source.KIT={...source.KIT,cameraStaging:{...source.KIT.cameraStaging},renderContract:{...source.KIT.renderContract}};
const modules={portlens_core,portlens_scalar,portlens_stages,portlens_targets};
for(const install of [installCamera,installStages]) install({load,original:load,ink:k=>modules[k],provide(path,fn){
  const names=path.split('.'),key=names.pop();load(names.join('.'))[key]=fn;
}});
source.KIT.cameraStaging.overlay=overlay(portlens_project,source.KIT.frameComposite,source.KIT.cameraStaging.guideCommands);
installRenderer({load,original:load,ink:k=>({portlens_path,portlens_headless})[k],provide(path,fn,{partial}){
  assert(partial);assert.equal(typeof load(path),'function');api[path.slice(7)]=fn;
}});
function world(){
  const material={albedo:0},owner={mat:material};
  const sphere={bounds:{min:[-1,-1,-1],max:[1,1,1]},distance:(x,y,z)=>Math.hypot(x,y,z)-1,
    surface:()=>({owner,material})};
  return {count:1,pal:[0xff8040],cam:{dist:4},radius:2,look:{},fog:{c:0,max:0,start:1},
    referenceSdfs:[{rows:new Map([[owner,[[0,1,[0,0,0]]]]]),bind:accept=>accept(owner)?[sphere]:[]}],
    data:Float32Array.from([0,0,0,1,.5,.5,.5,0x4080ff,0,0,0,0,0,0,0,1])};
}
for(const seed of [1,0xffffffff,0]){
  const plan={width:8,height:9,samples:6,bounces:1,steps:64,seed,exposure:seed?1.2:.2};
  const options=seed?{}:{pathInk:{},camera:{ortho:true}};
  const expected=studio.renderPathInk(world(),options,plan);
  assert(expected.coverage.some(n=>n>0));
  near(expected,api.renderPathInk(world(),options,plan),'path',0);
}
for(const settings of [{},{captureCompatibility:true},{cameraGuides:true},{cameraGuides:true,captureCompatibility:true},
  {raw:true,t:.123,passes:['coverage','depth']},{strictContract:true}]){
  const run=fn=>{
    const frame=fn(world(),{w:16,h:16,...settings});
    return [frame.w,frame.h,frame.rgb,frame.passes,frame.compatibility,frame.cameraStaging];
  };
  near(run(studio.render),run(api.render),'frame',0);
}
function clocked(fn){
  const calls=[],timeDomains={read(key){calls.push(key);return {time:.5,sampleTime:.5};}};
  const frame=fn(world(),{w:8,h:8,timeDomains,raw:true});
  return [calls,frame.rgb];
}
near(clocked(studio.render),clocked(api.render),'clock reads',0);
for(const [name,args] of [['renderPathInk',[world(),{},{samples:5}]],['renderPathInk',[world(),{},{width:513}]],
  ['render',[world(),{curveMode:'invalid'}]],['render',[world(),{time:Infinity}]]]){
  assert.throws(()=>studio[name](...args),error=>{
    assert.throws(()=>api[name](...args),{name:error.name,message:error.message});return true;
  });
}
report();
