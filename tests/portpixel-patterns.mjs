import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/patterns.mjs';
import {functions as M} from '../build/portpixel/marks.mjs';
import {installPatterns} from '../web/portpixel-patterns.mjs';
const {near,report,random}=suite('pixel surface patterns');
const ref=original.KIT.pixel,api={};
installPatterns({ink:name=>({portpixel_patterns:I,portpixel_marks:M})[name],
  original:()=>ref,load:path=>api[path.split('.').at(-1)],
  provide(path,fn,{partial}){
    const name=path.split('.').at(-1);
    assert.equal(typeof ref[name],'function');assert.equal(partial,false);api[name]=fn;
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
const saved={...ref.VIEW};
function snapshot(material,args){
  const cell=material.cellAt??material.cell;
  const tex=material.tex(...args);
  const key=cell?.(...args);
  const {body,above,below,left,sel}=ref.CELL;
  return cell?{body,above,below,left,tex,key:Number.isNaN(key)?'nan':key}:{tex,sel};
}
const types=['rock','needles','turf','lawn','water'];
try{
  for(const mode of ['off','ortho','perspective']){
    Object.assign(ref.VIEW,{on:mode!=='off',ortho:mode==='ortho',oh:2,fp:.16,t:1.8,x:2,y:2,W:5,H:5,e:[0,0,3]});
    for(const o of [{r},{r,marks:1,tufts:1,clumps:.4,flowers:[[33,.3,42],[35,.1]],tier:3,wind:false,
      yaw:.3,ripples:1,seed:-13,px:.1},{r,shore:x=>x,foam:88,marks:0,base:1,glint:.7}]){
      const world={detail:12,pats:types.map(kind=>({kind,o}))};
      const expected=ref.evaluators(world),actual=api.evaluators(world);
      for(const [i,kind] of types.entries()){
        const a=ref[kind](o),b=api[kind](o);
        near(a.pat,b.pat,kind,0);
        for(let j=0;j<48;j++){
          const args=[random()*1.8-.45,random()-.5,random()*1.2-.6,j%2?.9:.4,random(),0,0,false,[.04,.1,.31][j%3],j%5?undefined:[4,8,9]];
          near(snapshot(a,args),snapshot(b,args),kind+mode,0);
          near(snapshot(expected[i],args),snapshot(actual[i],args),'pinned '+kind+mode,0);
        }
      }
    }
  }
}finally{Object.assign(ref.VIEW,saved);}
assert.equal(Object.keys(api).length,10);
report();
