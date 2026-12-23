import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_relief} from '../build/portpixel/relief.mjs';
import {functions as portpixel_rows} from '../build/portpixel/rows.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {functions as D} from '../build/geometry/distance.mjs';
import {functions as M} from '../build/portcolor/masks.mjs';
import {distances} from '../web/geometry-distance.mjs';
import {masks} from '../web/portcolor-masks.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {functions as portpixel_vision} from '../build/portpixel/vision.mjs';
import {installBlocks} from '../web/portpixel-blocks.mjs';
import {functions as portpixel_blocks} from '../build/portpixel/blocks.mjs';
import {installVision} from '../web/portpixel-vision.mjs';
import {functions as portpixel_move} from '../build/portpixel/move.mjs';
import {installMove} from '../web/portpixel-move.mjs';
import {installRelief} from '../web/portpixel-relief.mjs';
const {near,report,random}=suite('pixel relief effects');
const R=raster(RI,RO),G=distances(D),A=masks(M,G.distanceTransform);
const lookup=path=>path.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const api={},seen=new Set();
const load=path=>{
  const [group,name]=path.split('.').slice(-2);
  return ({raster:R,geometry:G,materials:A})[group]?.[name]??lookup(path);
};
const studio={ink:k=>({portpixel_relief,portpixel_rows,portpixel_move,portpixel_vision,portpixel_blocks})[k],load,
  provide(path,fn){assert.equal(typeof lookup(path),'function');api[path]=fn;}};
const relief=installRelief(studio);
installBlocks(studio,relief);
installMove(studio,relief);
installVision(studio,relief);
function call(name,source,options){
  for(const [key,args] of [[name,[source,options]],['operations.fx%2E'+name+'.run',[{source,options,banks:options.banks},{seed:12,time:.7}]]]){
    const path='KIT.procedural.pixelEffects.'+key;
    let a;
    try{a=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(a,api[path](...args),key+JSON.stringify([source.channels,options.axis,options.key,options.order]),0);seen.add(key);
  }
}
for(const channels of [1,2,3,4]){
  const source={width:8,height:6,channels,pivot:[1,3],
    data:Uint8Array.from({length:48*channels},(_,i)=>i%7?random()*256:0)};
  for(const options of [{},{threshold:30,channel:0,invert:true},{threshold:500}]){
    call('outline',source,{...options,outer:1.5,inner:2,feather:.7,color:'#00112255',innerColor:'#abcdef88'});
    call('bevel',source,{...options,width:2.5,direction:[.3,-.4],strength:.7,shadow:'#10101033'});
    call('erode',source,{...options,radius:1.1});
    call('repair',source,{...options,radius:1.6});
    call('repair',source,{...options,method:'bridge',maxGap:3,color:'#fafa00'});
  }
  for(const axis of ['horizontal','vertical','diagonal','antidiagonal']){
    for(const key of ['hue','saturation','lightness','luma',0]){
      call('pixelSort',source,{axis,key});
      call('pixelSort',source,{axis,key,order:'desc',range:[5,215],mask:source,maskThreshold:53,minLength:3});
    }
  }
  call('pixelSort',source,{range:[9,2]});
  for(const pointMode of ['centroids','boundary','pixels','none']){
    call('analyze',source,{pointMode});
    call('analyze',source,{pointMode,paths:false,connectivity:8,minArea:2,stride:3});
    call('analyze',source,{pointMode,limit:1});
  }
  call('analyze',source,{stride:0});
  const banks={extra:{width:5,height:4,channels,data:Array.from({length:20*channels},()=>random()*300)}};
  const blocks=[{rect:[-4,-1,12,6],from:[-2,1]},{rect:[1,1,7,4],from:[-1,0],bank:'extra'},{rect:[2,2,5,4],from:[0,1]}];
  call('blockSubstitute',source,{blocks,banks});
  call('blockSubstitute',source,{blocks,banks,mask:source,maskChannel:0});
  call('blockSubstitute',source,{blocks});
  call('blockSubstitute',source,{blocks:[{rect:[9,9,5,2],bank:'extra'}],banks});
  call('blockSubstitute',source,{blocks:[{rect:[1,1,-1,2]}]});
  call('tvStatic',source,{seed:121,time:1.75});
  call('erode',source,{radius:0});
  call('repair',source,{radius:0});
  call('outline',source,{color:'bad'});
  call('bevel',source,{direction:[0,0]});
  call('repair',source,{maxGap:0});
}
const sample={width:109,height:156,channels:4,data:Uint8Array.from({length:109*156*4},()=>random()*256)};
call('repair',sample,{method:'bridge',maxGap:3});
call('blockSubstitute',sample,{blocks:Array(4000).fill({rect:[0,0,109,156]})});
function move(source,labels,transforms,options){
  for(const [name,args] of [['moveRegions',[source,labels,transforms,options]],
    ['operations.fx%2EmoveRegions.run',[{source,labels,transforms,options}]]]){
    const path='KIT.procedural.pixelEffects.'+name;
    let expected;
    try{expected=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(expected,api[path](...args),name,0);seen.add(name);
  }
}
for(const channels of [1,2,3,4]){
  const source={width:13,height:9,channels,pivot:[2,4],data:Uint8Array.from({length:117*channels},()=>random()*256)};
  const labels={width:13,height:9,channels:1,data:Float64Array.from({length:117},(_,i)=>[-1,4294967295,1,0,4,7][i%6])};
  move(source,labels);
  for(const filter of ['linear','nearest'])for(const keepUnlabeled of [true,false]){
    const transforms=[{id:-1,offset:[1,2],opacity:.3},{id:4294967295,scale:[-1,2],angle:Math.PI/2},
      {id:1,angle:.37,scale:.9,opacity:.7,pivot:[3,1],depth:2},{id:4,offset:[.5,-1.25],depth:-1},{id:7,opacity:0}];
    move(source,labels,transforms,{filter,keepUnlabeled});
  }
  move(source,labels,[{id:0,offset:[3,2]}],{background:-1});
  move(source,labels,[{id:1},{id:1}]);
  move(source,labels,[{id:3,scale:0}]);
  labels.data[0]=.5;
  move(source,labels);
}
assert.equal(seen.size,18);
report();
