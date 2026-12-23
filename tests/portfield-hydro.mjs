import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as hydro} from '../build/portfield/hydro.mjs';
import {functions as river} from '../build/portfield/river.mjs';
import * as breach from '../build/portfield/breach.mjs';
import {installHydro} from '../web/portfield-hydro.mjs';
const {near,report}=suite('portfield-hydro');
const api={},ref=original.KIT.procedural.hydrology;
installHydro({compiledModule:()=>breach,ink:k=>({portfield_hydro:hydro,portfield_river:river})[k],load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
const bounds={min:[-2,-9,-2],max:[3,9,4]};
const basin=ref.analyze((x,z)=>Math.sin(x)*Math.cos(2*z)+.1*z,{bounds,cell:.5,lakeAt:(x,z)=>x===0&&z===0?'pool':null});
const queries=[[-2,-2],[1,.7],[2,2],[3,4],[4,4],[1e7,1]];
for(const options of [{},{strength:0},{steps:7,minArea:.2,allow:(x,z,h)=>x<2&&z>-.5&&h>0}]){
  const a=ref.incise(basin,options),b=api.incise(basin,options);
  near(a.depth,b.depth);near(a.elevation,b.elevation);
  for(const p of queries)for(const key of ['height','incision'])near(a[key](...p),b[key](...p));
}
for(const wind of [[1,0],[-1,-1],[-.1,1],[1,-1]])for(const custom of [false,true]){
  const calls=[];
  const opts={wind,waterDistance:custom?(x,z)=>{calls.push([x,z]);return Math.abs(x-z);}:undefined};
  const a=ref.habitat(basin,opts),before=calls.splice(0);
  const b=api.habitat(basin,opts);near(before,calls);near(a.fields,b.fields);
  for(const p of queries)near(a.sample(...p),b.sample(...p));
}
for(const [key,options] of [['incise',{maxWork:1}],['habitat',{wind:[0,0]}],['habitat',{waterDistance:()=>null}]])
  assert.throws(()=>ref[key](basin,options),e=>{assert.throws(()=>api[key](basin,options),{message:e.message});return true;});
const route=original.KIT.procedural.routes.polyline([[0,1,0],[1,.9,0],[1,.8,1],[.1,.6,1],[.1,.4,.2],[-1,.3,.2]]);
for(const options of [{},{amplitude:.3,iterations:0},{amplitude:.21,cutoffDistance:.6,seed:-7},
  {cutoffDistance:.7,iterations:3,allow:(x,y,z)=>x<.8&&z>-.3}]){
  const a=ref.meander(route,options),b=api.meander(route,options);
  near(a.work,b.work);near(a.route.points,b.route.points);
  near(a.cutoffs.map(q=>q.points),b.cutoffs.map(q=>q.points));
}
const ground=(x,z)=>.8+.01*x+.03*z;
for(const options of [{},{waterLevel:y=>y*.98,channelWidth:.15}]){
  const a=ref.corridor([route],ground,options),b=api.corridor([route],ground,options);
  for(const p of [[.1,.4],[.6,.5],[1.52,.3],[-4,0],[.7,1.33]])
    for(const key of ['sample','floodplain','levee','height'])near(a[key](...p),b[key](...p),key);
}
assert.throws(()=>api.meander(route,{maxChecks:1,cutoffDistance:.8}),/comparison budget/);
const depression=ref.analyze((x,z)=>x*x+z*z,{bounds,cell:.5});
const flat=ref.analyze(()=>1,{bounds,cell:.5});
const lake=ref.analyze((x,z)=>x*x+z*z,{bounds,cell:.5,lakeAt:(x,z)=>x===-1?{id:'shore',level:10}:null});
for(const grid of [basin,depression,flat,lake])for(const options of [{},{maxDepth:30},{maxVisits:1},{maxPaths:1},{maxLength:.1}]){
  let a;
  try{a=ref.breach(grid,options);}catch(e){
    assert.throws(()=>api.breach(grid,options),{message:e.message});continue;
  }
  const b=api.breach(grid,options);
  const rows=t=>t.channels.map(({route,...v})=>({...v,points:route?.points??[]}));
  near(a.work,b.work);near(a.elevation,b.elevation);near(rows(a),rows(b));
  for(const p of queries)near(a.height(...p),b.height(...p));
}
report();
