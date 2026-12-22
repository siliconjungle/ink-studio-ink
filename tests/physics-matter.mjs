import {KIT,suite,benchmark} from './physics-reference.mjs';
import {matter} from '../web/physics-matter.mjs';
import {functions} from '../build/physics/matter.mjs';

const {near,report}=suite('physics-matter');
const engines=[KIT,matter(functions,()=>KIT.rnd())];
function make(k,level=.42){
  const D=new Float32Array(32*16),ids=[];
  for(let i=0;i<32;i++){
    const x=(i&3)*.221-.32,y=.31+((i>>2)&3)*.23,z=.29*(i>>4);
    D.set([x,y,z,1,.01,.002,.001,0,.013,.003,.011],i*16);
    ids.push(i);
  }
  const st={D,base:D.slice(),rows:new Uint8Array(1),rig:{free:new Uint8Array(32)}};
  const body=engines[k].jelly(st,ids,{cell:.26,ground:x=>.13*x,squash:level,gravity:3.8});
  body.pin(p=>p[1]>.8);
  body.poke([-.2,.18,.11],[1,0,.5],1.3,.8);
  return {st,body};
}
for(const beta of [0,.42,.9]){
  const runs=engines.map((_,k)=>make(k,beta));
  for(let i=0;i<25;i++){
    for(const {body} of runs){
      body.move(([x,y,z])=>[x+.07*Math.sin(i*.22),y,z]);
      body.update(1/[24,60,120][i%3]);
    }
    near(...runs.map(r=>r.body.nodes),'shape '+beta+'/'+i,2e-8);
    near(...runs.map(r=>r.st),'splat '+beta+'/'+i,1e-9);
  }
}
function pile(k){
  KIT.seed(47);
  let next=0;
  const draws=[];
  const pool={take:()=>next++,put:(_,i,...args)=>{draws[i]=args;}};
  const system=engines[k].sand({W:{pal:[0x123456,0x667788]}},pool,{ground:x=>.11*x});
  system.pour([.1,.85,-.2],100,[0,1],.36);
  return {system,draws};
}
const piles=engines.map((_,k)=>pile(k));
for(let i=0;i<70;i++){
  for(const {system} of piles)system.update(1/50);
  near(...piles.map(({system,draws})=>[draws,system.dirty,system.count,system.heightAt(.1,-.2)]),'pile '+i,0);
}
report();
benchmark('soft-body shape matching',make,({body})=>body.update(1/60),18);
benchmark('granular settling',pile,({system})=>system.update(1/50),36);
