import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/sculpt.mjs';
import {installSculpt} from '../web/portcurve.mjs';
const {near,vec,report}=suite('sculptural fields');
const before=original.KIT.procedural.forms,after={};
installSculpt({ink:key=>{assert.equal(key,'portcurve_sculpt');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    const key=path.slice('KIT.procedural.forms.'.length);
    const reference=key.split('.').reduce((v,k)=>v[k],before);
    assert.equal(fn.length,reference.length);
    after[key]=fn;
  }});
const points=[[0,0,0],[1,1,1],[-1,-1,-1],[0,1,0],[0,-1,0],[1e-8,-1e-6,.5],
  ...Array.from({length:129},()=>vec(3,2.6))];
const exact=(a,b,key)=>near(a,b,key,0);
const bounds={min:[-2,-1,-3],max:[1,2,1.5]};
const profile=[[-1,-1],[1,-1],[1,1],[-1,1]];
const sections=[{y:-1,profile},{y:0,profile,roll:3,center:[.4,.2],scale:.5},
  {y:.6,profile,roll:-3,scale:2},{y:1,profile,scale:.25}];
function compare(key,create){
  const results=[before,after].map(api=>{
    const calls=[];
    const field=create(api,calls);
    assert(Object.isFrozen(field)&&Object.isFrozen(field.bounds));
    return {bounds:field.bounds,cost:field.cost,values:points.map(p=>field.sd(...p)),calls};
  });
  exact(...results,key);
}
for(const pose of [undefined,{rotation:[.2,.1,-.3],scale:[1.3,2,.75],position:[-.2,.4,.1]}]){
  compare('superquadric',api=>api.superquadric({pose,radii:[1,.5,1.8],exponents:[.6,3.75]}));
  compare('loft',api=>api.loft(sections,{pose}));
  for(const blend of [0,.2])compare('skeleton',api=>api.skeleton([
    {point:[0,0,0],radius:.6},{point:[1,0,0],radius:.3,parent:0},
    {point:[1,1,.1],radius:.25,parent:1},{point:[1.2,.5,.2],radius:.4,parent:1},
    {point:[.02,0,0],radius:.3,parent:0},{point:[0,.02,0],radius:.9,parent:0},
    {point:[-.2,.2,.3],radius:.3}
  ],{pose,blend}));
  for(const type of ['gyroid','diamond','schwarzP'])for(const mode of ['solid','sheet']){
    compare('periodic '+type,(api,calls)=>api.periodic({bounds,type,mode,pose,phase:[.5,0,-1],
      period:[.1,1.5,2],level:.2,host(...q){calls.push(q);return q[0]-.5;}}));
  }
  for(const family of ['mandelbulb','menger','quaternionJulia']){
    for(const iterations of [1,family==='menger'?7:24]){
      compare(family,api=>api.fractal({family,iterations,pose,power:5,slice:.1,bailout:3,gap:.25}));
    }
  }
  compare('shell',(api,calls)=>api.shell(api.superquadric({pose}),{
    inner:(x,y,z)=>{calls.push([x,y,z]);return .2;},outer:x=>Math.abs(x)*.05,maxOuter:.3}));
}
compare('default',api=>api.superquadric());
compare('periodic default',api=>api.periodic({bounds}));
compare('shell default',api=>api.shell(api.fractal()));
for(const section of sections)for(const point of profile)
  exact(before.loft.point(point,section),after['loft.point'](point,section),'loft point');
const meshSections=[sections[0],{y:1,profile,scale:.7}];
exact(before.loft.mesh(meshSections),after['loft.mesh'](meshSections),'loft mesh');
for(const [key,args] of [['superquadric',[{exponents:[-1,0]}]],['skeleton',[[{point:[0,0,0],radius:1,parent:0}]]],
    ['periodic',[{bounds,type:'bad'}]],['fractal',[{iterations:25}]],['fractal',[{family:'menger',gap:.8}]],
    ['fractal',[{family:'quaternionJulia',slice:10}]],['fractal',[{power:1}]],['loft',[[sections[0]]]],
    ['loft.mesh',[null]],['shell',[{},{}]]]){
  const ref=key.split('.').reduce((v,k)=>v[k],before);
  assert.throws(()=>after[key](...args),e=>{assert.throws(()=>ref(...args),{name:e.name,message:e.message});return true;});
}
report();
