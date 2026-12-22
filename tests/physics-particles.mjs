import assert from 'node:assert/strict';
import {KIT,suite,benchmark} from './physics-reference.mjs';
import {original} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {functions as numeric} from '../build/geometry/math.mjs';
import {functions} from '../build/physics/particles.mjs';
import {fields,particles,particleImpacts} from '../web/physics-particles.mjs';
const {near,report,vec,number}=suite('physics-particles');
const after={...math(numeric),procedural:KIT.procedural};
after.particleImpacts=particleImpacts(functions,after,original.ColorCurves.color);
after.particles=particles(functions,after);
Object.assign(after,fields(functions,after));
const engines=[KIT,after];
const receivers=[{id:'soil',material:'sand',y:-.3,bounds:[-2,-2,2,2]},
  {id:'bridge',material:'wood',y:.25,bounds:[-.6,-1,.6,1]}];
const spec={receivers,particles:Array.from({length:48},(_,i)=>({id:'s'+i,time:i*.017,
  point:[number(),.6+number()*.27,number()],velocity:vec(),gravity:i%10?9.81:0}))};
const tracks=engines.map(k=>k.particleImpacts.compile(spec));
near(...tracks.map(t=>[t.contacts(),t.snapshot(),t.duration]),'receivers');
for(let i=0;i<62;i++)near(...tracks.map(t=>t.frame(i/48)),'authored '+i);
function flows(k){
  const f=k.flow,v=f.vortex([.1,.3,-.5],[.3,-1,.2],4,.83),w=f.wind([.3,.1,-.2]);
  const s=f.sink([.8,-.4,1.2],3),c=f.curl(.64,2.1);
  const a=f.around(f.sum(v,s,w),(_,y)=>y,.74);
  assert.ok(f.contextFree(v)&&f.contextFree(c)&&f.contextFree(a)&&!f.contextFree(()=>{}));
  return [w,v,s,c,a];
}
const currents=engines.map(flows);
for(let i=0;i<80;i++){
  const p=vec(3,3),time=i*.25;
  near(...engines.map(k=>k.noise3(...p)),'lattice '+i,1e-10);
  near(...currents.map(flows=>flows.map(f=>{
    const out=[0,0,0];f(...p,time,out);return out;
  })),'field '+i,1e-9);
}
function emitter(k,impacts=true,transform=false){
  const kit=engines[k],hits=[],draws=[],hidden=[];
  kit.seed(93281);
  const pool={n:70,first:5,hide:(_,i)=>hidden.push(i),put:(_,i,...value)=>{draws[i]=value;}};
  const options={flow:currents[k][4],ground:()=>-.3};
  if(impacts)options.impacts={receivers,source:'rain',track:{add:h=>hits.push(...h)}};
  if(transform)options.renderTransforms=({instances})=>instances.map(row=>({...row,scale:row.scale*1.2}));
  const ps=kit.particles({W:{pal:[0x3377aa,0x6dd700,0xffffff]}},pool,options);
  const p=[.1,.76,.12],colors=[0,1,2];
  for(const name of ['dust','sparks','embers','smoke','chips'])ps[name](p,6,colors);
  ps.ring(p,1,colors,10);
  ps.bolt(p,[1.1,.2,-.3],colors,.28);
  ps.rain([-1,1,0,3,-1,1],12,colors);
  ps.emit({p,v:[0,-5,0],life:.1,size:.04,cols:colors});
  return {ps,hits,draws,hidden};
}
for(const hit of [false,true])for(const transform of [false,true]){
  const runs=engines.map((_,k)=>emitter(k,hit,transform));
  for(let i=1;i<=70;i++){
    for(const {ps} of runs)ps.update(1/48,i/48);
    near(...runs.map(({ps,hits,draws,hidden})=>[ps.live,hits,draws,hidden]),'emit '+i,1e-9);
  }
  if(hit)assert.ok(runs[0].hits.length);
}
report();
benchmark('wind curl',k=>currents[k][3],(fn,i)=>fn(.03*i,1,.1,i/60,[0,0,0]),500);
benchmark('particle update',emitter,({ps},i)=>ps.update(1/48,i/48),24);
benchmark('authored impacts',k=>engines[k].particleImpacts,api=>api.compile(spec),33);
