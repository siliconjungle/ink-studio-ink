import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/canvas.mjs';
import {installCanvas} from '../web/portpixel-canvas.mjs';
const {near,report,random}=suite('pixel canvas');
const ref=original.KIT.pixelCanvasTransforms,api={},seen=new Set();
installCanvas({ink:key=>{assert.equal(key,'portpixel_canvas');return I;},provide(path,fn){
  const key=path.split('.').at(-1);assert.equal(typeof ref[key],'function');api[key]=fn;
}});
function compare(key,run){
  let a;
  try{a=run(ref[key]);}catch(e){assert.throws(()=>run(api[key]),{name:e.name,message:e.message});return;}
  const b=run(api[key]);near(a,b,key,0);seen.add(key);return b;
}
const call=(key,...args)=>compare(key,fn=>fn(...args));
compare('extent',f=>{const b=f(10,8),empty=b.rect();b.include(4,3);b.include(6,1);return [empty,b.rect()];});
const trim=ref.extent(7,4);trim.include(2,3);trim.include(1,1);
for(const op of [{type:'trim'},{type:'pad',margins:[1,2,3,0]},{type:'resize',size:[7,4]},
  {type:'crop',rect:[1,2,6,1]},{type:'resize',size:[4,7],anchor:'center'},{type:'resize',size:[10,1],anchor:'bottom-right'},
  {type:'resample',size:[12,5]},{type:'resample',size:[4,3],filter:'area'},{type:'resample',size:[1,1],filter:'area'}]){
  const m=call('plan',7,4,op,trim);
  const slots=Array.from({length:28},(_,i)=>[0,1,2,null,-2,-1][i%6]);
  const alpha=Uint8Array.from(slots,()=>random()*256);
  call('raster',m,slots);call('raster',{...m,protectedSamples:new Set([0,3])},slots,alpha);
  call('region',m,[[0,0],[1,1],[1,1],[3,2],[6,3]]);
  call('coordinate',m,.25,0);
  call('guides',m,[{kind:'axis',axis:'y',at:1},{kind:'grid',at:[0,1],step:[1,2]},{kind:'pivot',at:[1,2]}]);
  const reg=call('preserve',m);
  call('registered',reg);call('preserve',m,{size:[7,4],offset:[.2,.1],scale:[2,3]});
  for(const point of [[0,0],[1,1],[-1,3],[15,9]]){call('sourcePoint',m.size,point,reg);call('uv',m.size,point,reg);}
}
for(const slots of [[1,2,2,0],[-2,-2,1,2],[1,0,0,1],[2,1,null,null]]){
  const m=call('plan',2,2,{type:'resample',size:[1,1],filter:'area'});
  call('raster',m,slots,[0,0,0,0]);call('raster',m,slots);
}
for(const op of [{},{type:'pad',margins:[0,2,0,519]},{type:'resize',size:[1,1],anchor:'bad'},{type:'trim'},
  {type:'crop',rect:[0,0,5,5]},{type:'resample',size:[1,1],filter:'bad'}])call('plan',3,3,op);
call('registered',null);call('registered',{size:[3,2],scale:[0,1],offset:[0,0]});
call('guides',{},null);
assert.equal(seen.size,10);report();
