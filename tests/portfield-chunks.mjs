import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as chunks} from '../build/portfield/chunks.mjs';
import {functions as realizer} from '../build/portfield/realizer.mjs';
import {installChunks} from '../web/portfield-chunks.mjs';
const {near,report}=suite('portfield-chunks');
const api={},ref=original.KIT.procedural.chunks;
installChunks({ink:k=>({portfield_chunks:chunks,portfield_realizer:realizer})[k],load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
function compare(a,b,key,...args){
  let value;
  try{value=a[key](...args);}catch(e){assert.throws(()=>b[key](...args),{name:e.name,message:e.message});return;}
  const out=b[key](...args);
  near(value,out,key);
  if(value&&typeof value==='object')assert.equal(Object.isFrozen(out),Object.isFrozen(value));
}
for(const dimensions of [2,3]){
  const options={dimensions,size:.1,origin:[.02,-.3,.25].slice(0,dimensions)};
  const a=ref.grid(options),b=api.grid(options);
  for(const id of [-10,-2,0,7]){
    const p=Array(dimensions).fill(id);
    compare(a,b,'bounds',p);
    const {min,max}=a.bounds(p);
    for(const q of [min,max,p,p.map(()=>1e30)])compare(a,b,'index',q);
    compare(a,b,'cover',{min,max});
    compare(a,b,'cover',{min,max:max.map(v=>v+.3)});
    compare(a,b,'cover',{min,max:max.map(v=>v+.3)},{limit:2});
    compare(a,b,'key','world',p);
    compare(a,b,'address',a.key('world',p));
  }
}
const v=ref.visibility,right=[1,0,0],up=[0,1,0],back=[0,0,1];
for(const ortho of [false,true]){
  const options={eye:[1,2,5],right,up,back,ortho,aspect:1.2,tangent:.7,pixelHeight:720};
  compare(v,api,'camera',options);compare(v,api,'camera',{...options,up:right});
  const c=v.camera(options);
  for(const window of [v.screen,[0,.5,-.2,.8]]){
    compare(v,api,'frustum',c,window,{normal:right,origin:up});
    for(const x of [-8,-1,0,1,2,5,7]){
      const b={min:[x,0,-2],max:[x+1,3,2]};
      compare(v,api,'bounds',b);
      compare(v,api,'visible',b,v.frustum(c,window));
      compare(v,api,'projected',b,c,window);
      compare(v,api,'distance',b,c.eye);
      compare(v,api,'aperture',c,{camera(){},from:{normal:back,right,up,origin:[x,2,0]},to:{},halfWidth:1.5,halfHeight:1});
    }
  }
}
compare(v,api,'bounds',{min:[1,0,0],max:[0,0,0]});
compare(v,api,'aperture',{},null);
async function run(source){
  const calls=[],patches=[];
  let finish;
  const chunks=source.create({preview:({key,input},{previous,quality,previousQuality,signal})=>{
    calls.push([key,previous??null,quality,previousQuality??null,signal.aborted]);
    if(input==='slow')return new Promise(resolve=>{finish=resolve;});
    if(input==='fail')throw Error('build failed');
    return input;
  }});
  const a={key:'a',input:1,revision:1,dependencies:['y','x','y'],bounds:{min:[0,0,0],max:[1,1,1]}};
  const b={key:'b',input:2,revision:'1'};
  patches.push(await chunks.update([b,a],{quality:'preview'}),await chunks.update([a,b]));
  const fork=chunks.fork();
  patches.push(await chunks.update([a,b],{quality:'preview',changedIds:['missing']}));
  const pending=chunks.update([{...a,input:'slow'},b],{changedIds:['x']});
  assert.ok(chunks.cancel());finish(4);assert.equal(await pending,null);
  patches.push(await chunks.update([b,a]),await chunks.update([a,b],{regions:[{min:[1,1,1],max:[2,2,2]}]}));
  await assert.rejects(chunks.update([{...a,input:'fail'}],{changedIds:['a']}),/build failed/);
  patches.push(await chunks.update([a]),await fork.update([b]));
  patches.push(await chunks.update([{...a,revision:'1'}]),await chunks.update([]));
  const dirty=Array.from({length:4096},(_,i)=>'dep'+i);
  await assert.rejects(chunks.update([{...a,input:'fail'}],{changedIds:dirty}),/build failed/);
  patches.push(await chunks.update([a,b],{changedIds:['other']}));
  const abort=chunks.update([{...a,input:'slow'},b],{changedIds:['a']});
  const latest=chunks.update([a,b]);
  finish('stale');
  assert.equal(await abort,null);
  patches.push(await latest);
  assert.equal(chunks.cancel(),false);
  assert.equal(chunks.get('missing'),null);
  await assert.rejects(chunks.update([a,a]),/unique/);
  return {calls,patches,entries:fork.entries()};
}
near(await run(ref),await run(api));
report();
