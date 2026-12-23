import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as streets} from '../build/portcurve/streets.mjs';
import {functions as strips} from '../build/portcurve/strips.mjs';
import {installStreets} from '../web/portcurve.mjs';

const {near,report,vec}=suite('street tensors, road graphs, landings and clipped strip joins');
const ref=original.KIT.procedural.routes,api={};
installStreets({ink:k=>({portcurve_streets:streets,portcurve_strips:strips})[k],
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    const k=path.split('.').pop();
    assert.equal(path,'KIT.procedural.routes.'+k);
    assert(!api[k]);
    assert.equal(fn.length,ref[k].length);
    api[k]=fn;
  }});
assert.equal(Object.keys(api).length,7);
const compare=(name,...args)=>near(ref[name](...args),api[name](...args),name,0);
const ring=[[-1,-1],[1,-1],[1,1],[-1,1]];
for(const p of [[0,0],[2,0],[-1,0],[0,2],[0,-2],[1,.2],...Array.from({length:30},()=>vec(2,2))]){
  compare('stripFootprint',[0,0],p,.7,.1);
  for(const maxArcAngle of [Math.PI/64,.35,Math.PI]){
    const run=lib=>{
      const join=lib.stripJoin([-1,0],[0,0],p,.3,{maxArcAngle});
      if(!join)return null;
      const all=[join.exterior];
      for(const polygon of [ring,ring.map(([x,y])=>[x-5,y]),ring.map(([x,y])=>[x,y+5])]){
        for(const side of ['incoming','outgoing']){
          const clipped=join.clip(polygon,side);
          all.push([clipped,clipped===polygon,clipped.map(q=>polygon.indexOf(q))]);
        }
      }
      assert.throws(()=>join.clip(ring,'invalid'));
      return all;
    };
    near(run(ref),run(api),'stripJoin',0);
  }
}
const bounds={min:[-4,-4],max:[4,4]},samples=Array.from({length:25},()=>vec(2,3));
const route=({route,...row})=>({...row,points:route.points,length:route.length});
for(const specs of [[{}],[{type:'radial',origin:[.3,-.7],radius:2.5,falloff:.8}],
  [{type:'ring',strength:.3},{type:'grid',angle:.37},{type:'radial',origin:[1,0],radius:3}]]){
  function run(lib){
    const field=lib.tensor(specs,{fallback:.42});
    const data=[[0,0],[.3,-.7],...samples].map(p=>field.sample(...p));
    const options={bounds,height:(x,z)=>x*.08+z*.1,mask:(x,z)=>x+z<5,length:3};
    const paths=lib.followTensor(field,[[0,0],{id:'a',point:[1,1],family:'minor'}],options);
    const seeds=[{point:[-1,0],angle:.2},{point:[1,-2],angle:1.5}];
    const roads=[1,80000].map(maxChecks=>{
      const result=lib.growStreets(seeds,{...options,field,maxChecks,maxSegments:45,branchChance:.32,seed:42});
      return {...result,edges:result.edges.map(route)};
    });
    return [data,paths.streets.map(route),paths.work,roads];
  }
  near(run(ref),run(api),'streets',0);
}
const landing=[0,.7,0],direction=[1,0,.2];
for(const approaches of [[],[{point:[.4,0,0],direction}],[{point:[-4,0,0],direction}]]){
  compare('landingFootprint',{center:landing,tangent:direction,width:1,depth:2,approaches});
}
for(const outline of [undefined,ring]){
  for(const height of [()=>0,x=>x/10,()=>5])
    compare('fitStairApproach',{landing,direction,height,width:.4,outline});
}
for(const k of Object.keys(api))
  assert.throws(()=>ref[k](),e=>{assert.throws(()=>api[k](),{message:e.message});return true;});
report();
