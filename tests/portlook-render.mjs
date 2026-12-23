import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlook/core.mjs';
import {installCore as install} from '../web/portlook.mjs';

const {near,report,vec,random}=suite('portlook-render');
const methods=new Map(),deps=new Set();
const load=p=>{
  deps.add(p);
  return methods.get(p)??p.split('.').reduce((a,k)=>a[k],original);
};
install({ink:()=>I,load,provide:(p,f)=>methods.set(p,f)});
const reference=original.SurfaceLook,prepare=load('SurfaceLook.prepare'),shade=load('SurfaceLook.shade');
const palette=Array.from({length:64},(_,i)=>i*0x030405);
const count={prepared:0,shaded:0};
const clean=x=>JSON.parse(JSON.stringify(x));
function compare(name,settings,options={}){
  const args=[settings,palette,undefined,{},options];
  const expected=reference.prepare(...args),actual=prepare(...args);
  near(clean(expected),clean(actual),name+'.prepare');
  count.prepared++;
  for(let i=0;i<6;i++){
    const sample={position:vec(),normal:i===0?[0,1,0]:vec(),view:i===0?[0,1,0]:vec(),
      time:i*.17,visibility:i===0?1:random(),footprint:i*.003,roughness:i%2?.4:undefined,
      albedo:[.3,.5,.6],bevelDistance:(x,y,z)=>x*x+y*y+z*z,stableDetail:{},
      sky:(ray,col)=>{for(let c=0;c<3;c++)col[c]=Math.abs(ray[c]);},
      reflection:()=>({rgb:[.7,.4,.5],coverage:.8}),localReflection:()=>({rgb:[.1,.2,.3],coverage:.6})};
    function draw(f,p){
      const output=[0,0,0,0,0,0],trace=[],visit=[],clip=[],reflected=[0,0,0],paint=[];
      const base=i===2?output:[.35,.41,.12];
      const result=f(p,sample,base,output,trace,(layer,mask,weight)=>visit.push([layer.id,mask,weight]),
        (...rgb)=>clip.push(rgb),reflected,paint);
      assert.equal(result,output);
      return {output,trace,visit,clip,reflected,paint};
    }
    const before=draw(reference.shade,expected);
    near(before,draw(shade,actual),name+'.shade');
    near(before,draw(shade,expected),name+'.adapter');
    near(before,draw(reference.shade,actual),name+'.model');
    count.shaded+=3;
  }
}
for(const name of original.KIT.surface.presets){
  const material=original.KIT.surface.preset(name);
  try{compare(name,material.surface);}catch(e){console.log('preset',name);throw e;}
}
const ramp={stops:[[0,'#011122'],[.45,'#676767'],[1,'#fecc78']]};
const stroke={points:[[0,0,0],[1,2,3]],radius:1};
compare('paint',{layers:{
  diffuse:{type:'diffuse',lightingRamp:ramp,shadowBand:{strokes:[{...stroke,bias:.1}]},shadeNormals:{strokes:[{...stroke,normal:[1,0,0]}]}},
  spec:{type:'specular',lightingRamp:{...ramp,weights:[0,.5,1]},rotation:.35},
  rim:{type:'tint',blend:'add',color:3,stage:'material'},wash:{type:'tint',color:4,blend:'multiply'},
  sparkle:{type:'glints',density:1,scale:.5}
},facingColors:{bands:[{maxAngle:90,color:1}]}});
compare('transmission',{layers:{thin:{type:'transmission',color:'#f0a090'}}});
compare('empty',{});
compare('layered waves',{normal:{type:'waves',amplitude:.13},layers:{
  coat:{type:'specular',roughness:[.2,.45],rotation:.15,color:'#fcf1da'},
  glaze:{type:'film',strength:.28,thickness:470,variation:22},
  rim:{type:'sheen',strength:.4,color:'#fcda99'}
}});
compare('mask',{normal:{type:'noise',amplitude:.35},layers:{tint:{type:'tint',mask:{type:'noise'},color:1}}});
compare('features off',{layers:{off:{type:'diffuse'},off2:{type:'colorCurve'},off3:{type:'transmission'}}},
 {diffuseRamps:false,colorCurves:false,transmission:false});
for(const p of ['PixelLook.bindRoles','ColorCurves.ramp','ColorCurves.scalar','ColorSpace.prepare'])assert.ok(deps.has(p),p);
console.log(count);
report();
