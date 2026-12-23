import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/emission.mjs';
import {functions as targets} from '../build/portlens/targets.mjs';
import {installEmission} from '../web/portlens.mjs';
const {near,report}=suite('Emissive finishes');
const api={},pending=new Set(),ref=original.EmissiveFinishes;
installEmission({ink:key=>({portlens_emission:I,portlens_targets:targets})[key],
  original:key=>original[key],provide(path,fn,{partial}){
    const name=path.split('.')[1];
    assert.equal(path,'EmissiveFinishes.'+name);
    assert.equal(typeof ref[name],'function');
    assert.equal(partial,name==='applyGlow');
    assert(!pending.has(name));api[name]=fn;pending.add(name);
  }},original.AreaLights);
function compare(name,run){
  pending.delete(name);
  near(run(ref[name]),run(api[name]),name,0);
}
const call=(name,...args)=>compare(name,fn=>fn(...args));
function invalid(name,...args){
  let error;
  try{ref[name](...args);}catch(e){error=e;}
  assert(error,name);
  assert.throws(()=>api[name](...args),{name:error.name,message:error.message});
}
const profiles=[{id:'glow',select:{object:'bulb'},core:{color:'#ffeedd'},spill:{offset:[0,1,0]},
  glow:{radius:3,small:false}},{id:'neon',select:{object:'stripe'},spill:{at:[2,2,2]},
  glow:{radius:6,scale:2,small:false,color:0}}];
const palette=[0x7733ff];
call('prepare',profiles,palette);
call('prepare',false);
invalid('prepare',[profiles[0],profiles[0]]);
invalid('prepare',[{...profiles[0],glow:{radius:0}}]);
const prepared=api.prepare(profiles,palette);
const data=new Float32Array(16*5);
for(let i=0;i<5;i++)data[16*i+11]=i===3?0:32;
const world={count:5,data,renderMetadata:{objects:['bulb','stripe'],objectIds:[0,0,1,0,1],muteEmission:[0,0,0,0,1]}};
call('bind',prepared,world);
call('bind',[],world);
const binding=api.bind(prepared,world);
call('spillLights',binding,{x:[0,3,1,2,0],y:[1,2,3,0,0],z:[-1,1,0,0,0],alpha:[.5,2,.8,1,1]});
call('spillLights',binding,{x:[0,3,1,2,0],y:[-31,2,3,0,0],z:[-1,1,0,0,0],alpha:[.5,0,0,1,1]});
call('spillLights',null,{});
call('coreRgb',{strength:.4},-1,.7,2);
call('coreRgb',{strength:1.6,color:[1,.5,.1]},.7,.4,1);
const w=16,h=12,n=w*h;
const coverage=new Float32Array(n),slots=new Uint8Array(n),emissionDepth=new Float32Array(n).fill(2);
for(const i of [5,34,75,76,77,103,190]){coverage[i]=.35+i*.003;slots[i]=i%2+1;}
const depth=Float32Array.from({length:n},(_,i)=>i%7?4:1);
const passes={scopedEmission:{coverage,slots},depth,emissionDepth};
for(const alpha of [true,false])for(const layers of [prepared,prepared.map(v=>({...v,glow:{...v.glow,small:{radius:1,strength:.4,belowPixels:100}}}))]){
  compare('applyGlow',fn=>{
    const stats={},frame={w,h,rgb:Uint8Array.from({length:n*3},(_,i)=>i*29),
      ...(alpha&&{alpha:Uint8Array.from({length:n},(_,i)=>i*17)})};
    assert.equal(fn(frame,passes,layers,stats),frame);
    return {frame,stats};
  });
}
call('applyGlow',{w,h},null,[]);
assert.deepEqual([...pending],[]);
report();
