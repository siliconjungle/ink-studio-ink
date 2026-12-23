import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/area.mjs';
import {functions as P} from '../build/portlens/project.mjs';
import {functions as C} from '../build/portlens/cookies.mjs';
import {cookies} from '../web/portlens-cookies.mjs';
import {installArea} from '../web/portlens.mjs';
const {near,report}=suite('AreaLights and lightEmitters');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},pending=new Set();
const A='AreaLights.',K='KIT.lightEmitters.';
installArea({ink:name=>({portlens_area:I,portlens_project:P})[name],original:read,
  provide(path,fn,{partial}){
    assert.equal(typeof read(path),'function');
    assert.equal(partial,false);
    assert(!pending.has(path));
    api[path]=fn;pending.add(path);
  }},cookies(C,P,original.LightCookies));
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
const base={at:[0,0,2],normal:[0,0,-1],size:[2,1],id:'key',sampleGrid:3,shadowSteps:5};
const raw=[base,{...base,id:'disk',shape:'disk',at:t=>[t,1,3],normal:[.3,-.2,-1]},
  {...base,id:'line',shape:'line',intensity:t=>t+1}];
for(const path of [K+'prepare',A+'prepare']){
  call(path,raw,{time:.25});
  call(path,false);
  invalid(path,[base,base]);
  invalid(path,[{...base,up:base.normal}]);
  call(path,[{...base,color:'#010a0b',normal:[0,1,0],sampleGrid:8}]);
  invalid(path,[{...base,normal:[0,0,0]}]);
}
call(K+'rectangle',base);
call(K+'disc',base);
for(const to of [[1,2,3],[0,1,0]])call(K+'line',{from:[0,0,0],to,id:'strip'});
invalid(K+'line',{from:[0,0,0],to:[0,0,0]});
invalid(K+'line',{from:[0,0,0],to:[0,1,0],normal:[0,1,0]});
const cookie=original.LightCookies.pattern({width:4,height:3,filter:'linear',pattern:'checker'});
const definitions=[...raw,{...base,id:'pattern',cookie}];
call(K+'report',definitions,{time:.3});
compare(K+'follow',fn=>{
  const graph={toWorld:(node,[x,y,z])=>[1+x*2+y,y*3+z+.5,z-x*.2]};
  const f=fn(graph,'root',{at:t=>[t,1,2],normal:t=>[t,.4,.2]});
  return [f.at(.4),f.up(0),f.normal(.4)];
});
assert.throws(()=>api[K+'follow']({toWorld:()=>[1,2,3]},'root',{}).normal(0),RangeError);
const lights=api[A+'prepare'](definitions,{time:.3});
for(const light of lights)call(A+'transmission',light,[0,0,0]);
for(const volume of [true,false])for(const shadow of [true,false]){
  compare(A+'evaluate',fn=>{
    const out=new Float32Array(3),calls=[];
    const specular={out:new Float64Array(3),roughness:.35,strength:.5,view:[0,0,1]};
    const result=fn(lights,[.12,.05,0],[0,0,1],out,{volume,anisotropy:.3,specular,
      incidence:(_,n)=>n*.8,visibility:n=>n*.95,contribution:light=>light.id==='disk'?.7:1,
      shadow:shadow?(origin,direction,stop,light)=>{calls.push([origin,direction,stop,light.id]);return direction[0]<0;}:null});
    assert.equal(result,out);
    return [result,specular.out,calls];
  });
}
call(A+'evaluate',lights,[0,0,100],[0,1,0]);
const source={bounds:{min:[-1,-1,-1],max:[1,1,1]},distance:(x,y,z)=>Math.hypot(x,y,z)-.8,
  rows:new Map([[0,[[0,1,[1,2,3]]]]]),shadowGeometry:'caster'};
for(const flag of [0,1,512,32768]){
  const data=new Float32Array(16);
  data.set([1,2,3,1]);data[11]=flag;
  call(A+'staticSources',{data,count:1,renderSdfs:[source],brickSnapshot:{assets:{shadow:'retained'}}},data,undefined,['extra']);
}
for(const x of [0,.8,1,2])for(const stop of [1,5])call(A+'occludes',[source],[x,0,-3],[0,0,1],stop);
call(A+'occludes',[{...source,accepts:()=>false}],[0,0,0],[1,0,0],1);
call(A+'shadowField',[source,{...source,distance:()=>.4,accepts:x=>x>0}],{resolution:8});
call(A+'shadowField',[]);
call(A+'shadowField',[{...source,distance:()=>NaN}],{resolution:8});
const longData=new Float32Array(16*513);
for(let i=0;i<513;i++)longData[i*16+3]=1;
const longSource={...source,rows:new Map([[0,[[0,513,new Float32Array(513*3)]]]])};
call(A+'staticSources',{count:513,data:longData,renderSdfs:[longSource]});
call(A+'staticSources',{count:513,data:longData,renderSdfs:[longSource],back:[512]});
invalid(A+'shadowField',[],{resolution:3});
assert.deepEqual([...pending],[]);
report();
