import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/neural.mjs';
import {installNeural} from '../web/portcurve.mjs';

const before=original.KIT.cellular.learned,after={};
installNeural({ink:key=>{assert.equal(key,'portcurve_neural');return I;},
  load:path=>path.split('.').reduce((obj,key)=>obj[key],original),
  provide(path,fn,opts){
    const name=path.split('.').at(-1);
    assert.equal(!!opts?.partial,name==='create');
    assert.equal(fn.length,before[name].length);
    after[name]=fn;
  }});
const {near,report,number}=suite('portcurve neural');
const exact=(a,b,label)=>near(a,b,label,0);
function model(rate,channels=['x','y','alpha']){
  const perception=['laplacian','sobelX','sobelY','identity'],n=channels.length;
  const layer=(width,height)=>({bias:Float32Array.from({length:height},()=>number(.04)),
    weights:Array.from({length:width*height},()=>number(.12))});
  return {format:'ink-studio/neural-cellular',version:1,channels,perception,alpha:'alpha',updateRate:rate,
    hidden:layer(n*perception.length,5),delta:layer(5,n),seedState:channels.map(()=>1)};
}
for(const boundary of ['empty','wrap'])for(const rate of [.45,1]){
  const spec=model(rate);
  const [a,b]=[before,after].map(api=>{
    const compiled=api.compile(spec);
    assert.equal(api.compile(compiled),compiled);
    assert(Object.isFrozen(compiled)&&Object.isFrozen(compiled.seedState));
    const sim=api.create({model:compiled,width:6,height:4,boundary,seed:-37,bounds:{min:[-1,2],max:[4,4]},
      initial:({x,y})=>[x*.1,y*.3,(x+y)%3===0?.8:0]});
    assert.equal(sim.model,compiled);
    return sim;
  });
  exact(a.model,b.model,'public model');
  function check(){
    exact(a.checkpoint(),b.checkpoint(),'checkpoint');
    const u=a.frame(),v=b.frame();
    assert.equal(v,b.frame());
    exact(u.get(0,0),v.get(0,0),'cell');
    const project=([x,y,z])=>[x,z],bounds={min:[-2,-1,0],max:[6,1,6]};
    const fields=[u,v].map(frame=>frame.source('alpha',{bounds,project,units:'density'}));
    for(const p of [[0,0,3],[-2,0,3],[4,1,4],[8,0,2]])
      exact(...fields.map(field=>field.sample(...p)),'projected source');
    for(const c of [...spec.channels,'missing']){
      exact(u.data(c),v.data(c),'plane');
      for(const xy of [[-1,2],[4,4],[.5,2.1],[1.23,3.91],[3,9]])exact(u.sample(c,...xy),v.sample(c,...xy),'sample');
    }
  }
  check();
  const snapshot=b.frame(),frozen=snapshot.data('x');
  a.step(4);
  for(let i=0;i<4;i++)b.step();
  check();
  const saved=a.checkpoint();
  for(const sim of [a,b]){
    sim.seedAt(1,1);
    sim.edit([{x:2,y:3,state:[.1,.2,1]}]);
    sim.step(3);
  }
  check();
  const erase={at:[.4,3.7],radius:1.4};
  exact(a.erase(erase),b.erase(erase),'erase');
  check();
  exact(frozen,snapshot.data('x'),'old frame');
  for(const sim of [a,b])sim.restore(saved);
  check();
  for(const sim of [a,b])sim.reset();
  check();
  assert.throws(()=>b.restore({...saved,signature:0}),RangeError);
  assert.throws(()=>b.step(0),RangeError);
}
const unstable=model(1,['alpha']);
unstable.delta.bias=[120];
for(const api of [before,after]){
  const sim=api.create({width:1,height:1,model:unstable,initial:[1]});
  const prior=sim.frame();
  assert.throws(()=>sim.step(2),/bounded state range/);
  assert.equal(sim.frame(),prior);
  assert.equal(sim.tick,0);
}
for(const invalid of [null,{}, {...model(1),seedState:[0,0,0]}, {...model(1),perception:['x']}]){
  assert.throws(()=>after.compile(invalid),error=>{
    assert.throws(()=>before.compile(invalid),{name:error.name,message:error.message});
    return true;
  });
}
report();
