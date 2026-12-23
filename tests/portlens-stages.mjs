import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as stages} from '../build/portlens/stages.mjs';
import {functions as core} from '../build/portlens/core.mjs';
import {functions as scalar} from '../build/portlens/scalar.mjs';
import {functions as targets} from '../build/portlens/targets.mjs';
import {installStages} from '../web/portlens.mjs';
const {near,report}=suite('Render stages and cross-backend frame contract');
const api={},lookup=p=>p.split('.').reduce((v,k)=>v[k],original),pending=new Set();
const loaded=new Set();
installStages({load:path=>{loaded.add(path);return lookup(path);},ink:key=>({stages,core,scalar,targets})[key.slice(9)],original:lookup,provide(path,fn){
  assert.equal(typeof lookup(path),'function');assert(!pending.has(path));pending.add(path);api[path]=fn;
}});
assert.equal(pending.size,23);
const S='RenderStages.',C='KIT.renderContract.';
function check(key,run){
  pending.delete(key);
  const expected=run(lookup(key));
  near(expected,run(api[key]),key,0);
}
const call=(key,...args)=>check(key,f=>f(...args));
function bad(key,...args){
  let error;
  try{lookup(key)(...args);}catch(e){error=e;}
  assert(error,key);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
for(const name of ['frame','lit','material','palette'])call(S+'stage',name);
bad(S+'stage','raw');bad(S+'stage',42);
call(S+'blend');call(S+'blend',{weight:.25,order:-3});bad(S+'blend',{weight:Infinity});
for(const value of [[.4,.5,1],0,'#0012FF'])call(S+'albedo',value,[0x123456]);
bad(S+'albedo',[1,2,3]);call(S+'albedo','warm.highlight',[0xff0000,0xffddcc],{warm:[0,1]});
const color=[.2,.9,.23],paint=[.5,.7,.3];
const stack={name:'lit',stack:{name:'test',sample:([a,b,c])=>[c,a,b]},mask:s=>s.amount,weight:.85,stackAmount:.75};
const policy={name:'palette',weight:1,stackAmount:.5,palette:{packed:[0,0xffffff],swatches:[[0,0,0],[1,1,1]],
  index:([a],x,y,dither)=>Number(dither?x>y:a>.5)}};
const sample={amount:.8};
for(const dither of ['object','world','screen','view']){
  const rule={...policy,palette:{...policy.palette,anchor:{dither,origin:[0,0,0],spacing:.2}}};
  const s={position:[1,.4,0],worldPosition:[.3,.2,.4],ditherView:(x,y,z)=>[z,x+y]};
  call(S+'quantize',[rule],color,1,2,s);call(S+'trace',[rule],color,s);
}
call(S+'apply',[{...stack,stack:{sample:()=>new Float32Array([.4,.2,.3])}}],color,sample);
for(const rules of [[],[stack],[policy],[stack,policy],[{...policy,weight:.99}]]){
  for(const s of [null,sample]){
    call(S+'describe',stack,s);
    call(S+'apply',rules,color,s);
    call(S+'trace',rules,color,s,[1,2]);
    call(S+'quantize',rules,color,3,2,s);
    for(const ref of [undefined,0,0x02aa99])check(S+'material',fn=>{
      const visits=[],painted=[],steps=[];
      const out=fn(rules,color,ref,s,steps,(rule,w,a)=>visits.push([rule.name,w,a]),painted);
      return {out,painted,visits,steps};
    });
  }
}
for(const base of [[0,0,0],color,[1,0,.01],[.04,.4,1]]){
  call(S+'repaint',color,base,paint);assert.equal(api[S+'repaint'](color,base,base),color);
}
const palette=['#000000','#ffffff'],entries=[{stage:'palette',palette:{palette},order:-3,weight:.5}];
const summary=r=>[r.name,r.order,r.weight,r.palette.packed,r.palette.index(color,1,2)];
check(S+'prepare',fn=>fn(entries).map(summary));
const hueEntry={stage:'lit',stack:{name:'wheel',steps:[{type:'hue',degrees:35}],amount:.7}};
check(S+'prepare',fn=>fn([hueEntry]).map(r=>[r.weight,r.stackAmount,r.stack.sample(color)]));
check(S+'apply',fn=>{
  const events=[];
  const result=fn([stack,policy],color,sample,(r,w,a)=>events.push([r.name,w,a]),
    (r,input,index,trace,amt)=>events.push([r.name,input,index,trace,amt]));
  return {events,result};
});bad(S+'prepare',[{}]);
check(S+'optics',fn=>{
  const o=fn([{palette,select:{tag:'hero'}}]),target={tags:['hero']};
  return [o.palettes,o.matching(target).map(summary),o.transform(target)?.(color)];
});
const world={cam:{dist:4},radius:5,count:2,pal:[0,0xffffff],look:{renderStages:entries,pixel:true}};
const plan=p=>[p.owner,p.post,p.outputPalettes,p.at(-1).palette.map(summary),p.at(1).palette.map(summary)];
check(S+'plan',fn=>plan(fn(world)));call(S+'plan',{});
check(S+'finish',fn=>{
  const rgb=new Uint8Array([15,10,255,0,0,0,220,5,20]),before=rgb.slice(),grade=rgb.slice(),events=[];
  const frame=fn({w:3,h:1,rgb},{outputPalettes:[0,0xffffff],at:i=>i<0?{}:{frame:[stack],palette:[policy]}},
    {splatId:[1,0,2]},1,p=>(r,w,a)=>events.push([p,r.name,w,a]),null,undefined,null,before,null,grade);
  return {frame,before,grade,events};
});
for(const frame of [{},{t:1},{time:2,skyTime:4},{take:1,timeDomains:{frame:f=>({time:f.time??7})}}])call(C+'options',world,frame);
bad(C+'options',world,{take:2});bad(C+'options',world,{time:NaN});
call(C+'options',world,{take:2},()=>({time:4}));
for(const frame of [{},{t:.19999999998,stepAnimation:true},{time:-.73,skyTime:.58,artDirection:{cadence:{scene:7,environment:3,water:5,rain:4}}}])
  call(C+'clock',world,frame);
call(C+'palette',world,{});call(C+'palette',world,{tone:'stipple'});
check(C+'stagePlan',fn=>plan(fn(world,{},1)));call(C+'stagePlan',world,{raw:true},1);
const heavy={...world,pal:Array(65).fill(0),fine:true,surfaceDecals:true,water:{count:1},bounceProbes:[],
  look:{...world.look,livePixelBoundaries:true,renderStages:[{stage:'frame',mask:{}}]},
  atmosphere:[{type:'field',id:'a'},{type:'fog',lit:true,depthBand:1},{type:'box',density:0}]};
for(const w of [{},world,heavy,{surfaces:[{settings:{layers:{foo:{stage:'material'}}}}]}]){
  for(const frame of [{},{raw:true},{renderStages:false},{surfaceDecals:false,water:false,shutter:true,deepComposite:true,motionalCoverage:true}]){
    for(const k of ['compatibility','review','hasStages'])call(C+k,w,frame);
  }
}
call(C+'review',{atmosphere:[{type:'fog'}],volumeCutouts:{zones:[]}});
call(C+'requirePortable',{},{});bad(C+'requirePortable',heavy,{});
for(const raw of [true,false])call(C+'describe',world,{width:320,height:240,time:.4,raw});
for(const rules of [{},{material:[policy]},{lit:[{...stack,mask:null}]}])check(C+'materialData',fn=>{
  const src=new Float32Array(48).fill(0x33ff00);
  const out=fn({at:()=>rules},{count:2,materialAlbedo:[0x112234,0]},src);
  return {out,src,same:src===out};
});
for(const service of ['PixelLook','ColorStack','ArtStability','ArtDirection'])assert(loaded.has(service));
assert.equal(pending.size,0);report();
