import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/density.mjs';
import {installConstruction} from '../web/portscene-construction.mjs';

const {near,report}=suite('scene density');
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
const entries=new Map(),used=new Set();
installConstruction({ink(name){assert.equal(name,'portscene_density');return I;},
  load(path){
    assert.ok(['KIT.procedural.sampling.poisson','KIT.procedural.geometry.implicitSurface','KIT.procedural.geometry.toKitMesh'].includes(path),path);
    return lookup(path);
  },
  provide(path,fn,{partial}){
    if(!path.startsWith('KIT.procedural.density.'))return;
    assert.equal(partial,false);
    entries.set(path.split('.').at(-1),[lookup(path),fn]);
  }});
function compare(key,...args){
  used.add(key);
  return entries.get(key).map(fn=>fn(...args));
}
function equal([a,b]){
  assert.deepStrictEqual(b,a);
  near(a,b,'density',0);
}
function reject(key,...args){
  let error;
  const [ref,fn]=entries.get(key);
  try{ref(...args);}catch(e){error=e;}
  assert.ok(error,key);
  assert.throws(()=>fn(...args),{name:error.name,message:error.message});
}
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const context={wind:[.1,.2],windOffset:(x,y,z)=>[x+y,y-z]};
const points=[[0,0,0],[.25,.3,.4],[1,1,1],[-1,0,.2],[-.23,.3,-.17],[-1.01,0,0]];
function fields(rows){
  equal(rows.map(f=>f.bounds));
  assert.ok(Object.isFrozen(rows[1].bounds.min));
  for(const p of points){
    for(const ctx of [undefined,context,{wind:[-.3,.15]}])equal(rows.map(f=>f.sample(...p,.8,ctx)));
    if(rows[0].skip)for(const d of [[0,0,0],[-1,.2,.3],[0,.4,-.8]])equal(rows.map(f=>f.skip(...p,d,.7)));
  }
  return rows[1];
}
fields(compare('bounded',{bounds,sample:(x,y,z,t)=>Math.abs(x+y+z+t)}));
const field=(x,y,z)=>Math.hypot(x,y,z)-.7;
const ball=fields(compare('fromSdf',{bounds,field,conservative:true,drift:[.3,.2],windInfluence:.3,
  noise:(x,y,z)=>Math.abs(Math.sin(x-y+z))}));
fields(compare('fromSdf',{bounds,field:{sd:field},feather:0}));
const path=compare('fromPath',{points:[[-1,0,0],[-1,0,0],[0,.5,.2],[.8,0,0]],radius:[.3,.65],aspect:1.8});
fields(path);
equal(path.map(f=>f.segmentBounds));
for(const terrain of [()=>-.2,{heightAt:()=>({elevation:.05})},
  {resolution:[3,2],values:[0,-.1,-.23,.1,.3,.1]}])fields(compare('fromTerrain',{bounds,terrain,depth:.5,ceiling:.6}));
for(const source of [ball,{bounds,sample:(x,y,z)=>Number(x>.8&&y>.8&&z>.8)}]){
  const rows=compare('sparse',source,{resolution:[11,9,8],brick:3});
  fields(rows);
  equal(rows.map(f=>f.bricks));
}
equal(compare('scatter',ball,{seed:12,radius:.4,mask:p=>p[0]>.01}));
equal(compare('toMesh',ball,{resolution:.32}));
equal(entries.get('toMesh').map(fn=>{
  const work=[];
  const mesh=fn(ball,{resolution:.25,color:[.1,.2,.3],maxCells:128,onModelingWork:row=>work.push(row)});
  assert.equal(work.length,1);
  return {work,mesh};
}));
reject('toMesh',{bounds,sample:()=>0},{resolution:.4});
reject('toMesh',ball,{resolution:.32,maxCells:0});
for(const [key,args] of [['bounded',[{}]],['fromSdf',[{bounds,field,feather:-1}]],
  ['fromTerrain',[{bounds,terrain:{}}]],['fromPath',[{points:[[1,2,3],[1,2,3]]}]],
  ['sparse',[ball,{brick:1}]],['scatter',[ball,{mask:4}]],['toMesh',[ball,{iso:0}]]])reject(key,...args);
for(const fn of entries.get('bounded'))assert.throws(()=>fn({bounds,sample:()=>-1}).sample(0,0,0),RangeError);
assert.equal(used.size,7);
report();
