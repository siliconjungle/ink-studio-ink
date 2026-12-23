import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/phases.mjs';
import {installPhases} from '../web/portagents.mjs';

const {near,report}=suite('material phase transport'),K=original.KIT,reference=K.world.materialPhases.prepare;
let prepare;
installPhases({ink(name){assert.equal(name,'portagents_phases');return I;},
  load(name){assert.equal(name,'KIT.procedural.data.freeze');return K.procedural.data.freeze;},
  provide(name,fn,{partial}){assert.equal(name,'KIT.world.materialPhases.prepare');assert.equal(partial,false);prepare=fn;}});
function check(expected,actual,name){
  assert.deepEqual(actual,expected,name);near(expected,actual,name,0);
}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const options={size:[4,2,3],cell:.5,origin:[-1,0,-1],profile:{mass:2,capacity:4},dt:.05,
  ground:0,absoluteZero:-273.15,maxTemperature:10000};
const config={material:'water',latentHeat:40,closed:[[1,0]],initial:[
  {at:[0,0],liquid:2,temperature:-12},{at:[1,1],ice:1,temperature:5},{at:[3,1],liquid:3,temperature:80}],
  climate:[{min:[-2,-2],max:[1,1],temperature:12,rate:2},{min:[0,0],max:[2,2],temperature:-40,rate:7}]};
for(const changes of [{},{leveling:0,layer:1,climate:[]},{current:[-3,9],leveling:15},
  {current:[7,-5],depositSpread:0,meltingPoint:3,liquidCapacity:4},{initial:[]}]){
  const settings={...config,...changes},a=reference(settings,options),b=prepare(settings,options);
  for(const k in a)if(typeof a[k]!=='function')check(a[k],b[k],k);
  assert.ok(Object.isFrozen(b.start)&&Object.isFrozen(b.start.ice));
  for(const i of a.sites)check(a.lattice(i),b.lattice(i),'lattice');
  for(const p of [[-1,1,.1],[0,0,0],[3,3,3]])check(a.warm(p,22,.03),b.warm(p,22,.03),'warm');
  let left=a.start,right=b.start,time=0;
  for(const dt of [.05,.125,.01,.04,.5,.002]){
    const ctx={time:time+=dt,dt},previous=structuredClone(right);
    left=a.advance(left,ctx);
    const next=b.advance(right,ctx);
    check(previous,right,'previous field');
    right=next;
    check(left,right,'step');
    a.validate(left);b.validate(right);
    check(a.rows(left),b.rows(right),'occupied cells');
    check(a.totals(left),b.totals(right),'mass and energy');
    const totals=b.totals(right);
    near(changes.initial?0:12,totals.liquidMass+totals.fieldIceMass,'total mass',1e-10);
  }
  if(!changes.initial){
    const x=structuredClone(a.start),y=structuredClone(b.start);
    check(a.extract(x,5),b.extract(y,5),'parcel');check(x,y,'after extraction');
    for(const point of [[100,0,100],[-.25,0,-.75],[.75,0,-.25],[-.25,0,-.25]])
      check(a.deposit(x,point,a.meltEnergy),b.deposit(y,point,b.meltEnergy),'deposit');
    check(x,y,'after deposits');
    x.nextId=y.nextId=Number.MAX_SAFE_INTEGER;
    check(fail(()=>a.extract(x,0)),fail(()=>b.extract(y,0)),'ID limit');
    check(x,y,'mutations on failure');
  }
}
for(const patch of [{closed:[[4,0]]},{initial:[config.initial[0],config.initial[0]]},{climate:[{}]},
  {latentHeat:0},{current:null},{depositSpread:5},{extra:1}]){
  const invalid={...config,...patch};
  check(fail(()=>reference(invalid,options)),fail(()=>prepare(invalid,options)),'invalid config');
}
const a=reference(config,options),b=prepare(config,options);
const typed={...a.start};
for(const key of ['ice','liquid','heat'])typed[key]=Float64Array.from(typed[key]);
const clock={time:.1,dt:.1};
check(a.advance(typed,clock),b.advance(typed,clock),'typed buffers');
for(const mutate of [f=>f.ice[1]=1,f=>f.heat[0]=NaN,f=>f.nextId=0,f=>f.ice.pop(),f=>f.liquid[2]='1',f=>f.heat[2]=1]){
  const field=structuredClone(a.start);mutate(field);
  check(fail(()=>a.validate(field)),fail(()=>b.validate(field)),'invalid saved field');
}
for(const mutate of [f=>f.ice[1]=1,f=>f.ice.pop(),f=>f.ice[2]=2]){
  const field=structuredClone(a.start);mutate(field);
  const ctx={time:1,dt:.05};
  check(fail(()=>a.advance(field,ctx)),fail(()=>b.advance(field,ctx)),'invalid channel');
}
report();
