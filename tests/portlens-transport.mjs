import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {original,suite} from './geometry-reference.mjs';
import {functions as transport} from '../build/portlens/transport.mjs';
import {functions as bounce} from '../build/portlens/bounce.mjs';
import {installTransport} from '../web/portlens.mjs';
import {bounce as probeAPI} from '../web/portlens-bounce.mjs';
const {near,report}=suite('Studio probe transport');
const api={},sh=probeAPI(bounce);
const load=p=>p==='BounceProbes'?sh:p.split('.').reduce((v,k)=>v[k],original);
installTransport({ink:key=>{assert.equal(key,'portlens_transport');return transport;},load,provide(path,fn,{partial}){
  const name=path.slice(7);assert(partial);assert.equal(typeof studio[name],'function');api[name]=fn;
}});
const data=new Float32Array(3*16);
for(let i=0;i<3;i++)data.set([0,i===1?-1:1,i*.1,1,1,1,1,0x4080ff,0,0,0,i===2?32:0,0,0,0,1],16*i);
const probes=[{id:'a',at:[0,0,0]},{id:'b',at:[.4,.3,0],radius:1,bounds:{min:[-1,-1,-1],max:[1,1,1],feather:.5}}];
const settings={probes,samples:24,reach:3};
const world={data,count:3,pal:[0xff8040],bounceProbes:settings};
for(const value of [false,{probes:[]},settings,{...settings,cast:{include:[{object:'unused'}]}}]){
  const before=studio.bakeBounceProbes(world,value);
  near(before,api.bakeBounceProbes(world,value),'bake',0);
}
const baked=studio.bakeBounceProbes(world);
near(baked,api.bakeBounceProbes(world),'default',0);
near(baked,api.bakeBounceProbes(world,baked),'already baked',0);
const custom={...baked,probes:baked.probes.map((p,i)=>({...p,
  coefficients:Array.from({length:27},(_,k)=>Math.cos(k+i)*.15),open:Array.from({length:24},(_,k)=>k/24)}))};
const sun={sky:[.4,.5,.6],ground:[.2,.1,.05]};
for(const options of [undefined,{bounceProbes:false},{bounceProbes:true,sun},{bounceProbes:custom,sun},
  {bounceProbes:custom,sun,shotLighting:{bounceEV:1,channels:{sky:{gain:.75},bounce:{gain:1.5}}}}]){
  const a=studio.createBounceProbeSampler(world,options),b=api.createBounceProbeSampler(world,options);
  for(const p of [[0,0,0],[.6,.5,.2],[2.9,0,0],[4,0,0]])for(const n of [[0,1,0],[2,1,-3],[.3,-.6,.1]])
    near(a(p,n),b(p,n),'sample',0);
  assert.throws(()=>b([0,0,0],[0,0,0]),TypeError);
}
assert.throws(()=>api.bakeBounceProbes(world,{...settings,samples:2}),RangeError);
report();
