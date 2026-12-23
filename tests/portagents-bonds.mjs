import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/bonds.mjs';
import {installBonds} from '../web/portagents.mjs';

const ref=original.KIT.world.materialBonds,{near,report}=suite('material bonds'),api={};
installBonds({ink(name){assert.equal(name,'portagents_bonds');return I;},provide(path,fn,{partial}){
  const key=path.split('.').at(-1);
  assert.equal(path,'KIT.world.materialBonds.'+key);
  assert(!partial&&!api[key]);api[key]=fn;
}});
assert.deepEqual(Object.keys(api).sort(),Object.keys(ref).sort());
function compare(name,run){
  const expected=run(ref),actual=run(api);
  assert.deepEqual(actual,expected,name);near(expected,actual,name,0);
  return actual;
}
function rejects(name,run){
  compare(name,w=>{try{run(w);}catch(e){return [e.name,e.message];}assert.fail('expected '+name);});
}
const ids=[2,5,6,9,11,12,19],cells=Object.fromEntries(ids.map(k=>[k,{k,t:300+k}]));
const adjacent={2:[5,6,-1],5:[9,2,-1],6:[9,2,-1],9:[11,6,5],11:[12,9],12:[19,11],19:[12]};
const spec={strength:6,thermal:.5,minCoolingRate:2,impact:1.2};
const seam={cells:[9,5],strength:.5};
const prepare=(w,raw)=>w.prepare(raw,ids,x=>x,adjacent);
for(const raw of [null,{bad:true},{thermal:-1},{impact:'0'},{strength:1e10},{seams:null},{seams:[null]},
  {seams:[seam,seam]},{seams:[seam,{...seam,cells:[5,9]}]},{seams:[{...seam,cells:[-1,2]}]},{seams:[{...seam,cells:[2,12]}]},{seams:[{...seam,strength:0}]}])
  rejects('prepare',w=>prepare(w,raw));
compare('defaults',w=>prepare(w,{}));
const setup=compare('prepare',w=>prepare(w,{...spec,seams:[seam]}));
assert.equal(setup.overrides.get('5/9'),.5);
const state=compare('create',w=>{
  const order=[],s=w.create(setup,cells,adjacent,row=>{order.push(row.k);return row.t;});
  assert.equal(s.spec,setup.spec);assert.deepEqual(order,ids);return s;
});
compare('validate',w=>w.validate(state,cells,adjacent));
for(const damage of [0,.49,.5,1,NaN])compare('intact',w=>w.intact({strength:.5,damage}));
for(const [energy,cold] of [[0,0],[1,0],[0,3],[8,1],[1000,200]]){
  const loads=[{cell:2,energy},{cell:19,energy:energy/2},{cell:999,energy:12}];
  const next=compare('update',w=>{
    const order=[],result=w.update(state,cells,loads,.25,adjacent,row=>{
      order.push(row.k);return row.t-(row.k===9?cold:0);
    });
    assert.deepEqual(order,ids);
    assert.equal(result.fracture.spec,setup.spec);
    result.fracture.bonds.forEach((b,i)=>assert.equal(b===state.bonds[i],b.damage===0));
    return result;
  }).fracture;
  const groups=compare('components',w=>w.components(cells,next.bonds));
  compare('second impact',w=>w.update(next,cells,loads,.25,adjacent,row=>row.t));
  for(const group of groups){
    const part=compare('subset',w=>w.subset(next,group));
    compare('component validation',w=>w.validate(part,Object.fromEntries(group.map(k=>[k,cells[k]])),adjacent));
  }
  if(groups.length>1)rejects('disconnected',w=>w.validate(next,cells,adjacent));
}
compare('disabled impact',w=>w.update({...state,spec:{...spec,impact:0}},cells,null,0,adjacent,row=>row.t));
for(const mutate of [s=>s.spec.thermal=-1,s=>s.bonds.pop(),s=>s.bonds[0].damage=-1,
  s=>s.bonds[0].a=9,s=>s.faces[2]=1,s=>s.faces[2]=4,s=>s.faces[2]=64,s=>s.samples[9]=NaN,
  s=>s.bonds[0].damage=6,s=>s.samples[9]=-274,s=>s.extra=true]){
  const bad=structuredClone(state);mutate(bad);
  rejects('invalid saved state',w=>w.validate(bad,cells,adjacent));
}
report();
