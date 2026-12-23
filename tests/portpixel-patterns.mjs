import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/patterns.mjs';
import {installPatterns} from '../web/portpixel-patterns.mjs';
const {near,report,random}=suite('pixel surface patterns');
const ref=original.KIT.pixel,api={};
installPatterns({ink:name=>{assert.equal(name,'portpixel_patterns');return I;},
  original:()=>ref,load:path=>api[path.split('.').at(-1)],
  provide(path,fn,{partial}){
    const name=path.split('.').at(-1);
    assert.equal(typeof ref[name],'function');assert.equal(partial,name==='evaluators');api[name]=fn;
  }});
const patterns=['masonry','planks','tiles','thatch'];
const r=[3,8,11,2,6,7,100];
function observe(material,args){
  const tex=material.tex(...args),cell=material.cellAt??material.cell;
  const key=cell(...args),{body,above,below,left,kc}=ref.CELL;
  return {tex,key,body,above,below,left,kc};
}
const cases=Array.from({length:240},(_,i)=>[random()*20-10,random()*24-12,random()*15-7,
  i%2?1:.2,random()*1.5-.25,random()-.5,random()-.5,false,[undefined,.02,.16,.31,.6][i%5]]);
cases.push([0,0,0,1,0,0,0],[1,0,-1,0,.5,-1,0]);
for(const kind of patterns){
  for(const o of [{r},{r,px:.025,seed:13,width:4,along:'y',notch:.8,stone:[5,3],bundle:3,course:4},
    {r,px:.2,seed:-3,tile:[4,3],along:'z',vary:.7,joint:0,droop:0,fl:true}]){
    const a=ref[kind](o),b=api[kind](o);
    assert.equal(b.r,o.r);
    near(a.pat,b.pat,kind,0);
    for(const args of cases)near(observe(a,args),observe(b,args),kind,0);
  }
}
const world={detail:17,pats:patterns.map(kind=>({kind,o:{r}}))};
const a=ref.evaluators(world),b=api.evaluators(world);
for(let i=0;i<a.length;i++)for(const args of cases)near(observe(a[i],args),observe(b[i],args),'evaluators',0);
assert.equal(Object.keys(api).length,5);
report();
