import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/sediment.mjs';
import {sediment} from '../web/portsocial-sediment.mjs';
const ref=original.KIT.world.sediment,port=sediment(I),s=suite('sediment state and conservative advection');
function run(fn){try{return {value:fn()};}catch(error){return {error:[error.name,error.message]};}}
function check(label,fn){
  const a=run(()=>fn(ref)),b=run(()=>fn(port));
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
  return b.value;
}
const params={width:4,height:3,cellArea:1.3,point:i=>[i%4,Math.floor(i/4)]};
const patch=(value,min=[0,0],max=[3,2])=>({value,bounds:{min,max}});
const config={initial:[patch(.03),patch(.6,[0,1],[2,1])],erodible:[patch(.2),patch(.7,[1,0],[2,1])],
  capacity:.4,maxConcentration:.5,erosion:{rate:.2,threshold:.1},drainFraction:.75};
const elevations=Array.from({length:12},(_,i)=>i*.05);
for(const data of [null,{invalid:true},{erosion:4},{initial:[{}]},{initial:[patch(-1)]},{erodible:[patch(2,[1,0],[0,0])]},
  {capacity:Infinity},{threshold:0},{drainFraction:1.2},{settling:'2'},{erosion:{rate:NaN}}])
  check('config errors',api=>api.create(data,params));
for(const data of [{},config,{...config,settling:0},{...config,erodibleDepth:2,settling:10000}]){
  const state=check('initial',api=>api.create(data,params).boot(elevations));
  for(const modified of [null,state,{...state,datum:[]},{...state,bedrock:[4]},{...state,totals:{}},
    {...state,totals:{...state.totals,initial:999}},{...state,suspended:Array(12).fill(-1)}])
    check('validation',api=>api.create(data,params).validate(modified,elevations));
  for(const cells of [[],[0],[1,2,3],[5,5,5],new Set([2,6,8])]){
    check('feed',api=>api.create(data,params).feed(state,cells,.125));
    check('change',api=>api.create(data,params).edit(state,elevations,elevations.map((x,i)=>i%2?x+.1:x-.6),cells));
  }
}
function simulate(api,data,steps,typed){
  const service=api.create(data,params);
  assert.ok(Object.isFrozen(service));
  const bed=typed?Float32Array.from(elevations):elevations.slice();
  const state=service.feed(service.boot(elevations),[1,7,9],.05);
  const calls=[];
  const engine=service.coupling(state,i=>{
    calls.push(i);return i%2?{erosion:{threshold:.05,rate:.15}}:undefined;
  });
  const history=[engine.dirty()];
  for(const {dt,depth,faces,exits,mx,mz} of steps){
    engine.begin(dt);
    for(const args of faces)engine.face(...args);
    for(const args of exits)engine.exit(...args);
    engine.advect(depth);
    engine.drain(3,.5,1);
    engine.pump(4,7,.4,.8);
    engine.pump(8,8,.1,.8);
    engine.settle(bed,depth,mx,mz,dt,.01);
    const checkpoint=engine.checkpoint(),report=service.report(checkpoint,bed);
    history.push({bed:Array.from(bed),checkpoint:structuredClone(checkpoint),report,dirty:engine.dirty(),
      validation:run(()=>service.validate(checkpoint,bed))});
  }
  return {history,calls};
}
for(const data of [config,{}, {...config,settling:0},{...config,settling:10000}]){
  const array=scale=>Float64Array.from({length:12},()=>s.random()*scale);
  const steps=Array.from({length:12},(_,index)=>({
    dt:[.125,.01,0,.5][index%4],depth:array(1).map((x,i)=>i%4?x:0),mx:array(2),mz:array(.5),
    faces:Array.from({length:11},(_,i)=>[i,i+1,6*s.random()-3]),exits:[[3,.4],[3,.7],[6,1.5]]
  }));
  for(const typed of [false,true]){
    const result=check('water coupling',api=>simulate(api,data,steps,typed));
    assert.ok(result);
    if(!typed)for(const row of result.history.slice(1))assert.ok(!row.validation.error);
  }
}
s.report();
