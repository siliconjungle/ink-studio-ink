import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portgraph/core.mjs';
import {functions as outputs} from '../build/portgraph/outputs.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {functions as grid} from '../build/portfield/grid.mjs';
import {installCore,literal} from '../web/portgraph.mjs';
import {installOutputs} from '../web/portgraph-outputs.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {installConversions} from '../web/portfield-conversions.mjs';
const {near,report}=suite('portfield-conversions');
const ref=original.KIT.procedural.conversions,linked=new Map(),api={},ops={};
const get=path=>path.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const clock=timecode(T,get);
const load=path=>linked.get(path)??(path.startsWith('KIT.procedural.takeTime.')?clock[path.split('.').at(-1)]:get(path));
const bridge={load,original:get,ink:key=>({portgraph_core:core,portgraph_outputs:outputs,portfield_grid:grid})[key],
  provide:(path,fn)=>linked.set(path,fn)};
installCore(bridge);installOutputs(bridge,literal);
installConversions({...bridge,provide(path,fn){
  assert.equal(typeof get(path),'function');
  if(path.endsWith('.run'))ops[decodeURIComponent(path.split('.').at(-2))]=fn;
  else api[path.split('.').at(-1)]=fn;
}});
function compare(key,...args){
  function check(before,after,params){
    let expected;
    try{expected=before(...params);}catch(e){assert.throws(()=>after(...params),{name:e.name,message:e.message});return;}
    const actual=after(...params);near(expected,actual,key);return actual;
  }
  const op='coord.'+key;
  if(ops[op])check(ref.operations[op].run,ops[op],[key==='renderGrid'?{report:args[0]}:{camera:args[0],...args[1],radius:args[2]}]);
  return check(ref[key],api[key],args);
}
const size={width:64,height:48};
assert.ok(compare('cameraGrid',{},size));
compare('cameraGrid',{},size,-1);compare('cameraGrid',{},{});compare('renderGrid',{});
for(const ortho of [true,false]){
  const frame={ortho,dist:3,tangent:.5,clipNear:.1,clipFar:10,view:Float64Array.of(1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)};
  const g=compare('fromCameraFrame',frame,64,48);
  compare('fromCameraFrame',{...frame,tangent:0},1,1);
  compare('renderGrid',{...size,camera:g});compare('renderGrid',{...size,camera:frame});
  for(const point of [[0,0,-1],[1,2,-20],[0,0,0],[-1,2]]){
    const projected=compare('project',point,g);
    if(projected)compare('unproject',projected.value,projected.depth,g);
  }
  compare('unproject',[1,2],0,g);
}
for(const key of ['pixelToUV','uvToPixel']){
  compare(key,[1,2],size);compare(key,[-1,2],size);compare(key,null,size);compare(key,[0,0],{});
}
for(const key of ['toRGB8','fromRGB8','toDisplay','toLinear'])
  for(const input of [[0,.1,.9,.2],[1,0,1],[1,-2,3],[11,51,255,100],null])compare(key,input,'error');
for(const channels of [3,4]){
  const source={width:2,height:3,pivot:[.5,1],channels,data:Uint8Array.from({length:6*channels},(_,i)=>i*9)};
  const result=compare('rasterToLinear',source);
  compare('rasterToDisplay',result);compare('rasterToLinear',result);compare('rasterToDisplay',source);
}
for(const fps of [24,{numerator:30000,denominator:1001},0]){
  for(const frame of [-120,0,37,3.2]){
    const seconds=compare('toSeconds',frame,fps);
    for(const mode of ['exact','nearest','floor','ceil','bad'])compare('toFrames',seconds??.24,fps,mode);
  }
}
assert.equal(Object.keys(api).length,15);assert.equal(Object.keys(ops).length,2);
report();
