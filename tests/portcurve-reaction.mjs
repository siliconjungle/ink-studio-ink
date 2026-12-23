import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/reaction.mjs';
import {installReaction} from '../web/portcurve-reaction.mjs';

const {near,report}=suite('Gray–Scott grid and surface');
const before=original.KIT.procedural.growth,after={};
installReaction({ink:key=>{assert.equal(key,'portcurve_reaction');return I;},
  provide(path,fn){
    assert(path.startsWith('KIT.procedural.growth.'));
    const key=path.split('.').at(-1);
    assert.equal(fn.length,before[key].length);
    after[key]=fn;
  }});
function compare(key,...args){
  const a=before[key](...args),b=after[key](...args);
  assert(Object.isFrozen(b)&&Object.isFrozen(b.work));
  for(const name of ['work','width','height','u','v'])near(a[name],b[name],key+'.'+name,0);
  if(a.sample)for(const [x,y] of [[0,0],[1,2],[-1,0],[.5,0],[b.width-1,b.height-1]])near(a.sample(x,y),b.sample(x,y),'sample',0);
}
const grid='grayScottGrid',surface='grayScottSurface';
for(const steps of [0,1,6,13])for(const wrap of [false,true]){
  compare(grid,{width:6,height:7,steps,wrap,seed:-13});
  compare(grid,{width:3,height:4,steps,wrap,mask:(x,z)=>x!==z,spots:[0,4,5,8],seed:9});
  compare(grid,{width:4,height:5,steps,wrap,mask:(x,z)=>x!==z,initial:([x,z])=>[x/5,z/10],
    feed:([x])=>x*.05,kill:(p,i)=>i*.01});
}
const points=[[0,0,0],[0,0,1],[0,1,0],[1,0,0],[0,2,1]];
const links=[[0,1],[1,2,2],[3,2,.5],[1,0,3],[2,0,1.25]];
for(const steps of [0,1,12]){
  compare(surface,points,links,{steps});
  compare(surface,points,[],{steps,spots:[1,2],dt:.5});
  compare(surface,points,links,{steps,initial:(p,i)=>[1-i*.1,.1*i],du:.12,dv:.3});
}
for(const [key,args] of [[grid,[{}]],[grid,[{width:3,height:3,steps:2,maxWork:1}]],
  [grid,[{width:4,height:3,initial:()=>[1,3]}]],[surface,[[],[]]],[surface,[points,[[1,1]]]],
  [surface,[points,links,{steps:1.2}]],[surface,[points,links,{spots:[9]}]]]){
  assert.throws(()=>after[key](...args),e=>{assert.throws(()=>before[key](...args),{name:e.name,message:e.message});return true;});
}
report();
