import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/inputs.mjs';
import {simulationInputs} from '../web/portsocial-inputs.mjs';
const ref=original.KIT.simulationInputs,port=simulationInputs(I,original.KIT),s=suite('simulation input transactions');
function run(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(label,fn){
  const a=run(()=>fn(ref)),b=run(()=>fn(port));
  assert.deepStrictEqual(b,a,label);s.near(a,b,label,0);return b.value;
}
const mark={id:'sample',tick:1,kind:'inject',cells:[[1,0]],value:2};
const doc={format:'ink-studio/simulation-inputs',version:1,seed:6,dt:.1,marks:[mark]};
for(const patch of [{},{id:''},{kind:'pin'},{kind:'obstacle'},{tick:-1},{tick:10000001},{value:Infinity},
  {cells:[]},{cells:[[-1,1]]},{mode:'sum'},{enabled:true},{value:{x:2}},{cells:['alpha']}]){
  compare('validate',api=>api.validate({...doc,marks:[{...mark,...patch}]}));
}
for(const data of [null,{},doc,{...doc,marks:[mark,mark]},{...doc,seed:1.2},{...doc,dt:0}]){
  compare('tracks',api=>api.tracks({input:data}));
  compare('open',api=>api.open(data));
}
function session(api){
  const calls=[];
  function build(seed){
    let tick=0,n=seed;
    const frame=()=>({tick,n});
    return {dt:.1,get tick(){return tick;},frame,checkpoint:frame,restore(v){tick=v.tick;n=v.n;calls.push(['restore',tick]);},
      step(){n+=++tick;},compile(row){return ()=>{calls.push([row.id,tick]);n+=row.value;if(row.value===99)throw Error('bad mark');};}};
  }
  const plan=api.create({...doc,build}),results=[plan.frame(),plan.seekTime(.3),plan.seek(0),plan.step(2),
    plan.put({...mark,value:10}),plan.put({...mark,tick:0,id:'initial'}),plan.put({...mark,tick:5,id:'future'})];
  const before=plan.checkpoint();
  const failed=run(()=>plan.put({...mark,value:99}));
  assert.ok(failed.error);
  assert.deepStrictEqual(plan.checkpoint(),before);
  const reopened=api.open(before,{build});
  results.push(reopened.step(5),plan.remove('sample'),plan.seek(7),plan.seekTime(.7),plan.replace([]));
  return {calls,results,failed,before,tracks:api.tracks({a:plan,b:reopened}),errors:[-1,Infinity,10010].map(n=>run(()=>plan.seek(n)))};
}
assert.ok(compare('rollback and resume',session));
function binding(api,kind,points,falloff,mode){
  const written=[],positions=Array.from({length:12},(_,i)=>[i%4,Math.floor(i/4),0]);
  const cells=positions.map((position,i)=>({position,id:'s'+i}));
  const named=kind!=='lattice',values={heat:.7,flow:.05};
  const solver=api[kind]({width:4,height:3,depth:1,states:5,tick:0,position:(x,y,z)=>[x,y,z],channels:['heat','flow'],
    domain:{cells,cell:id=>cells.find(row=>row.id===id)},stateChannels:['heat','flow'],
    frame:()=>({get:()=>values,coverage:(x,y)=>(x+y)/5}),snapshot:()=>({cells:positions.map(()=>2),locked:[],blocked:[]}),
    edit:changes=>written.push(changes)});
  const work=[];
  const marks=[{...mark,kind:'pin',value:undefined,cells:kind==='domain'?['s0']:[[1,1]],enabled:true},
    {kind:'brush',id:'path',value:named?{heat:.9}:3,mode,stroke:{points,radius:1.3,falloff}}];
  for(const row of marks){work.push(solver.markWork(row));solver.compile(row)();}
  const bad=run(()=>solver.compile({...marks[0],cells:[...marks[0].cells,...marks[0].cells]}));
  return {work,written,bad};
}
for(const kind of ['domain','lattice','continuous'])for(const mode of ['add','replace'])
  for(const falloff of ['flat','smooth'])for(const points of [[[0,0,0]],[[1,2,0],[1,2,0]],[[0,0,0],[2.5,1,0],[3,1.3,.1]]]){
    const result=compare(kind,api=>binding(api,kind,points,falloff,mode));
    if(kind!=='lattice'||falloff==='flat')assert.ok(result);
  }
assert.ok(compare('same tick mark order',api=>{
  const applied=[];
  const marks=Array.from({length:45},(_,i)=>({...mark,id:'e'+i,tick:(i*7)%5}));
  const plan=api.create({...doc,marks,build:()=>({tick:0,frame:()=>applied,step(){this.tick++;},
    checkpoint(){return this.tick;},restore(tick){this.tick=tick;},compile(row){return ()=>applied.push(row.id);}})});
  return plan.seek(6);
}));
assert.ok(compare('channel batches',api=>{
  const changes=[];
  const sim=api.continuous({width:301,height:1,stateChannels:['heat','flow'],
    frame:()=>({coverage:x=>x/301,get:()=>({heat:.25,flow:.3})}),edit:rows=>changes.push(...rows)});
  sim.compile({kind:'inject',mode:'add',stroke:{points:[[0,0,0],[300,0,0]],radius:2},value:{flow:-.5,heat:2}})();
  return changes;
}));
s.report();
