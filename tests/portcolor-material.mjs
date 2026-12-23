import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/material.mjs';
import {installMaterial} from '../web/portcolor-material.mjs';

const {near,report}=suite('material-base-channels');
const root='KIT.procedural.',B=root+'materialBase.',C=root+'materialChannels.';
const find=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const api=new Map(),covered=new Set(),partial=new Set();
installMaterial({ink:key=>{assert.equal(key,'portcolor_material');return I;},load:find,provide(path,fn,opts){
  assert.equal(typeof find(path),'function',path);
  assert(!api.has(path));api.set(path,fn);
  if(opts?.partial)partial.add(path);
}});
assert.equal(api.size,22);
assert.equal(partial.size,6);
function pair(path,run){
  const expected=run(find(path)),actual=run(api.get(path));
  near(expected,actual,path,0);
  covered.add(path);
}
const check=(path,...args)=>pair(path,fn=>fn(...args));
function error(path,...args){
  const failure=fn=>{
    try{fn(...args);}catch(e){return [e.name,e.message];}
    assert.fail('Expected failure '+path);
  };
  near(failure(find(path)),failure(api.get(path)),path,0);
}
const op=key=>'operations.material%2E'+key+'.run';
const settings={size:{width:7,height:3,lock:true},pixelSizeMm:.5,pixelRatio:[3,2],seed:-32,
  tiling:{u:'transparent',v:'clamp'},output:{format:'png',bitDepth:16}};
for(const source of [{},settings,{output:{format:'json'}},{size:{width:8192,height:1},pixelRatio:[1,2]}]){
  check(B+'resolve',source,{seed:1});
  check(B+'measure',find(B+'resolve')(source));
  check(B+op('base'),{settings:source});
}
check(B+'measure',{size:{width:1,height:2},pixelSizeMm:0,pixelRatio:[0,0]});
for(const pitch of [[2,4],[3,7],[1,65535],[65535,1],[0,0],[1,0],[1,1e10],[1,Math.PI],[1.00000000001,1]])check(B+'ratioFromPitch',pitch);
const context={parent:{id:'master',settings},primary:{id:'tex',settings:{pixelRatio:[4,7],pixelSizeMm:2,seed:48}}};
const rules={size:{mode:'parent',scale:[2,.3],lock:false},seed:{mode:'primary',offset:-10},
  pixelRatio:{mode:'primary',scale:[7,2]},pixelSizeMm:{mode:'primary',scale:.25},output:{mode:'parent'},tiling:{mode:'absolute'}};
pair(B+'checkRules',fn=>fn(rules)===rules);
check(B+'checkContext',context);
check(B+'inherit');
check(B+'inherit',{},{},{},{seed:3});
check(B+'inherit',{},rules,context);
check(B+'inherit',settings,rules,context,{seedOverride:11});
check(B+op('inherit'),{settings,rules,context,primary:null});
for(const source of [null,{size:{width:8192,height:8192}},{pixelSizeMm:1e-30},{output:{format:'json',bitDepth:16}},{tiling:{u:'repeat'}}])
  error(B+'resolve',source);
error(B+'checkRules',{output:{mode:'parent',scale:2}});
error(B+'checkRules',{size:{mode:'primary',scale:[0,0]}});
error(B+'checkContext',{parent:{id:'',settings}});
error(B+'inherit',{},rules,{});
const images=original.KIT.procedural.graphImages;
const gray={width:2,height:2,data:Uint8Array.of(1,5,22,33)};
const rgb={width:2,height:2,data:new Uint8Array(12)};
const one=images.declare(gray,{intent:'data',tiling:{u:'wrap',v:'wrap'},materialSeed:0,pixelPitchMm:[1,1]});
const two=images.declare({...gray,data:Float32Array.of(.6,.2,.1,.4)},{intent:'mask'});
const color=images.declare(rgb,{intent:'color'});
for(const source of [one,two,color]){
  check(B+'primaryImage','x',source);
  pair(B+'fit',fn=>{const result=fn(source,{size:{width:2,height:2}});return [result,result===source];});
  check(B+'fit',source,settings);
  check(B+op('imageOutput'),{source,settings});
  check(B+op('inherit'),{settings:{},rules:{size:{mode:'primary'}},context:{},primary:source,primaryId:'input'});
}
error(B+'fit',gray,settings);
error(B+'primaryImage','id',gray);
error(B+op('inherit'),{primary:one,context});
const maps={roughness:one,'mask.rough':two,baseColor:rgb};
const metadata={roughness:{kind:'texture',nested:[1,2,3]}};
const packet=find(C+'pack')(maps,metadata);
for(const name of ['height','roughness','baseColor','normal','flow','mask.x','ao','bad','mask.1']){
  for(const map of [gray,rgb,one,two,color,null,{...gray,channels:0},{...gray,data:[NaN,1,2,3]},{...gray,data:new Float32Array(8)}])
    check(C+'validMap',name,map);
}
for(const value of [packet,{},null,{...packet,channels:{}},{...packet,channels:{ao:{raster:gray,metadata:{v:Infinity}}}}])
  check(C+'valid',value);
pair(C+'pack',fn=>{
  const p=fn(maps,metadata);
  return [p,p.channels.roughness.raster===one,p.channels.roughness.metadata!==metadata.roughness,
    Object.isFrozen(p.channels),original.KIT.procedural.data.isImmutable(p.channels.roughness.metadata)];
});
pair(C+'replace',fn=>{
  const p=fn(packet,{roughness:two,metalness:gray});
  return [p,p.channels.baseColor===packet.channels.baseColor,p.channels.roughness.metadata===packet.channels.roughness.metadata];
});
pair(C+'channel',fn=>fn(packet,'roughness')===packet.channels.roughness);
check(C+op('pack'),{maps,metadata});
check(C+op('channel'),{source:packet,name:'baseColor'});
check(C+op('image'),{source:packet,name:'roughness'});
check(C+op('replace'),{source:packet,maps:{height:gray},metadata:{}});
const base=find(C+'pack')({roughness:one}),layer=find(C+'pack')({roughness:images.declare({...gray,data:Uint8Array.of(55,66,99,7)},{intent:'data'})});
check(C+'layer',base,layer);
check(C+op('layer'),{base,layer,options:{opacity:.5},mask:null});
error(C+'channel',packet,'none');
error(C+'pack',{});
error(C+'pack',{height:one});
error(C+'pack',maps,{height:{}});
error(C+'pack',maps,{roughness:{value:NaN}});
error(C+'replace',{},maps);
error(C+'layer',base,{});
error(C+op('image'),{source:packet,name:'baseColor'});
error(C+op('channel'),{source:packet,name:'roughness'});
assert.deepEqual(covered,new Set(api.keys()));
report();
