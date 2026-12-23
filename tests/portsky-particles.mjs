import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/particles.mjs';
import {installParticles} from '../web/portsky.mjs';
const {near,report}=suite('sky particles');
const ref=original.KIT.atmosphere.emitters,actual={};
installParticles({ink:name=>{assert.equal(name,'portsky_particles');return I;},provide(path,fn){
  assert(path.startsWith('KIT.atmosphere.emitters.'));
  actual[path.split('.').at(-1)]=fn;
}});
const source={
  sockets:{arm:{keys:[{at:0,p:[0,0,0]},{at:1,p:[1,1,1],dir:[1,.5,0]}]},fixed:{p:[1,0,0]}},
  emitters:['smoke','spray','steam','fog'].map((preset,i)=>({
    preset,id:preset+'雲🌧',seed:i===1?-5:undefined,
    socket:['arm','fixed',{entity:'a',socket:'b',dir:[1,1,1]},'trail'][i],
    life:{rate:5,lifetime:[.6,1.3],end:1.5},
    motion:{sourceRadius:i*.25,wind:.35},style:{emissive:i%2===0}
  }))
};
function capture(api,name,args){
  const p=api[name](...args);
  if(!p)return null;
  assert.equal(api.compile(p),p);
  assert(Object.isFrozen(p)&&Object.isFrozen(p.targets));
  const calls=[];
  const frames=[0,.01,.35,.8,1.4,1.9,3].map(time=>{
    const f=p.frame(time,{
      volumes:time!==.8,
      socket:(target,birth)=>{calls.push([target,birth]);return {p:[birth,0,0]};},
      travel:(origin,birth,t)=>{calls.push([origin,birth,t]);return [.1*t,-.3];}
    });
    const rows=new Float32Array((f.count+2)*16).fill(-3),ids=new Float64Array(f.count+2);
    assert.equal(f.write(rows,1,ids),rows);
    if(f.count)assert.throws(()=>f.write(new Float32Array(0)),RangeError);
    return [rows,ids,f.volumes.map(({field,...rest})=>{
      const {min,max}=field.bounds;
      assert(Object.isFrozen(field)&&Object.isFrozen(min));
      const values=[0,.2,.4,.5,.6,.8,1,2].map(t=>field.sample(...min.map((n,i)=>n+t*(max[i]-n))));
      return [rest,field.bounds,values,field.sample.length];
    })];
  });
  return [p.lifetime,p.targets,calls,frames];
}
for(const name of ['compile','settings']){
  assert.equal(actual[name].length,ref[name].length);
  for(const args of [[source],[{emitters:[]}],...(name==='settings'?[[source,false],[false,source],[source,true]]:[])]){
    near(capture(ref,name,args),capture(actual,name,args),name,0);
  }
  for(const value of [{},{emitters:[{}]},{emitters:[source.emitters[0],source.emitters[0]]},
    {emitters:[{...source.emitters[0],life:{rate:4096}}]}]){
    assert.throws(()=>ref[name](value),e=>{
      assert.throws(()=>actual[name](value),{name:e.name,message:e.message});
      return true;
    });
  }
}
for(const time of [9.9,10.1,1000.9,1e9]){
  const spec={sockets:{fixed:{p:[0,0,0]}},emitters:[{preset:'spray',id:'rain',socket:'fixed',life:{rate:10,lifetime:[1,1]}}]};
  const rows=api=>{
    const frame=api.compile(spec).frame(time);
    return frame.write(new Float32Array(frame.count*16));
  };
  near(rows(ref),rows(actual),'serial digits',0);
}
const duplicates={emitters:['a','b','a','a'].map((socket,i)=>({socket,id:String(i),preset:'smoke'}))};
near(ref.compile(duplicates).targets,actual.compile(duplicates).targets,'shared target order',0);
report();
