import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_stamp} from '../build/portpixel/stamp.mjs';
import {functions as portpixel_clock} from '../build/portpixel/clock.mjs';
import {functions as portpixel_grade} from '../build/portpixel/grade.mjs';
import {installPresets} from '../web/portpixel-presets.mjs';
import {functions as presets} from '../build/portpixel/presets.mjs';
import {installStamps} from '../web/portpixel-stamp.mjs';

const bound={};
installPresets({ink:()=>presets,provide:(path,fn)=>{bound[path]=fn;}});
const {near,report,random}=suite('pixel stamps');
const ref=original.KIT.pixelStamps,api={},seen=new Set();
installStamps({ink:name=>({portpixel_stamp,portpixel_clock,portpixel_grade})[name],
  load:path=>bound[path]??path.split('.').reduce((o,k)=>o[k],original),
  provide(path,fn,{partial}){
    const name=path.split('.').at(-1);
    assert.equal(typeof ref[name],'function');
    assert.equal(partial,['atlas','place','placements'].includes(name));
    api[name]=fn;
  }});
const times=[Infinity,NaN,-2,-1,-.01,0,.01,.1,.2,.3,.4,.5,.6,.7,.8,.9,1,1.1,1.2,1.3,2,10];
function sample(name,v){
  if(name==='layout')return times.flatMap(t=>[v(t,.25),v(t,t),v(.5,t)]);
  if(name==='prepare')return {...v,at:times.map(t=>v.at(t))};
  if(name==='atlas')return v.snapshot();
  if(name==='placements')return v.map(p=>sample('place',p));
  if(name==='place')return {...v,atlas:v.atlas.snapshot(),frame:times.map(t=>v.frame(t)),
    visibleAt:times.map(t=>v.visibleAt?.(t)),pixelOffset:times.map(t=>v.pixelOffset?.(t))};
  return v;
}
function call(name,...args){
  const run=f=>sample(name,f(...args));
  let a;
  try{a=run(ref[name]);}catch(e){assert.throws(()=>run(api[name]),{name:e.name,message:e.message});return;}
  near(a,run(api[name]),name,0);seen.add(name);
}
const rect={type:'rect',rect:[1,1,3,4]};
const path={type:'path',points:[[-1,0],[3,3],[5,0]],closed:true,weights:[.5,1,2]};
const polygon={type:'polygon',points:[[0,0],[0,4],[5,4]],stroke:'#000007',fill:'#00000388'};
const rows=['0.A9a','23..z','12345','.....'];
for(const shape of [rect,path,polygon,{...polygon,fill:false},{...path,weights:undefined}]){
  for(const falloff of [false,{from:[0,0],to:[4,4]},{type:'radial',center:[2,2],radii:[0,2]}]){
    call('paint',5,4,{rows,strokes:[{shape:{...shape,falloff},slot:23},{shape:rect,slot:null}]});
    call('paint',5,4,{rows,strokes:[{shape:{...shape,falloff},slot:0}]});
  }
}
for(const shape of [{...path,weights:[1]}, {...rect,rect:[0,1,1,0]}, {...polygon,points:[]},{type:'line'},null])
  call('paint',1,1,{strokes:[{shape,slot:0}]});
for(const options of [{},{slots:[0]},{rows:['?']},{slots:[null],rows:['0']},{strokes:false}])call('paint',1,1,options);
for(const options of [{},{wrap:true,size:[.25,2]},{size:[-1,1]},{origin:'top-left'}])call('layout',{width:3,height:4,...options});
const art={width:2,height:1,guides:[{kind:'pivot',id:'base',at:[0,0]}],
  frames:[{id:'a',rows:['01'],alpha:[0,33],duration:.1},{id:'b',slots:[1,null],duration:.2},{id:'c',rows:['23'],duration:.3}],
  palette:[[.25,1.3,-1],'#04ab12',0,1]};
const opts={scenePalette:[0x123,0xff0022],pivotGuide:true,emissionSlots:[1,3],keepSwatches:true};
for(const direction of ['forward','reverse','ping-pong','ping-pong-reverse']){
  for(const repeat of [undefined,1,2,3]){
    const spec={...art,tags:[{id:'walk',direction,start:'a',end:'c',repeat}]};
    call('prepare',spec,{tag:'walk'});
    call('place',spec,{...opts,at:[0,0,0],tag:'walk'});
  }
}
for(const spec of [art,{...art,phase:-.1,playback:'once'},{width:1,height:1,rows:['1']}]){
  call('prepare',spec);
  for(const time of times)call('image',spec,{...opts,time,preserveHidden:time===0});
  call('atlas',spec,{scenePalette:opts.scenePalette});
}
call('atlas',art,opts);
for(const cue of [undefined,{start:.2},{start:-1,period:1},{period:.1}])
  call('place',art,{...opts,at:[1,2,3],cue,nativePixels:true,offsets:[[.1,-2,3],[.5,10,6],[1,0,0]]});
call('placements',[{stamp:art,at:[1,2,3]},{stamp:art,at:[0,0,0]}],opts);
call('placements',[{}]);
call('placements',[{preset:'bubble',at:[0,1,0],variant:'small'}]);
call('image',{width:1,height:1,palette:['sky'],rows:['0']},{scenePalette:[0x123456],paletteRoles:{sky:[0]}});
for(const item of bound['KIT.pixelStamps.catalog']().clips){
  const spec=bound['KIT.pixelStamps.clip'](item.id);
  call('prepare',spec);
  call('image',spec,{time:item.duration*.7});
}
for(let i=0;i<32;i++){
  const point=()=>[random()*12-2,random()*12-2];
  call('paint',8,8,{strokes:[
    {slot:0xfffffd,shape:{type:'path',points:[point(),point(),point()],width:random()*4+.25}},
    {slot:11,shape:{type:'polygon',points:[point(),point(),point()],stroke:'#000002'}},
    {slot:null,shape:{type:'rect',rect:[...point(),random()*5+.1,random()*5+.1]}}
  ]});
}
call('atlas',art,{pivotGuide:'missing'});
call('image',art,{time:.45});
call('prepare',art,{tag:'bad'});
for(const change of [{frames:[]},{frames:[{alpha:[]}]},{palette:[]},{guides:null},{phase:Infinity}])call('prepare',{...art,...change});
assert.deepEqual([...seen].sort(),Object.keys(api).sort());
report();
