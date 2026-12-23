import {functions as noise} from '../build/portcolor/noise.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portcolor/core.mjs';
import {functions as paletteModule} from '../build/portcolor/palette.mjs';
import {installCore,installPalette} from '../web/portcolor.mjs';

const {near,random,report}=suite('portcolor-palette');
const find=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map(),partial=new Set(),covered=new Set();
const studio={ink:name=>({portcolor_core:core,portcolor_palette:paletteModule,portcolor_noise:noise})[name],original:find,load:find,
  provide(path,fn,options){
    assert(!entries.has(path),path);
    assert.equal(typeof find(path),'function',path);
    entries.set(path,fn);
    if(options?.partial)partial.add(path);
  }};
installPalette(studio,installCore(studio));
assert.equal(entries.size,70);
const branded=original.KIT.procedural.data.isImmutable;
const K='KIT.palette.',M='KIT.procedural.materials.';
function compare(path,run){
  const before=run(find(path));
  const after=run(entries.get(path));
  near(before,after,path,0);
  covered.add(path);
}
function rejects(path,run){
  function outcome(fn){
    try{run(fn);}catch(e){return [e.name,e.message];}
    assert.fail('expected error for '+path);
  }
  near(outcome(find(path)),outcome(entries.get(path)),path,0);
}
const image={width:7,height:5,data:Uint8Array.from({length:140},(_,i)=>i%4===3?[0,100,255][i%3]:random()*256)};
const indexed={w:4,h:3,indexed:{table:Uint8Array.of(255,0,0,0,255,0,255,0,0,0,0,0),
  counts:Uint32Array.of(2,4,5,1),transparency:Uint8Array.of(255,128,255,0)}};
for(const raster of [image,indexed,{w:2,h:1,max:1023,rgb:Uint16Array.of(1,2,1023,255,512,0),alpha:Uint16Array.of(0,1023)},
  {w:2,h:1,rgba:Uint8ClampedArray.of(1,2,3,0,4,5,6,0)},
  {w:6,h:1,rgb:Uint8Array.of(0,0,0,255,255,255,255,0,0,0,255,0,0,0,255,255,0,255)}]){
  for(const alpha of ['visible','opaque','all']){
    for(const size of [1,3,32,256])compare(K+'extract',fn=>fn(raster,{size,alpha}));
    compare(K+'distributions',fn=>fn(raster,{bins:7,alpha}));
    compare(K+'compareDistributions',fn=>fn(indexed,raster,{bins:3,alpha,neutralSaturation:.3,accentChroma:.2}));
  }
}
const large={w:37,h:32,rgb:Uint8Array.from({length:37*32*3},()=>random()*256)};
compare(K+'extract',fn=>fn(large,{size:15}));
rejects(K+'extract',fn=>fn(image,{size:0}));
rejects(K+'extract',fn=>fn({...image,max:2}));
rejects(K+'distributions',fn=>fn(image,{shadow:1}));
rejects(K+'compareDistributions',fn=>fn(image,{}));

const palette=['#000000','#ffffff','#ff0000',[.8,.1,.75],0xff0000];
for(const [prefix,names] of [[K,['chart','reviewPairs','plot']],[M,['paletteChart','palettePairReview','palettePlot']]]){
  const [chart,pairs,plot]=names.map(n=>prefix+n);
  for(const type of ['swatches','brightness','saturation','closest-pairs','dither-pairs']){
    for(const labels of [true,false])compare(chart,fn=>{
      const plan=fn({type,palette,labels,cell:labels?[28,10]:[5,3],limit:2,
        ...(type==='dither-pairs'?{pairs:[[3,1]],mix:[0,.22,.9]}:{})});
      return [plan.cells,branded(plan.cells[0]),Object.isFrozen(plan.cells[0]),plan.indexed({wrap:true}),plan.raster()];
    });
  }
  rejects(chart,fn=>fn({type:'dither-pairs',palette,pairs:[[1,1]]}));
  for(const rows of [palette,[],[0]])for(const sort of ['lightness','distance']){
    compare(pairs,fn=>{const p=fn({palette:rows,sort});return [p.report,branded(p.report),p.preview(2)];});
  }
  rejects(pairs,fn=>fn({palette}).preview(0));
  for(const space of ['rgb','oklab'])for(const frame of ['axes','box','off']){
    compare(plot,fn=>{
      const p=fn({palette,space,frame,size:3.2});
      const calls=[];
      const builder={count:()=>calls.length,stick:(...a)=>calls.push(['stick',...a]),
        iso:(...a)=>calls.push(['iso',...a]),describeSplats:(...a)=>calls.push(['describe',...a])};
      return [p.points,branded(p.axes),p.axes,p.emit(builder,{origin:[1,2,3],scale:1.3,id:'view'}),calls];
    });
  }
  rejects(plot,fn=>fn({palette,radius:0}));
  const review=prefix+'reviewRamp';
  for(const d of [{stops:palette,resolved:[0,null,0,1,1]},{stops:[0]},
    {stops:[[.1,0xff00ff],[.5,0],[.9,0xffffff]],direction:'descending'}])compare(review,fn=>fn(d));
  rejects(review,fn=>fn({stops:palette,positions:[]}));
  for(const name of ['fitDither','reviewDither']){
    const path=prefix+name;
    assert(partial.has(path));
    for(const pattern of ['none','checker','bayer','blue-noise']){
      const [a,b,c]=palette;
      const policy={palette:[a,b,c],dither:{pattern,pairs:[{colors:[a,b]},{colors:[b,c],lightness:[0,.1]}]}};
      for(const size of [[1,1],[7,5]])compare(path,fn=>{
        const d={policy,target:'#777777',size};
        if(name==='reviewDither')d.review={share:.4};
        const p=fn(d);
        if(name==='fitDither')return [branded(p.report),p.report,p.indexed(),p.preview()];
        const i=p.report.pairs.findIndex(row=>row.status==='reviewed');
        return [p.report,...(i<0?[]:[p.indexed(i,{wrap:true}),p.preview(i)])];
      });
    }
    compare(path,fn=>{
      const context={palette:[0,0xffffff,0x808080],roles:{ink:[0,1]}};
      const policy={palette:[0,1],reserved:[2],dither:{pattern:'bayer',scale:2,pairs:[{colors:[1,0]}]}};
      const p=fn({target:[.5,.5,.5],policy,size:[5,3]},context);
      return p.report;
    });
    rejects(path,fn=>fn({target:'#777777'}));
  }
}
const times=[-1.25,0,.014,.41,.5,.93,1,2,3.14];
const inspectPath=p=>[branded(p),branded(p.hex),p.rgb,p.hex,p.snapshot(),times.map(t=>[p.sample(t),p.lch(t),p.inspect(t)])];
for(const hue of ['short','long','increasing','decreasing']){
  for(const interpolation of ['step','linear','smooth']){
    const d={colors:[0,'#bb3399',{at:.86,color:'#ffffff'},0x00ccff],hue,interpolation,steps:8};
    compare(K+'path',fn=>{
      const p=fn(d);
      return [p===fn(p),inspectPath(p),inspectPath(fn({...d,curves:{hue:120,chroma:.11}}))];
    });
  }
}
for(const d of [{curves:{lightness:.4,chroma:.11,hue:75}},{transfer:{reference:palette,anchor:0x443322}}])
  compare(K+'path',fn=>inspectPath(fn(d)));
for(const pivot of [0,.4,1])compare(K+'transfer',fn=>inspectPath(fn(palette,0x385aa5,{pivot,strength:.7,hueStrength:.9})));
const recipe={anchors:{red:'#cc0066'},roles:{body:{anchor:'red',steps:3},trim:{color:0x80ff77},
  eye:{path:{colors:[0,0xffffff]},steps:4},edge:{anchor:'red',reference:palette,steps:2}}};
const inspectRecipe=p=>[branded(p),branded(p.roles),p.palette,p.roles,p.ramps,p.rgb,p.snapshot(),
  Object.keys(p.roles).map(key=>[p.sampleRole(key,.4),p.inspectRole(key,.8)])];
compare(K+'recipe',fn=>{const p=fn(recipe);return [p===fn(p),inspectRecipe(p),inspectRecipe(fn(p.snapshot()))];});
compare(K+'duotone',fn=>inspectRecipe(fn(0x889933,'#9988cc')));
const animation={keys:[{time:0,recipe},{time:1.25,recipe:{...recipe,anchors:{red:'#ffee88'}}},{time:2,recipe}]};
for(const playback of ['clamp','loop','pingpong'])for(const space of ['lch','lab']){
  compare(K+'animate',fn=>{
    const p=fn({...animation,space,playback});
    return [p===fn(p),p.keyTimes,p.roles,p.snapshot(),times.map(t=>p.sample(t))];
  });
}
for(const d of [animation,recipe])compare(K+'bind',fn=>{
  const world={pal:[0,1,2,3,4],paletteRoles:{body:[0,2,4]},anim:{grade:new Float32Array(15).fill(.41)}};
  const p=fn(world,d,{roles:{body:'body'}});
  const samples=times.map(t=>[p.world===p.update(t),p.grade.slice(),p.sample(t).palette]);
  return [samples,world.anim.grade,p.world.anim.grade===p.grade];
});
for(const method of ['path','transfer','recipe','duotone','animate','bind'])rejects(K+method,fn=>fn(null));
assert.equal(covered.size,21);
assert.deepEqual([...covered].filter(path=>!partial.has(path)),[K+'extract',K+'distributions',K+'compareDistributions']);
report();
