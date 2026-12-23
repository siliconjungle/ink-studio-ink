import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/quality.mjs';
import {installQuality} from '../web/portlens.mjs';
const {near,report}=suite('Pass quality and shadow art');
const api={passQuality:{},shadowArt:{}},load=p=>p.split('.').reduce((o,k)=>o[k],original);
installQuality({ink:k=>{assert.equal(k,'portlens_quality');return I;},load,provide(path,fn,{partial}){
  const [,group,key]=path.split('.');
  assert.equal(partial,['passQuality.prepare','passQuality.planRows','shadowArt.allows','shadowArt.bind'].includes(group+'.'+key));
  api[group][key]=fn;
}});
const count=130,world={count,data:new Float32Array((count+13)*16),opticalSplats:new Float32Array(count*12),
  renderMetadata:{targetIds:Uint16Array.from({length:count},(_,i)=>1+i%3),
    targets:[null,{object:'hill',castsShadow:false},{object:'wall'},{object:'actor',tags:['hero']}]},
  effectParticles:[{first:14,count:8}],fallingSnowRanges:[{first:60,end:63}],paintCorrections:{marker:44}};
for(let i=0;i<count;i++){
  world.data[16*i+3]=i%12?1:.5;
  world.data[16*i+11]=[0,0,2,0,3,0,256,0,6,0,0,0,0][i%13];
  world.data[16*i+7]=i;
}
world.data[16*10+14]=44;world.opticalSplats[12*21+3]=1;
function run({passQuality:q,shadowArt:s}){
  const calls=[];
  for(const settings of [false,{}, {reflections:{secondaryScale:.3}},
    {background:{select:[{object:'hill'},{object:'wall'}],retain:.125},preserve:[{tag:'hero'}],
      particles:{retain:.35},reflections:{primary:['b'],secondaryScale:.4,maxSecondary:1}},
    {particles:{retain:0,select:[{object:'wall'}]}}]){
    const plan=q.prepare(settings);
    calls.push(plan,q.planRows(world,plan),q.planRows(world,plan,{count:count+13,protection:null}),
      [...(q.reflectionPlan(plan,['a','b','c','d'])??[])],
      q.prioritize(plan,{particleRetain:.6,subjects:[{object:'wall'}]}));
  }
  for(const settings of [undefined,{}, {ramp:[0,.5,1],small:{belowPixels:3,strength:.3,ramp:[.1,.3,.7,1]},
    receive:{include:[{object:'actor'}]},cast:{exclude:[{tag:'hero'}]}}]){
    const art=s.prepare(settings);calls.push(art);
    for(const value of [-2,0,.15,.25,.88,1,2])calls.push(s.transfer(art,value),s.transfer(art,value,true),s.small(art,value));
    for(const mode of ['cast','receive']){
      const f=s.bind(art,world,mode);
      calls.push(s.allows(art?.[mode],{object:'actor',tags:['hero']}),f&&Array.from({length:count},(_,i)=>f(i)));
    }
  }
  const source={...world,shadowLod:new Float32Array(count*6),pix:new Float32Array(count*8).fill(1),
    fine:new Float32Array(count*12).fill(1),surfaceData:new Float32Array(count*8).fill(1)};
  for(let i=0;i<count;i++)source.shadowLod.set([.5,i%2?i:23,22,42,11,5],i*6);
  assert.equal(s.frame(source,.5),source);
  const frame=s.frame(source,.51);
  calls.push(frame.data,frame.pix,frame.fine,frame.surfaceData);
  return calls;
}
near(run(original.KIT),run(api),'quality',0);
for(const [name,bad] of [['shadowArt',{cast:{include:[{medium:'bad'}]}}],['shadowArt',{ramp:[1,.2]}],
  ['passQuality',{background:{retain:.5}}],['passQuality',{reflections:{primary:['a','a']}}]]){
  assert.throws(()=>original.KIT[name].prepare(bad),e=>{
    assert.throws(()=>api[name].prepare(bad),{name:e.name,message:e.message});return true;
  });
}
for(const {shadowArt:s} of [original.KIT,api]){
  const target={object:'wall',get tags(){throw Error('unreachable selector');}};
  assert.equal(s.allows({include:[{object:'wall'},{tag:'hero'}]},target),true);
  assert.equal(s.allows({include:[],exclude:[{tag:'hero'}]},target),false);
}
report();
