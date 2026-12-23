import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/filters.mjs';
import {functions as core} from '../build/portcurve/core.mjs';
import {installFilters,installCore} from '../web/portcurve.mjs';
const {near,report}=suite('continuous cellular convolution');
const next={presets:{}},before=original.KIT.cellular.continuous;
const studio={
  ink:name=>({portcurve_filters:I,portcurve_core:core})[name],
  original:path=>assert.fail('unexpected original '+path),
  provide(path,fn){
    if(path.startsWith('KIT.cellular.continuous.')){
      const parts=path.split('.');
      (parts.length===5?next.presets:next)[parts.at(-1)]=fn;
    }
  }
};
installCore(studio,undefined,installFilters(studio));
const compare=(name,fn)=>near(fn(before),fn(next),name,0);
function simulate(c,width,height,boundary,preset){
  const calls=[];
  const k=c.kernel({taps:[[0,0,.17],[1,0,-.3],[-2,1,.4],[0,2,.3],[1,0,.12]],normalize:'l1'});
  const options=preset?c.presets[preset]({radius:2.5}):{
    channels:['life','aux'],neighborhoods:{
      signal:{channel:'life',kernel:k},feedback:{channel:'aux',kernel:k},shared:{channel:'life',kernel:k}
    },
    rule({state,fields,x,y,tick,time}){
      calls.push([state,fields,x,y,tick,time]);
      return {life:state.aux+fields.signal*.45,aux:Math.abs(fields.feedback)};
    }
  };
  const sim=c.create({...options,width,height,boundary,
    initial:{life:({x,y})=>((x*7+y*3+1)%17)/17,...(!preset&&{aux:.7})},mask:({x,y})=>x===1?.4:y===2?0:1});
  const out=[k,sim.checkpoint(),sim.center(0,0)];
  function capture(){
    const frame=sim.frame();
    assert.equal(frame,sim.frame());
    for(const name of sim.channels)out.push(frame.data(name),frame.sample(name,.45,.2),frame.sample(name,1,1));
    out.push(sim.checkpoint(),frame.get(0,0));
  }
  capture();
  sim.edit([{x:0,y:0,locked:true},...(width>1?[{x:1,y:0,blocked:true}]:[])]);
  sim.inject({at:[.35,-.75],radius:3.25,values:{life:.4}});
  sim.step(2);capture();
  const saved=sim.checkpoint();
  sim.inject({at:[0,0],mode:'replace',falloff:'flat',radius:2,values:{life:.2}});
  sim.setMask(.8);sim.step();capture();
  sim.restore(saved);capture();
  sim.reset();capture();
  return {calls,out};
}
for(const boundary of ['empty','wrap']){
  for(const [w,h] of [[1,1],[3,5],[8,4],[7,2]])compare(boundary,c=>simulate(c,w,h,boundary));
  for(const name of ['smoothLife','lenia'])compare(name,c=>simulate(c,6,5,boundary,name));
}
for(const spec of [{taps:[]},{taps:[[0,0,1],[0,1,-1]]},{taps:[[65,0,1]]},{taps:[[0,0,0]]}]){
  compare('invalid kernel',c=>{try{c.kernel(spec);}catch(e){return [e.name,e.message];}assert.fail();});
}
compare('rollback',c=>{
  const sim=c.create({width:2,height:2,channels:['a'],initial:{a:.4},rule:({x})=>({a:x?NaN:1})});
  assert.throws(()=>sim.step(),RangeError);
  return sim.checkpoint();
});
report();
