import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/integrator.mjs';
import {installIntegrator} from '../web/portagents.mjs';

const {near,report}=suite('state integration'),ref=original.KIT.world.integrators.create;
let api;
installIntegrator({ink(key){assert.equal(key,'portagents_integrator');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){assert.equal(path,'KIT.world.integrators.create');assert(partial);api=fn;}});
function check(name,run){
  const expected=run(ref),actual=run(api);
  assert.deepEqual(actual,expected,name);near(expected,actual,name,0);
  return actual;
}
function failure(run){try{run();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
for(const method of ['rk4','adaptive','semi-implicit']){
  check(method,create=>{
    const calls=[],buffers=new Map(),data={k:7},initial=Float64Array.of(1,-.2);
    function identity(value){
      assert(value instanceof Float64Array);
      if(!buffers.has(value.buffer))buffers.set(value.buffer,buffers.size);
      return buffers.get(value.buffer);
    }
    const solver=create({method,step:.25,maxStep:.4,initial,absoluteTolerance:[1e-9,1e-8],
      relativeTolerance:1e-8,invariants:{energy:{measure:(_,s)=>s[1]*s[1]+7*s[0]*s[0]}},
      derivative(t,s,out,input){
        assert.equal(input,data);assert(out.every(Number.isNaN));
        calls.push([t,identity(s),identity(out),...s]);
        out[0]=s[1];out[1]=-input.k*s[0];
      },
      acceleration(t,p,v,out,input){
        assert.equal(input,data);assert(out.every(Number.isNaN));
        calls.push([t,identity(p),identity(v),identity(out),p[0],v[0]]);
        assert.equal(p.buffer,v.buffer);out[0]=-input.k*p[0];
      }});
    initial.fill(7);
    const start=solver.snapshot(),zero=solver.advance(0,data),first=solver.advance(.4,data);
    assert(Object.isFrozen(start.settings));
    if(method==='adaptive')assert(first.stats.rejectedSteps>0);
    const saved=solver.snapshot(),end=solver.advance(.75,data),diagnostics=solver.diagnostics();
    first.state.fill(4);solver.restore(structuredClone(saved));
    assert.deepEqual(solver.advance(.75,data),end);
    solver.reset();assert.deepEqual(solver.snapshot(),start);
    return {start,zero,saved,end,diagnostics,calls};
  });
}
const rate=(_t,_s,d)=>{d[0]=1;};
check('event ordering',create=>{
  const calls=[];
  const solver=create({initial:[0],step:.3,derivative:rate,eventTolerance:1e-6,
    events:[{id:'a',direction:'rising',value:(_,s)=>s[0]-.13,react(t,s){calls.push([t,...s]);s[0]+=2;}},
      {id:'b',direction:'either',value:(_,s)=>s[0]-.13000001,terminal:true,react(t,s){calls.push([t,...s]);s[0]*=2;}},
      {id:'c',direction:'falling',value:(_,s)=>s[0]-.13}]});
  const result=solver.advance(.6);
  assert.equal(result.terminal,'b');assert.equal(result.events.length,2);
  return {result,calls,saved:solver.snapshot()};
});
check('falling',create=>{
  const solver=create({initial:[1],step:.5,derivative(_t,_s,d){d[0]=-1;},
    events:[{id:'fall',direction:'falling',value:t=>.5-t,react(t,s){s[0]=0;}}]});
  return solver.advance(1);
});
for(const options of [{initial:null},{initial:[]},{method:'x'},{method:'semi-implicit'},{absoluteTolerance:0},
  {events:[{id:'wrong/name',value:()=>1}]},{maxSteps:-1},{invariants:{a:{measure:()=>NaN}}}])
  check('settings',create=>failure(()=>create({initial:[0],derivative:rate,...options})));
for(const options of [{derivative(){}},{maxSteps:1},{events:[{id:'bad',value:()=>NaN}]},
  {events:[{id:'bad',value:t=>t-.05,react(t,s){s[0]=Infinity;}}]},
  {method:'adaptive',minStep:.1,absoluteTolerance:1e-20,relativeTolerance:0,derivative(t,s,d){d[0]=Math.exp(t);}},
  {method:'semi-implicit',initial:[1,1],acceleration(){}},{derivative(){throw Error('callback');}}]){
  check('rollback',create=>{
    const solver=create({initial:[0],step:.1,derivative:rate,...options}),before=solver.snapshot();
    const error=failure(()=>solver.advance(.3));assert.deepEqual(solver.snapshot(),before);
    return [error,before];
  });
}
check('busy guard',create=>{
  let solver;
  const errors=[];
  solver=create({initial:[0],step:1,derivative(t,s,d){
    errors.push(failure(()=>solver.advance(1)),failure(()=>solver.reset()),failure(()=>solver.restore(solver.snapshot())));
    d[0]=t;
  }});
  const result=solver.advance(1);
  return [result,errors,failure(()=>solver.advance(0)),failure(()=>solver.restore({})),solver.snapshot()];
});
report();
