import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/raster.mjs';
import {installRaster} from '../web/portlens.mjs';
const {near,report}=suite('Render graph rasters, registers and tracked windows');
const ref=original.KIT.renderGraph,api={};
installRaster({load:p=>p.split('.').reduce((o,k)=>o[k],original),ink:k=>{assert.equal(k,'portlens_raster');return I;},provide(path,fn,{partial}){
  const key=path.split('.').at(-1);
  assert.equal(partial,key==='scheduleTable'||key==='windowFrame');api[key]=fn;
}});
function compare(key,...args){near(ref[key](...args),api[key](...args),key,0);}
function invalid(key,...args){assert.throws(()=>ref[key](...args),e=>{
  assert.throws(()=>api[key](...args),{name:e.name,message:e.message});return true;
});}
const plane=data=>({width:3,height:1,data});
const sources={uv:plane([.1,.4,.5,-1,4,.1]),c:plane([.4,.6,.8]),v:plane([1,0,1]),empty:null};
for(const motion of [{name:'uv'},{name:'uv',confidence:'c',minConfidence:.5,valid:'v'},{name:'empty'}])
  compare('motionRaster',{motion},sources,3,1);
invalid('motionRaster',{motion:{name:'c'}},sources,3,1);
for(const a of [sources.uv,plane(new Float32Array([0,1,0,2,3,.4,-4,6,.8]))])
  compare('addressRaster',{addressSlot:'a'},{a},3,1);
invalid('addressRaster',{addressSlot:'uv'},sources,4,1);
for(const data of [[0,-1,1],[1,2,-1,3,0,4]])
  compare('indexedSchedule',{indices:'a'},{a:plane(data)},{paletteSize:2});
invalid('indexedSchedule',{indices:'a'},{a:plane([1,2,0])},{paletteSize:2});
const base=Uint8Array.from({length:12},(_,i)=>17*i);
const program=()=>[{row:0,offset:[-2,3]},{row:2,pixelScale:[3,4],palette:[[1,'#010203'],[2,'#55667788']]},{row:4,offset:[4,5]}];
for(const time of [-1.3,0,1.5,2])compare('scheduleTable',{program,base,paletteSize:3,
  groups:[{indices:[2,1,0],direction:-1,period:2,phase:.1}]},8,7,time);
compare('scheduleTable',{program:[],staticColors:base,paletteSize:3},7,4);
invalid('scheduleTable',{program:()=>[{row:-1}],paletteSize:0},7,4);
const camera={view:[1,0,0,0,0,1,0,0,0,0,1,0,0,0,-4,1],tangent:.4,aspect:1.6};
for(const linear of [true,false]) for(const at of [[2,4],[1,.7,0],[0,0,10],ctx=>ctx.project([0,0,0]),{ref:1}])
  compare('windowFrame',{source:'a',at,cues:[[0,'b'],[2,'c']],crop:{offset:[0,0],size:[3,2]},
    place:{at:[3,3],offset:[4,2],size:[2,3]},linear,ink:{leaderWidth:2}},
    {width:80,height:40,time:1,camera,resolve:()=>[.4,1,0]});
invalid('windowFrame',{at:[0,0,0],cues:[]},{camera:{}});
report();
