import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/raster.mjs';
import {functions as O} from '../build/portfield/ops.mjs';
import {functions as B} from '../build/portfield/budget.mjs';
import {functions as A} from '../build/portfield/atlas.mjs';
import {installRaster} from '../web/portfield-raster.mjs';

const {near,report}=suite('portfield-raster');
const lookup=path=>path.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const ports=new Map(),seen=new Set();
installRaster({ink:key=>({portfield_raster:I,portfield_ops:O,portfield_atlas:A,portfield_budget:B})[key],
  provide:(path,fn)=>ports.set(path.slice('KIT.procedural.raster.'.length),fn)});
function compare(key,...args){
  seen.add(key);
  const before=lookup('KIT.procedural.raster.'+key),after=ports.get(key);
  let value;
  try{value=before(...args);}catch(error){
    assert.throws(()=>after(...args),{name:error.name,message:error.message});return;
  }
  const actual=after(...args);
  assert.deepStrictEqual(actual,value,key);
  near(value,actual,key);
}
function both(key,p,...args){
  compare(key,...args);
  compare('operations.raster%2E'+key+'.run',p,{time:.25});
}
const size={width:3,height:2};
both('canvas',size,size);
const config={...size,color:[0,127.5,255]};
both('canvas',config,config);
const gate={...size,data:[0,1,15,128,255,320]};
both('channels',{planes:[gate,1,gate]},[gate,1,gate]);
for(const channels of [1,2,3,4])for(const Type of [Uint8Array,Float64Array]){
  const source={...size,channels,pivot:[1.25,1],data:Type.from({length:6*channels},(_,i)=>i%5?i*19.5-24:0)};
  both('rgba',{source},source);
  seen.add('rgbaReader');
  const reader=ports.get('rgbaReader')(source),ref=original.KIT.procedural.raster.rgbaReader(source);
  for(const i of [0,1,5,7]){
    const a=[],b=[];reader.read(i,a,2);ref.read(i,b,2);
    assert.deepEqual(a,b);assert.deepEqual(reader.alpha(i),ref.alpha(i));
  }
  const unary=(key,options)=>both(key,{source,options},source,options);
  for(const channel of ['luma','alpha','b',0,channels])unary('channel',{channel});
  for(const op of ['add','subtract','multiply','divide','difference','power','min','max','greater','less','equal','bad'])
    for(const b of [2,gate])both('math',{a:source,b,op},source,b,op);
  for(const options of [{},{invert:true,scale:128}])both('mask',{source,mask:gate,options},source,gate,options);
  for(const x of [0,1,-1])unary('crop',{x,y:0,width:2,height:1});
  for(const filter of ['nearest','bilinear'])for(const premultiply of [true,false])
    unary('resize',{width:5,height:4,filter,premultiply});
  for(const fill of ['repeat','stretch'])unary('nineSlice',{width:7,height:4,insets:[1,1,1,0],fill});
  for(const mode of ['normal','screen','overlay','multiply','hardLight','softLight','lighten','darken','add','subtract','difference','exclusion']){
    const options={opacity:.65,mode,mask:gate,tint:[.1,.6,1],x:-1};
    both('blend',{background:source,foreground:source,options},source,source,options);
  }
  for(const options of [{},{maskMode:'mean',amount:.6,channels:5,invert:true,keepTransparentRGB:true}])
    both('mix',{source,edited:gate,mask:source,options},source,gate,source,options);
  const layers=[{source,depth:gate,height:.4},{source:gate,x:1,opacity:.3,height:gate}];
  for(const ordering of ['stack','depth','height']){
    const options={softness:.75,bias:.02};
    compare('stack',{...size,layers,ordering,...options});
    compare('operations.raster%2E'+ordering+'.run',{...size,layers,options});
  }
  for(const budget of [false,{limit:1,rotate:true}]){
    both('spriteLayer',{...size,sprites:layers,options:{budget}},{...size,sprites:layers,time:.25,budget});
  }
  unary('spriteStack',{count:3,angle:.4,anchor:'last',endOpacity:.3});
  unary('spriteStack',{size:[5,4]});
}
for(const frame of [-5,0,1,22]){
  const sprites=Array.from({length:13},(_,i)=>({source:gate,y:i%5-1,priority:i%3,id:'id'+i}));
  const options={budget:{limit:3,rotate:true,holdFrames:2},frame};
  both('spriteLayer',{width:4,height:6,sprites,options},{width:4,height:6,sprites,...options});
}
compare('canvas',{width:0,height:1});
compare('resize',{width:1,height:1,pivot:[Number.MAX_VALUE,-Number.MAX_VALUE],data:[1]},{width:2,height:2});
compare('math',gate,0,'divide');
compare('math',gate,1000,'power');
for(const n of [1,2,3,6,12,17]){
  const sprites=Array.from({length:12},(_,i)=>({width:1+(i*7)%n,height:1+(i*3)%7}));
  compare('planPack',sprites,{maxWidth:n,padding:0});
}
compare('rgba',{...size,data:[0]});
for(const trim of [true,false]){
  const sprites=Array.from({length:9},(_,i)=>{
    const width=1+i%4,height=1+i%3;
    const data=Uint8Array.from({length:width*height*4},(_,j)=>j%8===3?0:(j*21)%256);
    const source={width,height,data};
    return {source,maps:i===3?{normal:source}:{}};
  });
  const options={trim,padding:1,extrude:1,maxWidth:13,maxHeight:30};
  compare('planPack',sprites,options);
  both('pack',{sprites,options},sprites,options);
  compare('planPack',sprites,{maxWidth:1});
  compare('pack',sprites,{maxHeight:1});
}
for(const index of [-1,0,1,2,1.5])compare('operations.raster%2Eselect.run',{sources:[gate,config],index});
const frame='operations.raster%2Eframe.instantiate';
seen.add(frame);
const left=lookup('KIT.procedural.raster.'+frame)(),right=ports.get(frame)();
const asset={width:1,height:1,layers:{a:{frames:[[0,1,2,0],[255,1,2,128]]},b:{opacity:.25,frames:[[129,58,52,250]]}},
  tags:{once:{start:0,end:2,loop:false}}};
for(const source of [asset,original.KIT.procedural.graph.raster(asset)]){
  for(const options of [{},{tag:'once',layers:['b','a']},{layers:[]}])for(const time of [-1,0,.1,.2,3]){
    const p={source,options};
    near(left(p,{time}),right(p,{time}));
  }
}
assert.throws(()=>right({source:asset,options:{tag:'missing'}},{time:0}),RangeError);
assert.equal(ports.size,36);
assert.deepEqual(seen,new Set(ports.keys()));
report();
