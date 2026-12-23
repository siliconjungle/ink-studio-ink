import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/lighting/schedule.mjs';
import {schedule,relight} from '../web/lighting-schedule.mjs';
import {functions as T} from '../build/lighting/targets.mjs';
import {selectors,rigs} from '../web/lighting-targets.mjs';

const {calls,near,vec,random,report}=suite('Point lighting, daylight and relative splat RGB');
const A=original.KIT.procedural.lightSchedule,B=schedule(I),check=calls(A,B);
check('gain');
for(const daylight of [0,.16,.37,.58,1])check('gain',daylight);
for(const bad of [-1,NaN,Infinity,2,null])assert.throws(()=>B.gain(bad),RangeError);
const lights=Array.from({length:16},(_,id)=>({
  id,p:vec(),radius:random()*4,color:vec(),intensity:id/8,
  normal:id%2?vec():null,schedule:id%3?'dusk':'fixed'
}));
for(const daylight of [0,.4,1])for(const duskOnly of [false,true]){
  const selected=check('select',lights,vec(),{daylight,duskOnly,limit:5});
  for(const light of selected){
    check('contribution',light,...light.p);
    check('contribution',light,...vec());
  }
  check('transfer',selected,...vec());
}
check('transfer',[],0,0,0);
const R=original.KIT.splatRelighting,target=selectors(T),rows=relight(I,target);
const live=rigs(T,target,original.CelestialTracks);
const world={count:8,data:new Float32Array(128)};
for(let i=0;i<8;i++)world.data[i*16+3]=i===2?0:1;
world.data[11]=32;
world.data[27]=256;
const sample=i=>({normal:i===3?null:[0,1,0],position:()=>[0,i===4?-31:i-5,0]});
world.renderMetadata={objects:[null,'wall'],objectIds:[0,0,1,0,1,1,0,0],
  targetIds:[0,0,0,0,0,1,1,0],targets:[null,{tags:['detail']}]};
const authored={...world,relighting:{sun:{direction:[0,1,0]},select:{object:'wall'}}};
const options={relighting:{lights:{blue:{at:[0,1,0],color:'#0044ff',select:{tag:'detail'}}}}};
const expectedRig=R.frame(authored,options),actualRig=live.frame(authored,options);
near(expectedRig,actualRig);
const expectedRows=R.rows(world,expectedRig,sample);
assert.equal(expectedRows[5*4+3],1);
near(expectedRows,rows(world,actualRig,sample));
// A zero-intensity reference retains RGB channels for the reference row sampler.
const rig=R.frame({...world,relighting:{sun:{direction:[0,1,0],intensity:0}}},{
  relighting:{ambient:.8,sun:{direction:[0,1,1],color:'#ffcc00'},strength:.75,
    lights:{key:{at:[0,0,0],range:2,color:'#55ffa0'}}}
});
for(const pose of [null,{x:Array(8).fill(0),y:Array(8).fill(-1),z:Array(8).fill(0),alpha:Array(8).fill(1)}]){
  for(const config of [null,rig,{...rig,strength:0}]){
    const a=new Float32Array(32).fill(-1),b=a.slice();
    const expected=R.rows(world,config,sample,pose,a);
    const actual=rows(world,config,sample,pose,b);
    near(expected,actual);
    near(a,b);
    if(expected)assert.equal(actual,b);
  }
}
report();
