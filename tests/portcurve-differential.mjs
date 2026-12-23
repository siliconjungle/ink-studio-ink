import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as contacts} from '../build/portcurve/contacts.mjs';
import {functions as differential} from '../build/portcurve/differential.mjs';
import {installDifferential} from '../web/portcurve.mjs';

const {near,report}=suite('differential growth, contacts, split IDs and checkpoint recovery');
const ref=original.KIT.procedural.growth.differential,api={};
installDifferential({ink:k=>({portcurve_contacts:contacts,portcurve_differential:differential})[k],
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    const k=path.split('.').pop();
    assert.equal(path,'KIT.procedural.growth.differential.'+k);
    assert(!api[k]);
    assert.equal(fn.length,ref[k].length);
    api[k]=fn;
  }});
const curve={points:[[0,0,0],[1,0,0],[1,1,0],[.2,1,0],[-.1,-.05,0]],plane:'xy'};
const shell={points:[[0,0,0],[1,0,0],[1,1,0],[0,1,0],[.3,.4,.01],[.7,.4,.01],[.4,.7,.01]],
  triangles:[[0,1,2],[0,2,3],[4,5,6]]};
for(const options of [curve,{...curve,closed:true,pins:[0,2],perturbation:.01,seed:-568,clearance:.25},
  {...curve,clearance:0,splitLength:.44,maxVertices:18,tether:.4,pins:[1]},
  {...curve,closed:true,splitLength:.52,maxVertices:20,rate:.2,bounds:{min:[-.2,-.2,0],max:[1.2,1.2,0]}},
  shell,{...shell,clearance:0,perturbation:.1,pins:[0,2,3],smooth:.18,tether:.1},
  {...shell,clearance:.15,iterations:2,perturbation:.03,seed:3}]){
  const kind=options.triangles?'shell':'curve';
  const run=lib=>{
    const g=lib[kind](options),args=[];
    const frame=()=>{
      const f=g.frame(),{mesh,...row}=f;
      assert.equal(f,g.frame());
      assert(Object.isFrozen(f.points));
      if(kind==='shell')row.mesh=mesh();
      else assert.throws(mesh,/only a shell/);
      return row;
    };
    const start=frame();
    assert.equal(g.step(2),2);
    const snap=g.checkpoint(),before=frame();
    g.step(3,{rate:row=>{args.push(row);return row.edge[0]%3*.04;}});
    const end=frame();
    g.restore(snap);
    near(before,frame(),'restore',0);
    assert.throws(()=>g.step(2,{rate:()=>1}),/growth rate/);
    near(before,frame(),'rollback',0);
    assert.throws(()=>g.step(1,{rate:()=>g.reset()}),/cannot reset/);
    g.reset();
    near(start,frame(),'reset',0);
    return [before,end,snap,args,g.checkpoint()];
  };
  near(run(ref),run(api),kind,0);
}
for(const kind of ['curve','shell']){
  const options=kind==='curve'?curve:shell;
  for(const action of [f=>f(),f=>f({...options,maxWork:1}).step(),f=>f(options).restore({}),
    f=>f({...options,pins:[0,0]}),f=>f(options).step(0)]){
    assert.throws(()=>action(ref[kind]),e=>{assert.throws(()=>action(api[kind]),{message:e.message});return true;});
  }
}
report();
