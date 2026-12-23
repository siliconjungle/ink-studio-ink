import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/cultures.mjs';
import {installCultures} from '../web/portcurve.mjs';
const {near,report}=suite('retained Gray–Scott charts');
const ref=original.KIT.procedural.growth.grayScott.create;
let next;
installCultures({ink:name=>{assert.equal(name,'portcurve_cultures');return I;},
  provide(path,fn){assert.equal(path,'KIT.procedural.growth.grayScott.create');next=fn;}});
const charts=[{id:'a',width:6,height:4,mask:({x,y})=>x!==1||y!==2},
  {id:'b',width:4,height:5,carrier:{sample:([u,v])=>({p:[v*2,u*v,u*3]})}}];
function run(create,reverse,xyz){
  const trace=[],seams=[{a:['a','u1'],b:['b','v0'],reverse,weight:2}];
  const sim=create({charts,seams,dt:.7,initial:({x,y})=>[.45+.02*x,.14+.02*y],feed:({index})=>.025+.001*index,
    flow(cell,clock){
      trace.push([cell,clock]);
      if(!cell.index)return null;
      return xyz?[.6,-.1,.05]:[.3,-.2];
    }});
  const field=sim.field('a');
  const out=[sim.charts,sim.checkpoint(),field.dimensions,field.channels];
  function save(){
    out.push(sim.checkpoint(),sim.revision,field.revision);
    assert.equal(field.frame(),sim.frame('a'));
    for(const id of ['a','b']){
      const frame=sim.frame(id);
      for(const key of field.channels){
        out.push(frame.data(key));
        for(const [u,v] of [[0,0],[1,1],[.2,.55],[.97,.5],[.2,.64]])out.push(frame.sample(key,u,v));
      }
    }
  }
  out.push(sim.brush({chart:'a',at:[1,.5],radius:3.25,values:{u:.2,v:.7,feed:.12}}));
  save();
  sim.step(2);save();
  const checkpoint=sim.checkpoint();
  out.push(sim.brush({chart:'b',at:[.25,0],radius:2,falloff:'flat',mode:'add',values:{v:.25,kill:-.02}}));
  sim.step(3,{flow:null});save();
  sim.restore(checkpoint);save();
  sim.reset();save();
  return {out,trace};
}
for(const reverse of [false,true])for(const xyz of [false,true])near(run(ref,reverse,xyz),run(next,reverse,xyz),'seams',0);
for(const action of [sim=>sim.step(2,{flow:()=>[100,1]}),sim=>sim.step(1,{flow:()=>[NaN,0]}),
    sim=>sim.brush({chart:'z'}),sim=>sim.restore({}),sim=>sim.step(2,{flow:()=>sim.reset()})]){
  const values=[ref,next].map(create=>{
    const sim=create({charts});
    try{action(sim);}catch(e){return [e.name,e.message,sim.checkpoint()];}
    assert.fail('expected invalid change');
  });
  near(...values,'rollback',0);
}
report();
