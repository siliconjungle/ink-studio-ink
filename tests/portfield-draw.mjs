import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as Font} from '../build/portfield/text.mjs';
import {functions as Technical} from '../build/portfield/technical.mjs';
import {functions as T} from '../build/portfield/track.mjs';
import {functions as I} from '../build/portfield/draw.mjs';
import {functions as O} from '../build/portfield/ops.mjs';
import {functions as R} from '../build/portfield/raster.mjs';
import {installDraw} from '../web/portfield-draw.mjs';
import {raster} from '../web/portfield-raster.mjs';

const {near,report}=suite('portfield-draw');
const lookup=path=>path.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const ports={},ref=original.KIT.procedural.drawing2d;
installDraw({ink:key=>key==="portfield_technical"?Technical:key==="portfield_track"?T:key==="portfield_text"?Font:I,provide(path,fn){
  assert.equal(typeof lookup(path),'function');
  ports[decodeURIComponent(path.slice('KIT.procedural.drawing2d.'.length))]=fn;
}},raster(R,O));
const region=x=>({id:1,center:[x,2],bounds:{x:x-2,y:0,width:4,height:4},
  contours:[{closed:true,points:[[x-2,0],[x+2,0],[x+2,4],[x-2,4]]}]});
const observations=[0,1,2,3,4].map(time=>({time,regions:time===2?[]:[region(time*3)]}));
const bindings=[{id:'a',track:1,offset:[1,-2],commands:[{type:'rect',translate:[3,1]}],masks:[{type:'path'}],
  smoothing:.4,hold:.5,lag:.25},{id:'b',track:1,boundsAnchor:[.75,.25]},{id:'c',track:1,silhouetteDirection:[1,.3]}];
const a=ref.trackedAnchors(observations,bindings),b=ports.trackedAnchors(observations,bindings);
const left=ref.operations['draw.trackedAnchors'].instantiate(),right=ports['operations.draw.trackedAnchors.instantiate']();
for(const time of [-1,0,.5,1.5,2.35,2.75,3,4,1]){
  const p={observations,bindings,options:{}};
  near(a.sample(time),b.sample(time));
  near(left(p,{time}),right(p,{time}));
  p.options.time=.8;
  near(left(p,{time}),right(p,{time}));
  if(time===3){left.clear();right.clear();}
}
for(const frames of [[],[{time:0,regions:[]}],[
  {time:-1,regions:[]},{time:0,regions:[region(3)]},
  {time:.5,regions:[{id:1,center:[0,0],confidence:.1}]},{time:1,regions:[region(4)]}
]]){
  const settings=bindings.map(binding=>({...binding,minConfidence:.5,hold:.5}));
  const actual=ports.trackedAnchors(frames,settings),expected=ref.trackedAnchors(frames,settings);
  for(const t of [-2,0,.25,.4999999999,.5,.75,.9999999999,1,1.25,2])
    near(expected.sample(t),actual.sample(t));
}
assert.throws(()=>b.sample(NaN),RangeError);
assert.equal(b.sample(2.35).anchors[0].status,'held');
assert.equal(b.sample(2.75).anchors[0].status,'hidden');
assert.throws(()=>ports.trackedAnchors([],bindings.concat(bindings)),RangeError);
const seen=new Set(['trackedAnchors','operations.draw.trackedAnchors.instantiate']);
function compare(name,fn,after,args){
  seen.add(name);
  let expected;
  try{expected=fn(...args);}catch(e){
    assert.throws(()=>after(...args),{message:e.message,name:e.name});
    return;
  }
  const actual=after(...args);
  assert.deepStrictEqual(actual,expected,name);
  near(expected,actual,name);
}
function both(key,op,p,...args){
  compare(key,ref[key],ports[key],args);
  const name='operations.'+op+'.run';
  compare(name,ref.operations[op].run,ports[name],[p]);
}
for(const d of ['M1 2 l3 4 1 2 h5 v-2Z','m1,1 Q2 3 4 5 c1 2 3 4 5 6','M2 1 A5 3 20 1 0 4 6',
  'M1 2 a0 1 0 1 1 3 4','M1 2z','bad','M0 0 L1 1 M2 2 L4 4','M1 1 A2 3 0 0 1 1 1']){
  const options={steps:5};
  both('path','draw.path',{d,options},d,options);
}
for(const source of [[[0,0],[1,2],[2,3]],{closed:true,points:[[0,0],[3,4],[1,5]]},[[0,0],[0,0],[2,2]]]){
  const options={width:[1,2,0],stroke:'#abcdef',strokeWidth:2};
  both('ribbon','draw.ribbon',{source,options},source,options);
}
for(const options of [{},{align:'center',columns:3,tracking:1,leading:2,customGlyphs:{A:['##']},kerning:{AB:-2}},{scale:0}]){
  const text='ABCD\r\nA';
  both('text','draw.text',{text,options},text,options);
}
for(const text of ['','Á⠈╩█π🪄','A\nB\n']){
  const options={align:'right',scale:2,columns:4};
  both('text','draw.text',{text,options},text,options);
}
for(const edges of ['smooth','hard']){
  const commands=[{type:'ellipse',rect:[1,1,6,5],translate:[1,1],fill:'#ff004488'},
    {type:'rect',rect:[2,3,8,7],radius:2,stroke:'#ffffff',width:1},
    {type:'rect',rect:[1,1,4,5],color:'#203040'},
    {type:'ribbon',points:[[0,2],[6,4],[8,2]]},
    {type:'path',d:'M1 1 Q5 2 8 8',color:'#0080ff',width:1},
    {type:'text',text:'A',at:[2,1]}];
  const faded=[
    {type:'rect',rect:[-1.5,.3,9.6,8.8],color:'#fa129ab0',falloff:{from:[0,0],to:[10,8]}},
    {type:'polygon',rings:[[[0,1],[10,1],[10,11],[0,11]],[[2,2],[7,2],[7,6],[2,6]]],
      fill:'#f87053',stroke:'#002266',width:.6,fillFalloff:{type:'radial',center:[4,4],radii:[1,6]}},
    {type:'path',points:[[0,3],[7,5],[4,2]],closed:true,weights:[.5,0,2],translate:[-1,.5]},
    {type:'ellipse',rect:[-2.4,-.2,5,6],fill:false,stroke:'#045483',width:2}
  ];
  const technical=[{type:'arrow',from:[0,0],to:[9,7]},
    {type:'grid',origin:[1,1],step:[1,2],counts:[5,3],majorEvery:2,majorColor:'#662255'},
    {type:'rayFan',origin:[6,4],angles:[0,Math.PI],radii:[1,4],count:7,color:'#4680ff'},
    {type:'registrationGrid',origin:[0,0],guides:[{axis:'u',index:4,span:[1,12],dash:[2,.5]}],
      crosses:[{at:[3,7],size:4}],omit:[[4,2,1,6]],markColor:'#004455'}];
  for(const list of [commands,faded,technical,[{type:'rect',rect:[0,0,0,2]}]]){
    const p={width:14,height:12,commands:list,edges};
    if([commands,faded,technical].includes(list))assert.ok(ports.render(p).data.some(Boolean));
    both('render','draw.render',p,p);
  }
}
const layout={width:31,height:21,boxes:[{id:'parent',padding:'10%'},{id:'child',parent:'parent',size:['50%',7],pivot:[.5,0],anchor:[.5,0]}]};
both('boxes','layout.boxes',layout,layout);
const source={width:4,height:3,data:[255,255,0,1,0,0,255,0,255,0,0,0],pivot:[1,1]};
for(const fit of ['contain','cover','stretch','none'])for(const clip of [true,false]){
  const box=[-1,2,2,6],options={fit,clip,align:[.25,.5],filter:'bilinear'};
  both('place','layout.place',{source,box,options},source,box,options);
}
for(const connectivity of [4,8]){
  const fill={seed:[1,0],connectivity,tolerance:2,color:'#ff002288'};
  both('floodFill','raster.floodFill',{source,options:fill},source,fill);
  for(const invert of [true,false]){
    const options={connectivity,threshold:50,minArea:2,invert};
    both('components','raster.components',{source,options},source,options);
    const {value,labels}=ref.components(source,options);
    for(const component of value)both('extract','raster.extractComponent',{source,labels,component},source,labels,component);
  }
}
assert.equal(Object.keys(ports).length,20);
assert.deepEqual(seen,new Set(Object.keys(ports)));
report();
