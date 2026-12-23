import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/optics.mjs';
import {functions as sampler} from '../build/portlens/sampler.mjs';
import studio from 'ink-studio';
import {install,installOptics} from '../web/portlens.mjs';

const {near:compareExact,report,vec,number}=suite('Reflection, volume and exposure');
const near=(expected,actual,label)=>compareExact(expected,actual,label,0);
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const O='SceneOptics.',R='KIT.reflection.',P='ReflectionProbes.',D=R+'detail.',X=R+'proxy.';
const api={},pending=new Set();
const cold=new Proxy({}, {get:(_,key)=>()=>assert.fail('Eager Ink operation '+String(key))});
const source={...original,studio},lookup=p=>p.split('.').reduce((v,k)=>v[k],source);
const registrations=new Set();
install({ink:()=>cold,original:lookup,load:lookup,provide(path,fn){
  assert.equal(typeof lookup(path),'function',path);
  assert.equal(typeof fn,'function',path);
  assert(!registrations.has(path),path);
  registrations.add(path);
}});
installOptics({ink:key=>({portlens_optics:I,portlens_sampler:sampler})[key],original:read,provide(path,fn,{partial}){
  assert.equal(typeof read(path),'function');
  assert(!pending.has(path));
  assert.equal(partial,[O+'trace'].includes(path));
  api[path]=fn;
  pending.add(path);
}});
assert.equal(pending.size,26);
function compare(path,run){
  pending.delete(path);
  const a=run(read(path)),b=run(api[path]);
  near(a,b,path);
  return b;
}
const call=(path,...args)=>compare(path,fn=>fn(...args));
function invalid(path,...args){
  let error;
  try{read(path)(...args);}catch(e){error=e;}
  assert(error,path);
  assert.throws(()=>api[path](...args),{name:error.name,message:error.message});
}
for(const prefix of [O,R]){
  invalid(prefix+'plane',{id:'x',normal:[0,0,0]});
  invalid(prefix+'plane',{id:''});
  for(let i=0;i<12;i++){
    const plane=call(prefix+'plane',i?{id:'mirror',at:vec(),normal:vec(),tags:['a'],select:()=>true}:{id:'m'});
    const matrix=i%2?new Float32Array(vec(16)):vec(16);
    call(O+'planeDistance',plane,...vec());
    const copy=call(prefix+'reflectedView',matrix,plane);
    assert.notEqual(copy,matrix);
    call(prefix+'captureView',matrix,plane,plane.at);
    call(prefix+'captureView',matrix,plane,plane.at.map((x,j)=>x+plane.normal[j]));
  }
}
const probe={id:'p',at:[0,0,0],bounds:{min:[-1,-2,-3],max:[1,2,3]}};
for(const prefix of [P,R]){
  call(prefix+'probe',probe);
  const captured=call(prefix+'probe',{...probe,capture:{include:[{object:'lamp'}],exclude:[{material:1}]}});
  assert(Object.isFrozen(captured.capture.include[0]));
  invalid(prefix+'probe',{...probe,capture:{exclude:[{medium:'glass'}]}});
  call(prefix+'probe',{id:'test',at:vec(),size:32});
  invalid(prefix+'probe',{...probe,at:[1,0,0]});
}
call(P+'prepare',[probe]);
call(P+'prepare',false);
invalid(P+'prepare',[probe,probe]);
for(let i=0;i<6;i++)call(P+'view',vec(),i);
compare(P+'sampler',fn=>{
  const cache=new Map(),captures=[];
  const definitions=[{...probe,size:8,bounds:{...probe.bounds,feather:.5}},{id:'free',size:4,at:[0,0,0]}];
  const read=fn(definitions,({size,id},face)=>{
    captures.push([id,size,face]);
    const coverage=Float32Array.from({length:size*size},(_,i)=>i%3===0?.4:1);
    const rgb=Float32Array.from({length:size*size*3},(_,i)=>coverage[Math.floor(i/3)]*(face+1)*(i%7)/48);
    return {w:size,h:size,rgb,coverage};
  },cache);
  const samples=[read.has('free'),read.has('missing'),read('missing'),read('p',[1,1,1]),read('p',[2,0,0])];
  let previous;
  for(const ray of [new Float32Array([.346,.617,-.91]),[1,1,1],[-1,.2,1],[0,1,0],[0,-1,0],[.2,.1,1],[0,0,-1]]){
    for(const depth of [undefined,0,2,4]){
      const detail=depth===undefined?null:{settings:{core:.35,distance:[1,3],stretch:[2,.5],cluster:3},
        depth,pixelAngle:.15,axis:ray,sharp:ray};
      const result=read('p',[.75,0,0],ray,[.2,.5],[1,0,0],detail,depth===4?4:8);
      if(previous)assert.equal(result,previous);
      previous=result;
      samples.push(structuredClone(result),structuredClone(read('free',[0,0,0],ray,[0,0])));
    }
  }
  assert.equal(captures.length,18);
  return {samples,captures,keys:[...cache.keys()]};
});
assert.throws(()=>api[P+'sampler']([{id:'bad',size:4}],()=>({}))('bad',[0,0,0],[1,0,0],[0,0]),RangeError);
invalid(D+'prepare',{distance:[1,1+1e-10]});
call(D+'prepare',false);
for(const detail of [call(D+'prepare',true),call(D+'prepare',{distance:[1,4],rotation:.7}),
  call(D+'prepare',{direction:'surface',cluster:1,distance:[0,2],stretch:[0,0]})]){
  const normal=[0,1,0],tangent=[1,0,0];
  const axis=call(D+'axis',detail,normal,normal,tangent);
  if(!detail.rotation)assert.equal(axis,tangent);
  call(D+'axis',detail,normal,vec(),tangent);
  for(const depth of [0,1,2,4,10]){
    call(D+'weight',detail,depth);
    compare(D+'planar',fn=>{
      const events=[];
      const result=fn(detail,{x:3,y:8,dx:.1,dy:-.4,u:depth,v:depth/2,depth,blur:0,scale:1},
        (...args)=>events.push(['tap',...args]),(...args)=>events.push(['block',...args]));
      return {events,result};
    });
  }
}
for(const along of [0,2])compare(D+'streak',fn=>{
  const taps=[];
  return {result:fn(along,along*2,.7,(...args)=>taps.push(args)),taps};
});
invalid(X+'prepare',{roughness:2});
for(const proxy of [call(X+'prepare',{},.6),call(X+'prepare',{probe:'p',distance:false,roughnessRange:[.8,.8]})]){
  for(const depth of [0,7,9,12,30]){
    call(X+'keep',depth,proxy.distance);
    call(X+'planarWeight',proxy,depth);
  }
}
call(X+'reflected',new Float32Array(vec()),vec());
call(X+'reflected',[1,2],[0,1]);

for(const dir of [0,1e-11,1e-10,-1,1])for(const x of [-1,0,.5,1,2]){
  compare(O+'slab',fn=>{
    const range=new Float32Array([0,Infinity]);
    return {hit:fn(range,x,dir,0,1),range};
  });
}
const volumes=original.SceneOptics.prepareVolumes([
  original.SceneOptics.fog({bottom:-1,top:1,density:.2}),
  original.SceneOptics.box({min:[-2,-2,-2],max:[2,2,2],density:.4}),
  original.SceneOptics.sphere({at:[0,0,0],radius:1,color:'#abcdef'}),
  original.SceneOptics.shaft({from:[0,-2,0],to:[0,2,0],radius:.75})]);
const settings={zones:[{id:'home',min:[-2,-2,-2],max:[2,2,2],fade:.75},
  {min:[0,0,0],max:[3,3,3],fade:0,rain:.5,wind:1}]};
for(const [path,args] of [['SceneExposure.compile',[settings]],['SceneExposure.settings',[settings,true]],
  ['SceneExposure.settings',[null,settings]],['SceneExposure.compile',[{zones:[]}]]]){
  compare(path,fn=>{
    const model=fn(...args);
    assert(Object.isFrozen(model));
    const out=[Object.keys(model),model.rainBlocked?.([-5,2,0],[5,2,0]),model.rainBlocked?.([5,5,5],[6,6,6])];
    for(const x of [-3,-2,-1.75,0,1,2,4]){
      out.push(model.sample(x,x,x),model.inspect(x,0,0),model.fogDistance?.([-5,x,0],[1,0,0],0,10));
    }
    return out;
  });
}
invalid('SceneExposure.compile',{zones:[{}]});
call('SceneExposure.settings',settings,false);
const model=api['SceneExposure.compile'](settings);
assert.equal(api['SceneExposure.compile'](model),model);
for(const [origin,direction] of [[[-4,0,0],[1,0,0]],[[0,-4,0],[0,1,0]],[[9,9,9],[1,0,0]],[[1,1,1],[0,0,-1]]]){
  const {bounds}=compare(O+'rayBounds',fn=>{
    const counters={boundsTests:0};
    return {bounds:fn(volumes,origin,direction,10,counters),counters};
  });
  for(const Type of [Float32Array,Uint8ClampedArray]){
    compare(O+'trace',fn=>fn(volumes,origin,direction,8,new Type(4)));
  }
  for(const opts of [{},{fogScale:0},{rayBounds:bounds,start:1,extinctionOnly:true},{exposure:model}]){
    compare(O+'trace',fn=>{
      const counters={traces:0,boundsCacheHits:0,boundsTests:0,analyticSegments:0};
      const result=new Float64Array(4);
      assert.equal(fn(volumes,origin,direction,8,result,{...opts,counters}),result);
      return {result,counters};
    });
  }
}
call(O+'trace',[],[0,0,0],[1,0,0],1);
assert.deepEqual([...pending],[]);
report();
