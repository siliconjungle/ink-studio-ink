import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/cells.mjs';
import {functions as core} from '../build/portcurve/core.mjs';
import {installCells,installCore} from '../web/portcurve.mjs';

const {near,report}=suite('cellular rules, grids and graph domains');
const same=(a,b,key)=>near(a,b,key,0);
const load=path=>path.split('.').reduce((obj,k)=>obj[k],original);
let batches=0;
const measured={...I,blockRun(...args){batches++;return I.blockRun(...args);}};
const host={};
const studio={load,original:load,ink:name=>({portcurve_cells:measured,portcurve_core:core})[name],
  provide(path,fn){
    assert.equal(typeof load(path),'function',path);
    const parts=path.split('.'),key=parts.pop();
    const branch=parts.reduce((o,k)=>o[k]??={},host);
    assert(!Object.hasOwn(branch,key));
    branch[key]=fn;
  }};
installCore(studio,installCells(studio));
const both=[original.KIT.cellular,host.KIT.cellular];
const compare=(label,run)=>same(...both.map(run),label);
const error=(label,run)=>compare(label,api=>{
  try{run(api);}catch(e){return [e.name,e.message];}
  assert.fail('expected error '+label);
});
for(const [key,arg] of [['life',{birth:[-1]}],['cyclic',{states:1}],['elementary',256],['briansBrain',{birth:0}],
    ['excitable',{threshold:254,refractory:1,recovery:1}],['margolus',Array(16).fill(0)]]){
  error(key,c=>c.rules[key](arg));
}
for(const [key,options,states] of [['life',undefined,2],['life',{birth:[1,4],survive:[0,1,3]},3],
    ['rule30',undefined,2],['rule90',undefined,2],['rule110',undefined,2],['elementary',219,2],
    ['cyclic',{threshold:2,states:4},4],['briansBrain',{birth:1},3],
    ['excitable',{threshold:4,refractory:2,recovery:3,gain:2,leak:2},10]]){
  compare(key,c=>{
    const rule=c.rules[key](options),out=[rule.firing,rule.states,Object.isFrozen(rule)];
    for(let state=0;state<states;state++){
      if(rule.describe)out.push(rule.describe(state));
      for(let i=0;i<32;i++){
        const neighbors=Array.from({length:5},(_,k)=>(i>>k)%states);
        out.push(rule({state,neighbors}),rule({state,neighbors,inputs:neighbors.map((state,j)=>({state,edge:{weight:j*.75}}))}));
      }
    }
    return out;
  });
  compare('grid '+key,c=>{
    const line=key.startsWith('rule')||key==='elementary';
    const run=c.create({width:9,height:line?undefined:5,boundary:'wrap',rule:c.rules[key](options),
      states:key==='life'?states:undefined,initial:({x,y})=>(x+3*y)%states});
    run.edit([{x:1,y:0,locked:true},{x:2,y:0,blocked:true}]);
    const out=[run.snapshot()];
    for(let i=0;i<4;i++){run.step();out.push(run.snapshot());}
    run.restore(out[1]);run.step(3);out.push(run.snapshot());
    return out;
  });
}
compare('reversible batches and invalidation',c=>{
  const gas=c.rules.blockGas(),rotate=c.rules.blockRotate();
  const run=c.create({width:32,height:32,boundary:'wrap',rule:gas,initial:({x,y})=>Number((x*17+y*23)%13<5)});
  const images=[],before=batches;
  for(let j=0;j<4;j++){
    run.step(7);
    images.push(run.snapshot());
    run.back(7);
  }
  if(c===both[1])assert.equal(batches-before,1);
  run.step(3);
  run.edit([{x:3,y:5,state:1},{x:7,y:13,locked:true}]);
  run.back(2);
  images.push(run.snapshot());
  run.step(2,rotate);
  run.back(2,gas);
  images.push(run.snapshot());
  run.restore(images[0]);
  run.back(7);
  images.push(run.snapshot(),run.revision);
  return images;
});
for(const boundary of ['empty','wrap']){
  for(const name of ['blockRotate','blockGas','margolus'])compare(name,c=>{
    const rule=name==='margolus'?c.rules.margolus(Uint8Array.from({length:16},(_,i)=>(i*7+3)%16)):c.rules[name]();
    const run=c.create({width:8,height:6,boundary,rule,initial:({x,y})=>(x*y+1)%2});
    run.edit([{x:0,y:0,locked:true},{x:3,y:4,blocked:true}]);
    const start=run.snapshot();
    run.step(5);
    const mid=run.snapshot();
    run.back(5);
    assert.deepEqual(run.snapshot().cells,start.cells);
    return [rule,mid,run.snapshot()];
  });
  for(const lattice of ['hex','voxel','square'])compare(lattice,c=>{
    const run=c.create({width:5,height:3,depth:lattice==='voxel'?3:1,lattice,boundary,
      initial:({random})=>Number(random()>.5),rule:c.rules.life()});
    run.learn([run.snapshot().cells]);
    run.step(3);run.recall(2,{temperature:.3,fraction:.7});
    return run.snapshot();
  });
}
compare('custom links and random order',c=>{
  const calls=[];
  const run=c.create({width:37,height:29,states:4,boundary:'wrap',neighborhood:[[2,-3],[-1,0]],
    initial:({x,y})=>(x+y)%4,rule:({x,y,neighbors,random})=>{
      const value=random();
      if(x===0||y===28)calls.push([x,y,neighbors,value]);
      return (neighbors[0]+neighbors[1]+Number(value>.5))%4;
    }});
  run.step(2);
  return [calls,run.snapshot()];
});
compare('short circuit',c=>{
  function *items(value){yield value;throw Error('read after threshold');}
  const sparse=[1,,0,2];
  return [c.graph.rules.pulse()({state:0,inputs:items({state:1,edge:{weight:1}})}),
    c.rules.cyclic()({state:1,neighbors:items(2)}),c.rules.life()({state:1,neighbors:sparse}),
    c.rules.elementary(75)({state:1,neighbors:[1]})];
});
error('alphabet',c=>c.create({width:2,height:2,states:3,rule:c.rules.cyclic()}));
error('line',c=>c.create({width:2,height:2,rule:c.rules.rule30()}));
error('pulse',c=>c.graph.rules.pulse({threshold:0}));
error('graph alphabet',c=>c.graph.create({nodes:['a'],states:2,rule:c.graph.rules.pulse()}));
const nodes=[{id:'b',position:[1,3,2]},{id:'a',position:[0,-2,1]},'c'];
const edges=[{from:'a',to:'b',delay:2,weight:2,bidirectional:true},{from:'b',to:'c'}];
for(const kind of ['excitable','pulse','cyclic'])compare('graph '+kind,c=>{
  const rule=kind==='pulse'?c.graph.rules.pulse({refractory:2}):c.rules[kind]();
  const run=c.graph.create({nodes:nodes.map(n=>n.id??n),edges,rule,initial:({id})=>Number(id==='a')});
  const out=[run.checkpoint()];
  for(let i=0;i<6;i++){run.step();out.push(run.checkpoint());}
  run.restore(out[2]);run.step(4);out.push(run.checkpoint());
  return out;
});
const carrier={sample:([u,v])=>({p:[u,v,u*v]})};
for(const [kind,spec] of [
  ['image',{width:4,height:1,boundary:'wrap',neighborhood:'full'}],
  ['volume',{width:3,height:2,depth:4,boundary:['wrap','closed','wrap'],spacing:[.7,2,4],
    origin:[1,-2,.125],mask:({address:[x,y]})=>x!==y,neighborhood:'full'}],
  ['charts',{charts:[{id:'sheet',carrier,width:3,height:4}]}],
  ['graph',{nodes,edges}],['graph',{nodes:nodes.slice(0,2),edges:edges.slice(0,1),units:'world'}]
])compare('domain '+kind,c=>{
  const domain=c.domain[kind](spec),at=domain.cells[0].address;
  const run=c.domain.create({domain,dt:.1,channels:['value'],initial:({random})=>({value:random()}),
    rule:c.domain.rules.diffusion({rate:.5})});
  const out=[domain.cells,domain.edges,domain.cell(at),run.checkpoint()];
  run.step(3);out.push(run.frame().data(),run.get(at),run.checkpoint());
  run.edit([{at,blocked:true}]);run.step();out.push(run.frame().data('value'));
  return out;
});
for(const kind of ['graph','volume','image','charts','create'])error(kind,c=>c.domain[kind]());
for(const options of [undefined,{melt:0,tag:'test'}]){
  const trace=fn=>{
    const log=[],mat={};
    const grown={limbs:[{pts:[[0,1,0]],r0:1,r1:.4},{pts:[[1,2,0]],r0:.4,r1:.2}]};
    const result=fn({grp:melt=>({melt}),tube(...args){log.push(args);}},grown,mat,options);
    assert.equal(log[0][0],grown.limbs[0].pts);
    assert.equal(log[0][4],log[1][4]);
    return {result,log};
  };
  same(trace(original.KIT.grow.limbs),trace(host.KIT.grow.limbs),'limbs');
}
report();
