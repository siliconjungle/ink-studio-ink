import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/acoustics.mjs';
import {solvers} from '../web/portsocial-acoustics.mjs';
const K=original.KIT,W=K.world,port=solvers(I,K,W.waveTopology),s=suite('wave block and solver states');
const domain={format:W.waveTopology.format,version:1,id:'branch',nodes:{a:{},b:{},c:{},d:{}},tubes:{
  main:{from:'a',to:'b',sections:[{length:.2,area:.2},{length:.125,area:.1,loss:.004}]},
  branch:{from:'b',to:'c',sections:[{length:.08,area:.08,loss:.012}]},
  end:{from:'b',to:'d',sections:[{length:.1,area:.03}]}}};
function attempt(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(label,fn){
  const a=attempt(()=>fn(W)),b=attempt(()=>fn(port));
  assert.deepStrictEqual(b,a,label);s.near(a,b,label,0);return b.value;
}
const probes={junction:{node:'b'},start:{tube:'main',t:0},finish:{tube:'main',t:1},
  middle:{tube:'main',t:.41},tail:{tube:'end',t:.8},side:{tube:'branch',t:.2}};
function direct(api,name,settings){
  const spec=W.waveTopology.compile(domain,settings);
  const checks=[],review={limit(...args){checks.push(args);},error(...args){checks.push(args);},report:x=>x};
  const engine=api[name](spec,review);
  const snapshots=[],p=new Float64Array(spec.probes.length),q=p.slice(),reports=[];
  for(let i=0;i<14;i++){
    const input=[i===0 ? .1 : Math.sin(i*.4)*.002];
    engine.advance(i,input,p,q,(pressure,outward,through,drive,time)=>{
      reports.push({p:Array.from(pressure),q:Array.from(outward),peak:Array.from(through),drive,time});
    });
    snapshots.push({p:Array.from(p),q:Array.from(q),state:structuredClone(engine.buffers)});
  }
  return {checks,reports,snapshots,info:engine.info,work:engine.workPerSample,reviewWork:engine.reviewWork};
}
function process(api,settings){
  const sim=api.waveNetworks.prepare(domain,settings);
  const initial=sim.view(),empty=sim.process(0),a=sim.process(12,{inputs:{inlet:Float64Array.from({length:12},(_,i)=>i===0?1:0)}});
  const snap=sim.snapshot({typed:true});
  const b=sim.process(19,{inputs:{inlet:.001}}),view=sim.view(),saved=sim.snapshot();
  sim.restore(snap);
  assert.deepStrictEqual(sim.process(19,{inputs:{inlet:.001}}),b);
  const errors=[()=>sim.process(-1),()=>sim.process(2,{inputs:{inlet:[0]}}),()=>sim.restore({...snap,sample:-1}),
    ()=>sim.process(3,{inputs:{unknown:0}}),()=>sim.process(2,{inputs:{inlet:NaN}})].map(attempt);
  assert.ok(errors.every(x=>x.error));
  assert.deepStrictEqual(sim.snapshot(),saved);
  const silent=sim.process(4,{collect:false});
  sim.reset();
  assert.deepStrictEqual(sim.view(),initial);
  return {info:sim.info,empty,a,b,view,saved,silent,errors};
}
for(const [name,method] of [['waveDelay','delay'],['waveDistributed','distributed']]){
  for(const kind of ['flow','pressure'])for(const sampleRate of [1000,8000]){
    const settings={method,sampleRate,soundSpeed:320,cellLength:.05,sources:{inlet:{node:'a',kind}},
      terminations:{c:{kind:'matched'},d:{kind:'open'}},probes};
    assert.ok(compare(name,api=>direct(api,name,settings)));
    assert.ok(compare('checkpoint replay',api=>process(api,settings)));
    compare('limits',api=>direct(api,name,{...settings,cellLength:.00001,soundSpeed:method==='delay' ? .00001 : 320}));
    const rollback=compare('overflow rollback',api=>{
      const sim=api.waveNetworks.prepare(domain,{...settings,sources:{inlet:{node:'a',kind:'flow'}}});
      sim.process(2,{inputs:{inlet:.01}});
      const before=sim.snapshot();
      const failure=attempt(()=>sim.process(3,{inputs:{inlet:[.2,Number.MAX_VALUE,0]}}));
      assert.ok(failure.error);assert.deepStrictEqual(sim.snapshot(),before);return failure;
    });
    assert.ok(rollback);
  }
}
s.report();
