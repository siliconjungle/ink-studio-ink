import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_paint} from '../build/portpixel/paint.mjs';
import {functions as portpixel_brush} from '../build/portpixel/brush.mjs';
import {functions as portpixel_brushplan} from '../build/portpixel/brushplan.mjs';
import {functions as portpixel_swatch} from '../build/portpixel/swatch.mjs';
import {installBrushes} from '../web/portpixel-brush.mjs';
import {installPaint} from '../web/portpixel-paint.mjs';
const {near,report}=suite('pixel brushes');
const api={},paint={},ref=original.KIT.pixelBrushes,seen=new Set();
const ink=k=>({portpixel_brush,portpixel_brushplan,portpixel_swatch,portpixel_paint})[k];
installPaint({ink,original:()=>original.KIT.pixelPaintTools,provide:(p,f)=>paint[p]=f});
installBrushes({ink,load:p=>paint[p],provide(p,f,{partial=false}={}){
  const name=p.split('.').at(-1);
  assert.equal(typeof ref[name],'function');
  assert.equal(partial,false);
  api[name]=f;
}});
function check(name,run){
  let a;
  try{a=run(ref[name]);}catch(e){assert.throws(()=>run(api[name]),{name:e.name,message:e.message});return;}
  const b=run(api[name]);near(a,b,name,0);seen.add(name);return b;
}
const call=(name,...args)=>check(name,f=>f(...args));
const read=(x,y)=>x===y?null:x%2?{id:'blue',color:'#AaBBee'}:{color:'#fF2233'};
const source={width:5,height:4,read,rect:[1,0,4,3]};
const base=call('capture',source);
call('capture',{...source,rect:undefined,pixels:[[1,0],[2,1],[3,3]]});
call('capture',{...source,rect:undefined,pixels:[[1,0],[1,0]]});
call('capture',{...source,read:()=>null});
call('validate',base);call('validate',{...base,slots:[]});
for(const angle of [0,30,45,60,90,135,-90,270,360,180.5,72.5]){
  const brush={...base,settings:{...base.settings,angle,size:[7,5]}};
  const tip=call('footprint',brush);
  check('retained',f=>{
    const {slotAt,...r}=f(brush);
    return {...r,samples:Array.from({length:120},(_,i)=>slotAt(i%12-6,Math.floor(i/12)-5))};
  });
  check('stroke',f=>{
    const out=[];f(6,5,tip,[[0,0],[5,3],[2,4]],(...args)=>out.push(args));return out;
  });
}
const samples=[[.5,.5,.2,0],[4,4,.9,4],[3,2,.6,4],[1,3,.2,50],[4.25,1,1,70]]
  .map(([x,y,pressure,time])=>({at:[x,y],pressure,time}));
for(const grid of [undefined,paint['KIT.pixelPaintTools.drawingGrid'](6,5,{wrapX:true,mirrorY:2})]){
  for(const dynamics of [{},{stabilization:10,pressure:[0,2],velocity:{speed:180,size:[1,.25]}}]){
    const brush={...base,settings:{...base.settings,dynamics,angle:-20}};
    for(const name of ['dynamicStroke','beginDynamicStroke'])check(name,f=>{
      const out=[],emit=(...args)=>out.push(args);
      if(name==='dynamicStroke')f(6,5,brush,samples,emit,grid);
      else{
        const path=f(6,5,brush,emit,grid);
        for(const s of samples)path.add(s);
        path.finish();path.finish();
        assert.throws(()=>path.add(samples.at(-1)),RangeError);
      }
      return out;
    });
  }
}
for(const spec of [{mode:'alpha',value:32},{mode:'recolor'},{mode:'ramp',ramp:['b','c','a'],step:-1},{mode:'ramp',ramp:['b','z'],step:1}]){
  check('shade',f=>{
    const shade=f(spec,['a','b','c']);
    return [null,-1,0,1,2,3].flatMap(s=>[0,32,255].map(a=>shade(s,a)));
  });
}
const entries=['blue','blue-aabbee','brush-ff2233','blue-aabbee-2'].map(id=>({id,color:'#010203'}));
for(const opts of [{},{named:true},{named:true,preserveIds:true},{named:true,used:new Set([1])},{limit:4}]){
  call('resolvePalette',base,entries,opts);
  call('resolvePalette',{...base,settings:{swatch:{mode:'tint',id:'blue',color:'#aabbee'}}},entries,opts);
}
assert.equal(seen.size,9);
report();
