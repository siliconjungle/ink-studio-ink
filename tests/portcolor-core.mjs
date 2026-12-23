import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/core.mjs';
import {installCore as install} from '../web/portcolor.mjs';

const {near,vec,random,report}=suite('portcolor');
const find=path=>path.split('.').reduce((value,key)=>value[key],original);
const entries=new Map();
install({original:path=>{assert.notEqual(path,'TargetSelectors');return find(path);},load:find,ink:name=>{assert.equal(name,'portcolor_core');return I;},provide(path,fn){
  assert.equal(typeof find(path),'function');
  assert(!entries.has(path)); entries.set(path,fn);
}});
assert.equal(entries.size,49);
const covered=new Set();
function pair(path,run){

  const evaluate=fn=>{
    try{return {result:run(fn)};}
    catch(error){return {error:[error.name,error.message]};}
  };
  const before=evaluate(find(path)),after=evaluate(entries.get(path));

  if(!before.error)covered.add(path);
  near(before,after,path,0);
}
const space=(name,...args)=>pair('ColorSpace.'+name,fn=>fn(...args));
const M='KIT.procedural.materials.';
const names=['srgb','srgb-linear','display-p3','display-p3-linear'];
const extended={space:'display-p3',range:{min:[-2,-1,1],max:[3,2,5]},outOfRange:'clamp'};
const contract={input:extended,output:{space:'srgb-linear',range:[-1,2]}};
for(const d of [...names,undefined,null,{},extended,{range:[1,1]},{range:[-1e308,1e308]},{outOfRange:'bad'},'bad']){
  space('descriptor',d); space('settings',{input:d});
}
space('settings',undefined);space('settings',{other:true});
for(const from of [...names,extended])for(const to of [...names,extended]){
  for(const rgb of [[.04045,.0031308,-.5],vec(3,2),[0,1,0],[NaN,2,3]]){
    space('convert',rgb,from,to);
    pair('ColorSpace.prepare',fn=>{
      const out=new Float64Array(rgb);
      return [fn(from,to)(out,out)===out,out];
    });
  }
}
space('convert',[1+Number.EPSILON,1,0],{outOfRange:'error'});
space('convert',[-2,1,0],undefined,{outOfRange:'error'});
for(const normalized of [true,false])for(const d of [undefined,contract]){
  pair('ColorSpace.wrap',fn=>{
    const cb=(a,b,t)=>a.forEach((x,i)=>b[i]=x*t);
    const transform=fn(cb,d,{normalized});
    return [transform===cb,transform([.2,.5,.7],[],.25)];
  });
}
for(const rgb of [[0,0,0],[1,1,1],new Float32Array([.2,.3,.9]),...Array.from({length:80},()=>vec(3,1.5))]){
  space('toOKLab',rgb);space('fromOKLab',rgb);
  for(const key of ['lab','gamut'])pair(M+'perceptual.'+key,fn=>fn(rgb));
}
const samples=[-1e308,-2,-.01,0,.001,.25,.5,.65,.999999,1,1.5,1e308];
for(const color of ['#ff00aA',0,0xffabcd,[1,0,.5],'#000',null,NaN,-1,[2,1,1]]){
  for(const path of ['ColorCurves.color',M+'colorCurves.color',M+'perceptual.parse'])pair(path,fn=>fn(color));
}
for(const prefix of ['ColorCurves.',M+'colorCurves.']){
  for(const stops of [[],[null],[{at:0}],[{at:-1},{at:0},{at:0},{at:1}]])
    pair(prefix+'segmentIndex',fn=>samples.map(x=>fn(stops,x)));
  for(const interpolation of ['linear','smooth','step','bezier'])for(const address of ['repeat','clamp']){
    const def=values=>({interpolation,address,stops:[{at:0,value:values[0],out:[0,.9]},
      {at:.5,value:values[1],in:[.35,.1]},[1,values[2]]]});
    const scalar=def([0,.9,.1]),ramp=def([0,'#ffbb33',[.3,0,.4]]);
    pair(prefix+'scalar',fn=>samples.map(fn(scalar,true)));
    pair(prefix+'scalar',fn=>fn({stops:[[-1e308,0],[-9e307,1]],address,interpolation})(1e308));
    pair(prefix+'ramp',fn=>samples.map(x=>fn(ramp)(x,new Float32Array(3))));
    pair(prefix+'rgba',fn=>samples.map(x=>fn(def([[1,0,0,0],[.3,2,.1,.3],[0,1,1,1]]),x=>x)(x)));
    for(const d of [{ramp},{channels:{red:scalar}},{ramp,channels:{blue:scalar},color:contract}]){
      pair(prefix+'prepare',fn=>[fn(d)([.1,.9,.2]),fn(d)([.2,.3,.4],[],.42)]);
    }
  }
  for(const key of ['scalar','ramp','rgba','prepare']){
    for(const d of [null,{},{stops:[[0,0],[0,1]]},{stops:[[0,0],[1,1]],address:'bad'}])pair(prefix+key,fn=>fn(d));
  }
  pair(prefix+'scalar',fn=>fn({stops:[[0,1],[1,2]]})(Infinity));
  pair(prefix+'ramp',fn=>fn({stops:[[0,1],[1,3]]},x=>[x,x,x],true)(.25));
}
for(const space of ['lab','lch'])for(const hue of ['short','long','increasing','decreasing']){
  pair(M+'ramp',fn=>{
    const p=fn([0xff0000,{at:.3,color:'#0088cc'},0xffffff],{space,hue,steps:16,interpolation:'smooth'});
    return [p.hex,p.rgb,samples.map(p.sample),Object.isFrozen(p),Object.isFrozen(p.rgb[0]),original.KIT.procedural.data.isImmutable(p.rgb[0])];
  });
}
pair(M+'ramp',fn=>fn([]));
const data=Array.from({length:24},random);
const cube='TITLE "a # title"\nLUT_3D_SIZE 2\n'+data.join(' ').match(/(?:\S+ ){3}|\S+ \S+ \S+$/g).join('\n');
for(const text of [cube,'','LUT_3D_SIZE 1','1 2 3',cube+'\n1 2 3'])
  pair('ColorLUT.parseCube',fn=>fn(text,{color:contract,domainPolicy:'clamp'}));
for(const d of [{size:2,data},{size:3,data},null,{size:2,data:new Float32Array(data),color:contract}]){
  pair('ColorLUT.normalize',fn=>{const saved=fn(d);return [saved,Object.isFrozen(saved.data),fn(saved)===saved];});
}
const probes=[[0,0,0],[1,1,1],[.4,.4,.4],...Array.from({length:50},()=>[random(),random(),random()])];
for(const interpolation of ['trilinear','tetrahedral'])for(const domainPolicy of ['clamp','error','extrapolate']){
  const d={size:2,data,interpolation,domainPolicy,color:contract};
  pair('ColorLUT.prepare',fn=>{
    const p=fn(d);return [p.definition,fn(p.definition)===p,probes.map(x=>p.sample(x)),p.apply([.1,.5,.9])];
  });
  for(const x of [[NaN,1,0],[-1,2,3],[.2,.7,.1]])pair('ColorLUT.prepare',fn=>fn(d).sample(x,new Float32Array(3)));
}
const operations=[
  {type:'exposure',stops:-.4,color:contract},
  {type:'contrast',factor:1.25,pivot:.4},
  {type:'saturation',factor:.9,amount:.8},
  {type:'hue',degrees:-720.5},
  {type:'channelMix',matrix:[[0,1,.5],[1,0,0],[0,0,1]],offset:[0,.2,-.1]},
  {type:'oklabChroma',correction:[[.1,.2,.3],[-.1,.5,.1]]},
  {type:'swatchReplace',replacements:{'#ffffff':'#8177cc'}},
  {type:'curves',curves:{channels:{green:{stops:[[0,.9],[1,.2]]}}}},
  {type:'lut',lut:{size:2,data}},
  {type:'paletteRemap',remap:{}}
];
const options={paletteRemap:()=>({protects:i=>i===1,target:i=>i?[0,1,1]:null})};
const editable={name:'source',steps:operations.slice(0,3)};
const baked={name:'baked',steps:[operations[8]],baked:{source:editable,error:{mode:'sampled',maxChannelError:.1,rmse:.02}}};
for(const d of [editable,baked,{name:'full',amount:.85,steps:operations},
  ...operations.map(step=>({name:step.type,steps:[step]}))]){
  pair('ColorStack.normalize',fn=>fn(d));
  pair('ColorStack.prepare',fn=>{
    const p=fn(d,options);
    return [p.name,p.requiresIndex,p.protects(1),[...probes,[2,-1,0]].map(x=>p.sample(x,[],0)),
      p.sample([.23,.3,.1],new Float32Array(3),1)];
  });
}
for(const d of [undefined,false,null,{name:'bad',steps:[{}]},{name:'bad',steps:[],amount:2}]){
  for(const method of ['normalize','prepare'])pair('ColorStack.'+method,fn=>fn(d));
}
for(const step of [{type:'exposure',stops:1024},{type:'hue'},operations[9],{type:'contrast',factor:-1}])
  pair('ColorStack.prepare',fn=>fn({name:'bad',steps:[step]}));
const correction=(key,...args)=>pair('PaintCorrections.'+key,fn=>fn(...args));
const capture={direction:[.3,.2,1],eye:[0,0,3]};
const event={run:'run-1',rule:'_start',tick:4,id:'4.0',system:'sys',kind:'create'};
for(const id of ['','1','foo-B','a_b-0','-bad','a'.repeat(64),'b'.repeat(65),null,'é']){
  correction('idOK',id);
  correction('eventSource',{...event,rule:id});
}
for(const direction of [[0,0,0],[1,2,3],[0,0,1],[1e308,1e308,1e308],...Array.from({length:16},()=>vec(3))]){
  correction('view',{direction});
  correction('sameView',capture,{...capture,direction});
}
correction('sameView',capture,capture);
const surface={id:'base',type:'surface',opacity:.4,region:{min:[-1,-1,-1],max:[1,1,1],feather:.5},
  decals:[[0,0,0,0,0,1,0],[.9,0,0,0,0,1,1],[2,0,0,0,1,0,0]]};
const paint={id:'ink',view:capture,sourceEvent:{...event,rule:'rule'},decals:[[.01,0,0,0,.1,1,1,.7],[0,.1,0,0,0,1,0]]};
for(const layer of [surface,paint,{...paint,opacity:2},{...surface,view:capture},{...paint,decals:[[0,0,0,0,0,0,1]]}]){
  correction('layer',layer);
  correction('layers',{layers:[layer,paint]});
}
const scene={layers:[surface,paint]};
for(const spacing of [0,.01,.5,1])correction('groups',scene,spacing);
correction('bind',[]);
const rows=original.PaintCorrections.groups(scene,.5).map((g,index)=>({...g,index}));
pair('PaintCorrections.bind',fn=>{
  const plan=fn(rows),data=new Float64Array(16*rows.length),palette=[0x4488ff,0xcc3366];
  for(const row of rows)data[row.index*16+14]=plan.marker;
  return [plan.marker,plan.dirtyRows,...[null,capture,{direction:[0,0,-1]},{direction:[1,0,.04]}].map(camera=>
    [plan.paint(data,palette,camera),data.slice()])];
});
const palette=['#ffee22','#ff1199','#00ff00','#334455','#000000','#ffffff'];
const animation={keys:[{time:0},{time:1,palette:palette.slice().reverse()},{time:2}],protect:[0],playback:'pingpong'};
for(const prefix of ['PaletteFields.','KIT.palette.']){
  for(const space of ['rgb','oklab'])for(const view of ['nearest','error','boundary']){
    pair(prefix+'coverage',fn=>{
      const p=fn({palette,space,view,edge:{width:.1,color:'#123456'},animation});
      return [p.raster(5,7,.1),p.measure(.1,.3),p.index(.2,.3),p.sample(.2,.7)];
    });
  }
  pair(prefix+'coverage',fn=>fn({palette:['#ffffff'],view:'boundary'}).measure(.4,.3));
  pair(prefix+'coverage',fn=>fn({palette,slice:{origin:[0,0,0],along:[0,0,0],across:[1,1,1]}}));
  for(const route of ['neutral','increasing','decreasing'])for(const extra of [{},{palette,animation,steps:[5,3]}]){
    pair(prefix+'chromaField',fn=>{
      const p=fn({type:'complementary',route,color:'#ff0077',...extra});
      return [p.raster(5,7,.75),p.sample(.3,.9),p.sample(.93,.35),p.index?.(.6,.4)];
    });
  }
  pair(prefix+'chromaField',fn=>fn({type:'desaturation',color:'#8822cc'}).sample(.8,.2));
  pair(prefix+'chromaField',fn=>fn({type:'bad'}));
  for(const [kind,config] of [['hueBrightness',{hue:[-.2,.7],brightness:[.2,.8]}],['polar',{rotation:-.25,radial:'saturation'}]]){
    for(const d of [{palette},{palette,...config,animation}]){
      pair(prefix+kind,fn=>{
        const p=fn(d);
        return [p.palette,p.raster(9,6,.25),p.sample(.1,.7,[],{brightness:.3}),p.index(1,1),
          p.sample(.5,.5),p.sample(0,0),p.frame?.(-.25).sample(.4,.4)];
      });
    }
    pair(prefix+kind,fn=>fn({palette:[]}));
    pair(prefix+kind,fn=>fn({palette}).sample(0,NaN));
    pair(prefix+kind,fn=>fn({palette:[0,1]},n=>[n,1,0]).raster(2,3));
  }
  for(const d of [{type:'grayscale',palette},{type:'grayscale',palette,metric:'lightness',animation},
    {type:'primary',accent:'#ff0077',steps:8},{type:'primary',accent:'#123456'},
    {type:'spectrum',steps:12},{type:'spectrum',palette,hue:[.9,-.1],animation}]){
    pair(prefix+'ramp',fn=>{
      const p=fn(d);
      return [p.type,p.outputPalette,p.raster(13,2,.5),samples.map(t=>p.sample(t)),p.report?.(27),p.measure?.(.35)];
    });
  }
  pair(prefix+'ramp',fn=>fn({type:'missing'}));
}
for(const playback of ['clamp','loop','pingpong']){
  pair('PaletteFields.animate',fn=>{
    const plan=fn(d=>({value:d.rotation}),'polar')({rotation:0,animation:{playback,keys:[{time:0},{time:1,rotation:1}]}});
    return [plan.duration,plan.frame(.3)===plan.frame(.3),samples.map(t=>plan.frame(t))];
  });
}
pair('PaletteFields.animate',fn=>fn(x=>x)({animation:{keys:[]}}));
const view=new Float32Array([1,0,0,0,0,1,0,0,0,0,1,0,.2,-.4,0,1]);
for(const ortho of [true,false])for(const tangent of [0,.65]){
  pair('ColorClusters.projector',fn=>{
    const at=fn({view,tangent,ortho},i=>[2,.1,-i]);
    return [0,.399,.4,2,400,401,NaN].map(i=>at(i,128,72));
  });
}
const select={material:'paper'};
for(const d of [undefined,false,null,{targets:[]},{targets:[{select:{}}]},
  {targets:[{select,grain:{angle:76,strength:.8},protect:{swatches:['#ff4411'],targets:[{tag:'hero'}]}}]},
  {targets:[{select,coherence:[{swatches:['#00ff44'],holdFrames:6}]}]},
  {targets:[{select,coherence:[{swatches:['#00ff44'],overlap:2}]}]}]){
  pair('ColorClusters.prepare',fn=>{
    const plan=fn(d);
    return plan&&{...plan,rules:plan.rules.map(r=>({...r,coherence:[...r.coherence],swatches:[...r.swatches]}))};
  });
}
assert.deepEqual(covered,new Set(entries.keys()));
report();
