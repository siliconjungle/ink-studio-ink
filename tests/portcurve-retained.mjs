import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/retained.mjs';
import {installRetained} from '../web/portcurve.mjs';

const {near,report}=suite('retained curves');
const before=original.KIT.curve,after={retained:{},bend:{}};
installRetained({ink:key=>{assert.equal(key,'portcurve_retained');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,{partial}){
    const [group,key]=path.split('.').slice(-2);
    assert(partial);
    assert.equal(fn.length,before[group][key].length);
    after[group][key]=fn;
  }});
const exact=(a,b,label)=>near(a,b,label,0);
const points=[{id:'a',position:[0,0,0],outHandle:[.2,.1,0]},
  {id:'b',position:[1,.2,.1],inHandle:[-.4,.2,0],outHandle:[.4,-.3,.4],radius:.15,tilt:.25},
  {id:'c',position:[2,0,.2],inHandle:[-.2,0,.1],tilt:-.5}];
const segments=[{id:'ab',from:'a',to:'b'},{id:'bc',from:'b',to:'c'}];
const input={id:'wire',format:'ink-studio/retained-splines',version:1,
  splines:[{id:'rail',points,segments}],attachments:[.1,.4,.8].map((t,i)=>({id:'pin'+i,spline:'rail',segment:'ab',t}))};
for(const closed of [false,true]){
  const source=closed?{...input,splines:[{id:'rail',closed,points,segments:[...segments,{id:'ca',from:'c',to:'a'}]}]}:input;
  const paths=[before,after].map(({retained:r})=>{
    const doc=r.create(source);
    assert(Object.isFrozen(doc));
    assert.equal(r.create(doc),doc);
    const rail=r.compile(doc);
    assert.equal(r.compile(doc,'rail'),rail);
    const values=[-.4,0,.01,.3,.5,.9,1,1.2].map(t=>{
      const d=t*rail.length;
      return [rail.evaluate(t),rail.frame(d),rail.radiusAt(d),rail.curvature(d),
        t>=0&&t<=1?[rail.locate(t),rail.anchor('ab',t)]:null];
    });
    return {doc,revision:r.revision(doc),inspect:r.inspect(doc),points:rail.points,sections:rail.sections,
      values,closest:rail.closest([1,1,1]),snapshot:rail.snapshot()};
  });
  exact(...paths,'compile');
}
const split={op:'split',segment:'ab',t:.4,point:'d',rightSegment:'db'};
const cut={op:'cut',point:'b',newStart:'e',newSpline:'next'};
const join={op:'join',first:'rail',second:'next'};
for(const operations of [[split],[cut],[cut,join],[{op:'set-point',point:'a',position:[0,.1,0]},split]]){
  const results=[before,after].map(({retained:r})=>{
    const plan=r.plan(input,{operations,revision:r.revision(input)});
    return {report:plan.report,document:plan.document,mapped:[0,.1,.6,1].map(t=>plan.mapStation('rail',t))};
  });
  exact(...results,'plan');
}
const motion={format:'ink-studio/curve-bend',version:1,spline:'rail',origin:[0,0,0],axis:[1,0,0],toward:[0,1,0],
  length:2,keys:[{time:0,angle:0},{time:.5,angle:1e-9},{time:1,angle:-1.5}]};
const [a,b]=[before,after].map(k=>k.bend.create(input,motion));
exact(a.duration,b.duration,'duration');
for(const t of [0,.1,.5,.9,1,3])exact(a.sample(t),b.sample(t),'bend');
for(const invalid of [k=>k.retained.create({}),k=>k.retained.compile(input,'unknown'),
  k=>k.retained.plan(input,{operations:[split],revision:'stale'}),k=>k.retained.plan(input,{operations:[{...split,t:0}]}),
  k=>k.bend.create(input,{...motion,toward:motion.axis}),k=>k.bend.create(input,motion).sample(-1)]){
  assert.throws(()=>invalid(after),e=>{assert.throws(()=>invalid(before),{name:e.name,message:e.message});return true;});
}
const dense={...input,attachments:Array.from({length:97},(_,i)=>({
  id:'tie'+i,spline:'rail',segment:i%2?'ab':'bc',t:i/96
}))};
const batched=[before,after].map(k=>{
  const path=k.retained.compile(dense);
  const plan=k.retained.plan(dense,{operations:[split,cut]});
  const bend=k.bend.create(dense,{...motion,axis:[-2,3,1],toward:[1,2,4]});
  return {parameters:path.parameters,breaks:path.breaks,sampling:path.sampling,
    attachments:k.retained.inspect(dense).attachments,report:plan.report,pose:bend.sample(.875)};
});
exact(...batched,'interleaved attachments across split and cut');
report();
