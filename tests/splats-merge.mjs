import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as M} from '../build/splats/merge.mjs';
import {functions as L} from '../build/splats/lod.mjs';
import {installLod} from '../web/splats-lod.mjs';
const {near,report,random}=suite('Gaussian LOD pair selection, seam protection, guard rejection and native worlds');
const A=original.KIT.procedural.lod,B={};
installLod({ink:k=>k==='splats_merge'?M:L,provide:(p,f)=>B[p.split('.').pop()]=f,load:p=>p.split('.').reduce((v,k)=>v[k],original)});
const rows=Array.from({length:55},(_,i)=>({id:'row'+i,position:[i%8*.06,random()*.012,(i>>3)*.075],
  normal:[0,1,random()*.1],color:[.25+random()*.06,.3,.4],opacity:.8,radius:.035,protect:i%17===0}));
const mixed=rows.map((v,i)=>({...v,owner:i%11?'a':'b'}));
for(const input of [[],rows.slice(0,5),rows,mixed]){
  for(const options of [{},{ratio:.12,candidateLimit:1},{maxPairs:3},{maxSeamPairs:4},{guard:()=>false},
    {maxRadius:.01},{lockSeams:false,maxPairs:7},{target:0},{viewDirections:[[1,0,0]]}]){
    near(A.mergeSplats(input,options),B.mergeSplats(input,options),'merge');
  }
}
const packed=A.packSplats(rows.map(v=>({...v,covariance:[.002,0,0,.001,0,.002]})));
near(A.reduceWorld(packed),B.reduceWorld(packed),'world');
assert.throws(()=>B.mergeSplats(rows,{guard:()=>null}),TypeError);
report();
