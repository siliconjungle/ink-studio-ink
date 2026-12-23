import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/fields.mjs';
import {functions as M} from '../build/portlens/media.mjs';
import {installFields} from '../web/portlens.mjs';
const {near,report}=suite('Volume fields, standalone lights and reflection layers');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},pending=new Set();
const V='VolumeLight.',S='SceneOptics.',R='KIT.reflection.';
installFields({ink:name=>({portlens_fields:I,portlens_media:M})[name],original:read,
  provide(path,fn,{partial=false}={}){
    assert.equal(typeof read(path),'function');
    assert.equal(partial,![V+'spotWeight',V+'addLocal',V+'history',V+'occluder'].includes(path));
    assert(!pending.has(path));
    api[path]=fn;pending.add(path);
  }},original.LightCookies,original.AreaLights);
assert.equal(pending.size,12);
function compare(path,run){
  pending.delete(path);
  near(run(read(path)),run(api[path]),path,0);
}
const call=(path,...args)=>compare(path,fn=>fn(...args));
function invalid(path,...args){
  let error;
  try{read(path)(...args);}catch(e){error=e;}
  assert(error,path);
  assert.throws(()=>api[path](...args),{name:error.name,message:error.message});
}
for(const name of ['material','localMaterial']){
  const path=R+name;
  call(path,[1,2,3],'lake');
  const layer={roughness:.3,lightingRamp:{role:'x'},tint:[.2,.3,.4]};
  const base={id:123,surface:{layers:{mirror:layer,local:layer},other:{settings:[1,2]}}};
  call(path,base,'mirror',{type:'other',lightingRamp:{weights:[1,0]},plane:'other',probe:'other'});
  call(path,null,{id:'probe'},{gain:.8});
}
const field={bounds:{min:[-1,-1,-1],max:[1,1,1]},sample:(x,y,z)=>x*x+y*y+z*z};
const bands={stops:[{at:.1,color:'#ffffff'},{at:.5,color:'#0000ff'}],edge:{width:.1,color:'#ff0000'}};
call(S+'field',{field,bands});
invalid(S+'field',{field,step:0});
invalid(S+'field',{field,bands,ramp:['#000000']});
invalid(S+'field',{field,bands:{...bands,edge:{width:.7,color:'#ffffff'}}});
call(S+'shaped',{source:field});
invalid(S+'shaped',{source:{type:'unknown'}});
compare(S+'shaped',fn=>{
  const {field,...rest}=fn({source:{type:'path',points:[[0,0,0],[1,1,1]]}});
  return [rest,field.bounds,field.sample(.5,.2,.1)];
});
call(S+'shapedVolumes',[{source:field},{type:'field',field}],true);
call(S+'shapedVolumes',[],false);
invalid(S+'shapedVolumes',{});
const optical={absorption:.3,reflection:.2,scattering:.4,scatteringColor:'#dddddd'};
const definitions=[{type:'fog',density:0},{type:'shaft',from:[0,0,0],to:[1,3,2],radius:1,color:0},
  {type:'field',field,optical,bands},{type:'field',field,optical,ramp:['#ff0000',[0,2,-1]]}];
compare(S+'prepareVolumes',fn=>{
  const rows=fn(definitions,[0x123456],()=>rgb=>rgb.map(v=>v*.75),()=>.5);
  const {sample,palette}=rows[1].bands;
  rows[1].bands={palette,samples:[NaN,0,.1,.15,.2,.5,1].map(sample)};
  return rows;
});
invalid(S+'prepareVolumes',[{type:'bad'}]);
invalid(S+'prepareVolumes',[{type:'fog',color:'bad'}]);
const settings={sun:{direction:[1,2,3]},point:{at:t=>[0,t,0]},
  spots:[{at:[0,1,0],direction:[0,-1,0],surfaceIntensity:1,cookie:{width:1,height:1,rgb:[255,128,0]}}]};
const color=hex=>[hex.length/10,0,1];
for(const path of [S+'lighting',V+'lighting']){
  const args=path===S+'lighting'?[[]]:[color,[]];
  call(path,{},...args);
  invalid(path,{sun:{direction:[0,0,0]}},...args);
  for(const localLights of [true,false])compare(path,fn=>{
    const lights=fn(settings,...args,{time:.25,localLights,cutoutShadow:()=>false});
    const spot=lights.surfaceSpots[0],cookie=spot.cookie;
    delete spot.cookie;
    const shadow=lights.localShadow(0,0,0,[0,1,0],2);
    delete lights.localShadow;
    return [lights,shadow,cookie([0,1,0]),cookie.rgb([0,1,0])];
  });
  compare(path,fn=>{
    let calls=0;
    const mediumShadow={resolution:4,samples:9,harmonics:4,density:.7,
      field:{bounds:field.bounds,sample:(x,y,z,t)=>{calls++;return x*x+y*y+z*z+t;}}};
    const lamp=fn({spots:[{at:[0,1,0],direction:[0,-1,0],mediumShadow}]},...args,{time:.3}).locals[0];
    assert.equal(calls,0);
    const values=[[0,2,0],[0,0,0],[.1,.25,.2],[0,-2,0],[4,0,0]].map(a=>lamp.mediumTransmission(...a));
    return {values,calls};
  });
  invalid(path,{spots:[{...settings.spots[0],mediumShadow:{}}]},...args);
}
call(V+'spotWeight',{},[0,1,0]);
for(const z of [.2,.7,.95])call(V+'spotWeight',{direction:[0,0,-1],innerCos:.9,outerCos:.4,cookie:()=>.8},[0,0,z]);
compare(V+'occluder',fn=>{
  const hit=fn(x=>.25-x);
  return [hit(0,0,0,[1,0,0],1),hit.hitDistance(0,0,0,[-1,0,0],1)];
});
invalid(V+'occluder',null);
compare(V+'history',fn=>{
  const h=fn(),depth=[1];
  h.filter([1,2,3,.4],depth,0,'a');
  const value=h.filter([4,5,6,.4],depth,.1,'a');
  h.clear();
  return value;
});
invalid(V+'history',{weight:1});
compare(V+'history',fn=>{
  const history=fn(),stats={historyFrames:0,historyPixels:0},frames=4;
  const depth=new Float32Array(515).fill(1);
  const colors=new Float32Array(515*4).fill(.4);
  history.filter(colors,depth,0,1,{stats,frames});
  colors[2048]=1;
  colors[0]=.2;
  history.filter(colors,depth,.1,1,{stats,frames});
  return [stats,colors];
});
compare(V+'addLocal',fn=>{
  const out=[1,2,3];
  const result=fn({point:{at:[0,0,2],intensity:2,radius:4,rgb:[1,.4,.2]}},0,0,0,out,[0,0,1],.15);
  return [result,out];
});
assert.deepEqual([...pending],[]);
report();
