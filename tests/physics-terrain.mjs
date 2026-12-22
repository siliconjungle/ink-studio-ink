import assert from 'node:assert/strict';
import {KIT,suite,benchmark} from './physics-reference.mjs';
import {math} from '../web/geometry.mjs';
import {functions as numeric} from '../build/geometry/math.mjs';
import {functions} from '../build/physics/terrain.mjs';
import {noise,basins,biomes} from '../web/physics-terrain.mjs';

const {near,report,number,vec}=suite('physics-terrain');
const host={...math(numeric),procedural:KIT.procedural};
const systems=[KIT.procedural,{fields:noise(functions),basins:basins(functions,host),biomes:biomes(functions,host)}];
for(const dimension of [2,3,4])for(const algorithm of ['simplex','periodic'])for(const seed of [0,-31,4294967295]){
  const periods=[7,11,null,9].slice(0,dimension);
  const runs=systems.map(p=>p.fields[algorithm]({dimension,periods,seed}));
  for(let i=0;i<55;i++){
    const point=i<3?new Array(dimension).fill([0,.5,-1][i]):vec(dimension,i%2?25:1e8);
    near(...runs.map(r=>r.sample(...point)),algorithm+' sample '+dimension,1e-11);
    near(...runs.map(r=>r.gradient(...point)),algorithm+' derivative '+dimension,1e-11);
    if(algorithm==='periodic'){
      const [x,...other]=point;
      near(runs[1].value(...point),runs[1].value(x+7,...other),'repeat',1e-11);
    }
  }
}
const bounds={min:[-3,-1,-3],max:[3,2,3]};
const base={height:(x,z)=>.03*x+.1*z,normal:()=>[0,1,0],inside:()=>true,bounds};
const cuts=systems.map(p=>p.basins.surface(base,(x,z)=>Math.hypot(x,z)-1.7,{level:-.15,shore:.64}));
const scene=systems.map(p=>p.biomes.create({fallback:'hill',
  regions:[{bounds,id:'lake',weight:(x,y,z)=>Math.max(0,1-Math.hypot(x,z)*.42)},
    {bounds,id:'bank',biome:'hill',weight:.31},{bounds,id:'wetland',weight:(x,y,z,t,c,m)=>m.kind==='water'?.87:0}],
  media:[{bounds,id:'water',kind:'water',surface:.11,current:()=>[.23,0,-.1]},
    {bounds,id:'bridge',kind:'air',priority:1,sdf:(x,y,z)=>Math.abs(z)-.14}],
  solid:(x,y,z)=>y+.4,conditions:(x,y,z,t)=>({temp:20-.72*y,day:t})}));
for(let i=0;i<520;i++){
  const x=number(2.2),z=number(2.2),y=number(.7);
  near(...cuts.map(c=>[c.sample(x,z),c.normal(x,z),c.distanceScale()]),'basin');
  near(...scene.map(p=>[p.sample(x,y,z,i),p.mediumAt(x,y,z,i),p.inspect(x,y,z,i)]),'biome');
}
for(const p of systems){
  assert.throws(()=>p.fields.simplex({dimension:5}),/two to four/);
  assert.throws(()=>p.fields.periodic({periods:[0,1,2]}),/periods/);
  assert.throws(()=>p.fields.periodic().sample(1,2,Infinity),/finite/);
  assert.throws(()=>p.basins.parameters({depth:0}),/finite/);
  assert.throws(()=>p.biomes.create({regions:[{id:'x',bounds,weight:2}]}),/weight/);
}
report();
for(const algorithm of ['simplex','periodic'])benchmark(algorithm+' terrain derivatives',
  k=>systems[k].fields[algorithm]({seed:47}),(f,i)=>f.sample(.08*i,1,.17*i),240);
benchmark('carved shoreline',k=>cuts[k],(s,i)=>s.normal(i*.01,1),300);
benchmark('biome sampling',k=>scene[k],(s,i)=>s.sample(i*.01,0,1,i),300);
