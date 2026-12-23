import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as L} from '../build/portpixel/look.mjs';
import {functions as G} from '../build/portpixel/grade.mjs';
import {functions as P} from '../build/portpixel/palette.mjs';
import {functions as K} from '../build/portpixel/raised.mjs';
import {functions as C} from '../build/portcolor/core.mjs';
import {installCore} from '../web/portcolor.mjs';
import {installPalette} from '../web/portpixel-palette.mjs';
import {installLook} from '../web/portpixel-look.mjs';

const {near,report,random}=suite('pixel palette policies');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const bindings=new Map(),ports=new Map(),seen=new Set();
const studio={original:lookup,load:key=>bindings.get(key)??lookup(key),
  ink:key=>({portpixel_palette:P,portpixel_grade:G,portpixel_look:L,portpixel_raised:K,portcolor_core:C})[key],
  provide:(key,fn)=>bindings.set(key,fn)};
installCore(studio);
const look=installLook(studio);
let rankCalls=0;
installPalette({...studio,provide(path,fn,{partial=false}={}){
  assert.equal(typeof lookup(path),'function');
  assert.equal(partial,/prepare(Palette|LookPolicy|PaletteConstraints)$/.test(path));
  assert.ok(!bindings.has(path));bindings.set(path,fn);ports.set(path.split('.')[1],fn);
}},{...look,bayerRank(x,y){rankCalls++;return look.bayerRank(x,y);}});
assert.equal(rankCalls,0,'palette installation must not invoke Bayer Ink');
function compare(name,run,bad=false){
  const before=original.PixelLook[name],after=ports.get(name);
  if(bad){
    let error;
    try{run(before);}catch(e){error=e;}
    assert.ok(error,name);assert.throws(()=>run(after),{name:error.name,message:error.message});return;
  }
  near(run(before),run(after),name,0);seen.add(name);
}
const call=(name,...args)=>compare(name,f=>f(...args));
const bad=(name,...args)=>compare(name,f=>f(...args),true);
const palette=[0,0x00ff00,0xff0000,0xffffff],roles={sky:[0,1,3]};
const remap={rules:[{from:1,to:'#123456'},{from:'sky.highlight',to:'sky.shadow'}],protect:[0]};
const stack={name:'light',steps:[{type:'exposure',stops:.25}]};
const swatches=[[0,0,0],[0,1,0],[1,0,0],[1,1,1]];
const prior=Float32Array.from(swatches.flat());
const colors=[...swatches,...Array.from({length:14},()=>[random(),random(),random()])];
const blueNoise=()=>({width:2,height:2,ranks:[0,2,1,3]});
call('prepareTone',{pattern:'blue-noise'},blueNoise);
const simple={palette:['#000000','#ffffff']};
const prepare=ports.get('preparePalette');
prepare({...simple,dither:{pattern:'checker',strength:1}});
assert.equal(rankCalls,0,'other tiles should bypass Bayer initialization');
const first=prepare(simple);
assert.equal(rankCalls,16);
const tone=ports.get('prepareTone')({pattern:'bayer'});
assert.deepEqual(tone.thresholds,first.ranks);
assert.notEqual(tone.thresholds,first.ranks);
assert.equal(prepare(simple).ranks,first.ranks);
assert.equal(rankCalls,16,'reuse one Ink-generated tile per installation');
compare('prepareRemap',f=>{
  const plan=f(remap,palette,roles),clips=[];
  return [plan.protects(0),plan.target(1),plan.target(2),plan.grade(prior,.6,(...c)=>clips.push(c)),clips];
});
bad('prepareRemap',{rules:[{from:9,to:0}]},palette);
compare('prepareColorStack',f=>{
  const plan=f(stack,palette,roles);
  return [plan.sample([.5,.7,.4],[0,0,0],1),plan.protects(1),plan.requiresIndex];
});
bad('prepareColorStack',{steps:[]},palette);
compare('colorGrade',f=>{const clips=[];return [f(palette,roles,prior,remap,false,false,stack,(...c)=>clips.push(c)),clips];});
call('colorGrade',palette);call('framePalette',{pal:palette,paletteRoles:roles,look:{paletteRemap:remap},anim:{grade:prior}},{});
call('framePalette',{pal:palette,look:{tone:'stipple'}},{ignoreLookGrade:true});
call('toneSettings','stipple');call('toneSettings',false);bad('toneSettings',{amount:3});
call('prepareTone','stipple');call('prepareTone',{pattern:'blue-noise'},blueNoise);bad('prepareTone',{pattern:'blue-noise'});
call('reserveEntries',[0,'sky',[.4,.3,.2],{color:'#000000',match:true}]);bad('reserveEntries',[{color:0,match:42}]);
const policy={palette:['#000000','#00ff00','#ff0000','#ffffff'],reserved:[{color:'#ff0000',dither:true}]};
function samples(plan){
  const {index,canMix,diffusionIndex,reservedIndex,...metadata}=plan;
  return [metadata,colors.map((rgb,i)=>{
    const trace={};
    return [index(rgb,i-6,.3*i,true,undefined,trace),trace,index(rgb),canMix(i),reservedIndex(rgb),diffusionIndex(rgb,colors.at(-1-i))];
  })];
}
for(const match of ['rgb','perceptual','brightness','chroma','hue']){
  for(const pattern of ['checker','bayer','blue-noise']){
    const dither={strength:.9,pattern};
    compare('preparePalette',f=>samples(f({...policy,match,dither},{blueNoise})));
  }
}
compare('preparePalette',f=>samples(f({...policy,dither:{strength:1,pairs:[{colors:['#000000','#00ff00'],lightness:[0,.8]}]}})));
bad('preparePalette',{palette:[]});bad('preparePalette',{...policy,match:'xyz'});
compare('prepareLookPolicy',f=>samples(f({stack},{palette,roles})));
compare('prepareLookPolicy',f=>samples(f(policy)));
bad('prepareLookPolicy',null);
compare('preparePaletteConstraints',f=>{
  const plan=f({default:policy,targets:[{material:1,...policy}]},{palette,roles});
  return [plan.defaultSlot,plan.match({material:1}),plan.palettes.map(samples)];
});
bad('preparePaletteConstraints',{targets:null});
call('outputPalettes',palette,[swatches,colors]);call('outputPalettes',[],[]);
const output=original.PixelLook.outputPalettes(palette,[swatches]);
const local={scene:swatches,output,palettes:[swatches]};
const plan=original.PixelLook.preparePalette(policy);
for(const rgb of colors){
  compare('paletteIndex',f=>{
    const trace={};return [f({...plan,source:'graded'},rgb,1,3,{scene:swatches,grade:prior,trace}),trace,f(plan,rgb)];
  });
  compare('localIndex',f=>{
    const trace={};return [f(local,1,rgb,1,3),f({...local,constraints:[plan]},1,rgb,1,3,true,2,2,trace),trace];
  });
}
compare('mediumTransform',f=>colors.map(f({match:()=>1,palettes:[plan]},'air')));
call('mediumTransform',null,{});call('mediumTransform',{match:()=>1,palettes:[{mask:true}]},'air');
const input={w:6,h:4,palette:swatches,color:Uint8Array.from({length:72},()=>random()*256),
  depth:Float32Array.from({length:24},(_,i)=>i%4?.2:1)};
for(const extra of [{},{contour:false,grade:prior},{interiorColor:input.color,dither:.2,ditherAt:()=>[-1,4]},
  {local:{...local,at:[1,1,1,1,1,1]}}])compare('resolve',f=>{
    const trace=[];
    const result=f({...input,...extra,inspect:{pixel:1,scene:(...a)=>trace.push(a),local:(_,id,rgb,t)=>trace.push([id,rgb,t])}});
    return [result,trace];
  });
assert.equal(seen.size,ports.size);report();
