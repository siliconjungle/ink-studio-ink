import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_select} from '../build/portpixel/select.mjs';
import {functions as portpixel_paint} from '../build/portpixel/paint.mjs';
import {installSelections} from '../web/portpixel-select.mjs';
import {installPaint} from '../web/portpixel-paint.mjs';
const {near,report,random}=suite('pixel selections');
const api={},ref=original.KIT.pixelSelections,paint={},seen=new Set();
const ink=k=>({portpixel_select,portpixel_paint})[k];
installPaint({ink,original:()=>original.KIT.pixelPaintTools,provide:(p,f)=>paint[p]=f});
installSelections({ink,load:p=>paint[p],provide(path,fn,{partial}){
  const name=path.split('.').at(-1);
  assert.equal(partial,name==='mask');assert.equal(typeof ref[name],'function');api[name]=fn;
}});
function check(name,run){
  let a;
  try{a=run(ref[name]);}catch(e){assert.throws(()=>run(api[name]),{name:e.name,message:e.message});return;}
  const b=run(api[name]);near(a,b,name,0);seen.add(name);return b;
}
const call=(name,...args)=>check(name,f=>f(...args));
for(const [w,h] of [[1,1],[9,7],[33,2],[17,13],[11,8]]){
  const points=[[0,0],[w-1,h-1],[0,h-1],[w-1,0]];
  for(const point of [...points,[w,h],[-1,0],null])call('contains',w,h,point);
  for(const list of [points,[[0,0]],[],[null],[[0,0],[0,0]]])call('fromPixels',w,h,list);
  const a=Uint8Array.from({length:w*h},()=>random()<.4?255:0),b=Uint8Array.from(a,()=>random()<.5?1:0);
  call('pixels',w,a);
  for(const type of ['combine','subtract','intersect','bad'])call('combine',type,a,b);
  for(const type of ['invert','shrink','grow','outline']){
    if(type==='outline')for(const side of ['inside','outside','both'])call('modify',w,h,a,{type,side,amount:2});
    else call('modify',w,h,a,{type});
  }
  const ellipse={type:'ellipse',rect:[0,0,w,h]},polygon={type:'polygon',points};
  for(const query of [ellipse,{...ellipse,type:'rectangle'},polygon,{type:'lasso',points:[[0,0]]},
    {type:'cluster',at:[0,0],source:ellipse,connectivity:8},{type:'recall',id:'dot'},
    {type:'combine',base:ellipse,with:{type:'invert',source:polygon}},
    {type:'wand',at:[0,0],tolerance:4},{type:'wand',at:[0,0],connected:false},
    {type:'swatch',id:'a'},{type:'custom'},{type:'depth',range:[4,1]}]){
    check('mask',f=>{
      const calls=[];
      const result=f(w,h,query,p=>{calls.push(p);return a[p]?0x102030f0:0;},()=>[[0,0]],()=>p=>b[p],
        q=>q.type==='custom'?a:undefined);
      return {result,calls};
    });
  }
}
for(const query of [{at:[0,0]},{at:[1,0]},{id:'a'},{id:'missing'}])check('swatch',f=>{
  const slots=[0,null,-2,0,1],match=f(5,query,slots,[255,0,255,0,255],['a','b']);
  const first=slots.map((_,i)=>match(i));slots[1]=0;slots[2]=0;return [first,slots.map((_,i)=>match(i))];
});
call('modify',1,1,new Uint8Array(2),{type:'grow'});
call('fromPixels',513,1,[[512,0]],true);
assert.equal(seen.size,7);
report();
