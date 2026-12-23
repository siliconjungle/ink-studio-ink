import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {original,suite} from './geometry-reference.mjs';
import {functions as capture} from '../build/portlens/capture.mjs';
import {installCaptures} from '../web/portlens.mjs';
const {near,report}=suite('Studio camera atlas and light groups');
const api={},load=p=>p==='studio.render'?studio.render:p.split('.').reduce((v,k)=>v[k],original);
installCaptures({ink:key=>{assert.equal(key,'portlens_capture');return capture;},load,provide(path,fn,{partial}){
  const name=path.slice(7);assert(partial);assert.equal(typeof studio[name],'function');api[name]=fn;
}});
const world={count:1,pal:[0xff8040],cam:{dist:4},radius:2,look:{},fog:{c:0,max:0,start:1},
  data:Float32Array.from([0,0,0,1,.5,.5,.5,0x4080ff,0,0,0,0,0,0,0,1])};
const source=({time,tile})=>{
  const {width,height}=tile,n=width*height;
  return original.KIT.renderOutputs.create({width,height,data:new Uint8Array(n*4).fill(120+time*10),
    depth:new Float32Array(n).fill(2),ids:new Uint16Array(n).fill(1),uv:new Float32Array(n*2),owners:[null,{id:'box'}]});
};
const settings={width:12,height:4,maxViewsPerFrame:1,views:[
  {id:'a',rect:[0,0,4,4],source,fps:10},{id:'b',rect:[4,0,4,4],source,fps:4},
  {id:'c',rect:[8,0,4,4],source,fps:1}]};
function sample(make,options){
  const a=make(options),events=[];
  for(const time of [0,0,.01,.02,.11,.12,.15,.3,1,.1]){
    events.push(a.capture(world,{time}),a.read(),a.lastCapture('a'),a.outputs('a')?.data,a.pick('b',.6,.4));
  }
  const read=a.read('a');read.rgba.fill(17);
  events.push(a.layer('a').source(),a.read('a'));
  a.reset();events.push(a.read(),a.lastCapture('a'));a.dispose();a.dispose();
  assert.throws(()=>a.read(),/disposed/);
  return events;
}
near(sample(studio.createCameraAtlas,settings),sample(api.createCameraAtlas,settings),'atlas',0);
const real={width:8,height:8,views:[{id:'a',rect:[0,0,8,8],frame:{camera:{projection:'orthographic'},raw:true}}]};
function draw(make){
  const a=make(real);a.capture(world,{time:.1});return a.read();
}
near(draw(studio.createCameraAtlas),draw(api.createCameraAtlas),'headless',0);
assert.throws(()=>api.createCameraAtlas(real).capture(world,{frame:{cameraSnapshot:{}}}),/orbit camera/);
assert.throws(()=>api.createCameraAtlas({...settings,views:[{id:'a',rect:[0,0,4,4],source:()=>({})}]}).capture(world),/shared render outputs/);
const groups=[{id:'main',lights:['area:key']},{id:'fill',lights:['area:other']}];
const areaLights=['key','other'].map((id,i)=>({id,at:[i,0,2],normal:[0,0,-1],size:[1,1],intensity:.75}));
const input={...world,areaLights},opts={groups,view:{w:8,h:8,px:1,transparent:false}};
const a=studio.captureLightGroups(input,opts),b=api.captureLightGroups(input,opts);
near(a,b,'plates',0);
assert.throws(()=>api.captureLightGroups(world,opts),/configured light/);
assert.throws(()=>api.captureLightGroups(world,{groups:[]}),/named light groups/);
report();
