import {functions as B} from '../build/portpixel/batch.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as C} from '../build/portpixel/color.mjs';
import {functions as E} from '../build/portpixel/indexed.mjs';
import {installColor} from '../web/portpixel-color.mjs';
import {installIndexed} from '../web/portpixel-indexed.mjs';

const {near,report}=suite('raster color and indexed effects');
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
const R=raster(RI,RO);
const load=path=>path.startsWith('KIT.procedural.raster.')?R[path.split('.').at(-1)]:lookup(path);
const lookup=path=>path.split('.').reduce((a,b)=>a[b.replaceAll('%2E','.')],original);
const api=new Map(),seen=new Set();
const studio={ink:name=>({portpixel_batch:B,portpixel_color:C,portpixel_indexed:E})[name],load,original:lookup,
  provide(path,fn,{partial=false}={}){assert.equal(typeof lookup(path),'function');assert.ok(!api.has(path));assert.equal(partial,/([.]|%2E)(resolve|gradient|look)([.]run)?$/.test(path));api.set(path,fn);}};
installColor(studio);installIndexed(studio);
const width=3,height=2;
const plane=data=>({width,height,data:Int16Array.from(data),channels:1});
const source={width,height,channels:4,data:Uint8Array.of(0,0,0,255,255,0,0,100,0,255,0,0,80,103,251,151,255,255,255,255,130,14,80,23)};
const indexed={...plane([0,1,2,-1,3,0]),pivot:[2.2,1]};
const mask=plane([0,255,80,128,64,202]),bank=plane([7,0,3,1,-1,2]);
const palette=['#000000','#ff0000','#ffffff','#004455'];
const swatches=[[0,0,0],[255,0,0,128],[125,60,133],[255,255,255]];
function check(name,args,graph,invalid=false){
  const fx=['bitplane','paletteCycle','paletteFault'].includes(name);
  const prefix='KIT.procedural.'+(fx?'pixelEffects':'rasterColor')+'.';
  const path=prefix+name;
  const ref=lookup(path),fn=api.get(path);
  if(invalid){
    let error;
    try{ref(...args);}catch(e){error=e;}
    assert.ok(error,name);
    assert.throws(()=>fn(...args),{name:error.name,message:error.message});return;
  }
  near(ref(...args),fn(...args),name,0);seen.add(path);
  if(graph){
    const op=prefix+'operations.'+(fx?'fx':name==='resolve'?'palette':'color')+'%2E'+name+'.run';
    const input={source:fx?indexed:source,options:{},...graph},frame={time:-.25};
    near(lookup(op)(input,frame),api.get(op)(input,frame),op,0);seen.add(op);
  }
}
const bad=(name,...args)=>check(name,args,null,true);
const large={width:1031,height:1,data:Uint8Array.from({length:4124},(_,i)=>i*37)};
check('channels',[large,{order:['b','r','luma']}]);
check('posterize',[large,[...swatches,[23.5,127.5,123,50]],{alpha:true}]);
bad('posterize',source,[[NaN,0,0]]);
bad('bitplane',indexed,{palette:[]});
bad('key',{width:1,height:1,data:[Infinity]});
const rules=[{from:'#ff0000',to:'#112233'},{from:'#004455',to:'#bbee55',tolerance:.1,softness:.8,preserveLightness:true}];
for(const metric of ['rgb','chroma','perceptual']){
  const options={metric,mask,strength:.9,color:'#ff0000',softness:.4};
  check('replace',[source,rules,options],{rules,options});
  check('key',[source,options],{options});
}
check('key',[source,{mode:'channel',channel:'lightness',range:[.2,.4],softness:.5,invert:true}]);
check('channels',[source],{options:{order:['luma','alpha',42.5,{channel:'r',gain:-1,bias:255}]}});
check('posterize',[source,swatches],{palette:swatches,options:{alpha:true}});
const stack={name:'test',steps:[{type:'exposure',stops:1}]};
check('stack',[source,stack,{mask}],{stack,options:{strength:.45}});
check('gradient',[source,palette,{mask}],{ramp:palette,options:{channel:'r'}});
check('gradient',[source,{stops:[[0,'#ff0000'],[1,'#0000ff']],weights:[0,1]}]);
check('gradient',[source,{frame:t=>({sample:x=>[x,t,.5]}),sample:()=>[0,0,0]},{time:.4}]);
for(const method of ['diffusion','solid','ordered']){
  const policy={palette};
  check('resolve',[source,policy,{method}],{policy,options:{mask,method,phase:[-2,5]}});
}
check('look',[source,null,false],{binding:false});
const pack={format:'ink-studio/asset-pack',version:1,id:'study',revision:1,title:'Test',
  looks:[{id:'study/sample',label:'Sample',stack,palette:{palette,reserved:['#ff0000']},
    lightingRamp:{stops:[[0,'#000000'],[1,'#ffffff']]}}]};
const binding={asset:'study/sample',weight:.75};
check('look',[source,pack,binding,{mask}],{pack,binding,options:{method:'diffusion'}});
bad('look',source,{},{});bad('gradient',source,[]);bad('stack',source,stack,{strength:-1});
bad('key',source,{mode:'channel'});bad('replace',source,[{amount:-1}]);bad('channels',source,{order:['bad','r','b']});
bad('posterize',source,[]);bad('resolve',source,{palette},{method:'bad'});
for(const mode of ['flip','borrow','clear']){
  const options={mode,bit:1,bankBit:0,bank,alpha:mask,mask};
  check('bitplane',[indexed,palette,options],{palette,bank,options:{mode}});
}
check('bitplane',[indexed,palette,{bit:7}]);
const fault={swaps:[[0,1]],stuck:{from:[2],to:3}};
check('paletteFault',[indexed,palette,fault],{palette,options:fault});
const cycles={cool:{range:[0,1],period:.4,phase:-.2},warm:{slots:[2,3],period:1,direction:'reverse'}};
for(const time of [-.5,0,.2,1.5,4])check('paletteCycle',[indexed,palette,{cycles,time}],{palette,cycles,alpha:mask});
bad('paletteCycle',indexed,palette,{cycles:{bad:{slots:[1,1],period:1}}});
bad('paletteFault',indexed,palette,{swaps:[[1,2],[2,3]]});
bad('bitplane',indexed,palette,{mode:'borrow'});bad('bitplane',mask,palette);
assert.equal(seen.size,api.size);report();
