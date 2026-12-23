import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {surface} from '../web/portmesh-surface.mjs';

const {near,calls,vec,report}=suite('MeshUV');
const ref=original.MeshUV, api=surface(I), check=calls(ref,api);
function fails(name,...args){
  assert.throws(()=>ref[name](...args),err=>{
    assert.throws(()=>api[name](...args),{name:err.name,message:err.message});
    return true;
  });
}
const points=[[0,0,0],[1,0,0],[0,1,0],[1,1,0],[0,1,0]];
const triangles=[[0,1,2],[1,3,4]];
const a=[[0,0],[1,0],[0,1]], b=[[1,0],[1,1],[0,1]],uvs=[a,b];
check('validate',points,triangles,uvs);
check('validate',points,triangles);
check('validate',points,triangles,[a,null],true);
fails('validate',points,[[1,1,2]]);
fails('validate',points,triangles,[a,null]);
fails('validate',[[0,0,1000001]],[]);
fails('validate',points,[[0,1,2.5]]);
fails('topology',points,triangles,uvs,[[0,3]]);
fails('topology',points,triangles,uvs,[],[[1,1]]);
fails('inspect',{points,triangles});
fails('inspect',{points,triangles,uvs},{size:[1]});
for(const coords of [uvs,[a,null],[a,a],[a,[[1+1e-7,0],b[1],b[2]]],[a,[[1,0],[1,0],[1,0]]]]){
  for(const args of [[],[[[1,2]]],[[],[[1,4]]]]){
    assert.deepEqual(api.topology(points,triangles,coords,...args),ref.topology(points,triangles,coords,...args));
    for(const options of [{},{maxChecks:1,size:[16,8]},{padding:0}]){
      check('inspect',{points,triangles,uvs:coords,protectedSeams:args[0],cutSeams:args[1]},options);
    }
  }
}
check('topology',points,triangles);
check('topology',points,[...triangles,triangles[0]],[a,b,a]);
check('metrics',points);
check('metrics',[points[0],points[0],points[2]],a);
check('metrics',points,a.toReversed());
check('overlaps',a,b);
check('overlaps',a,b,-.01);
const crop={x:1,y:2,width:7,height:9},image={width:10,pixels:Uint8Array.from({length:480},(_,i)=>[0,100,255][i%3])};
function spans(api,t,limit,early){
  const work={rows:1,limit}, hits=[];
  const done=api.scanSampled(t,crop,work,(...args)=>{hits.push(args);if(early)return false;});
  return {work,hits,done};
}
const tris=[a,b,[[1,2],[8,2],[1,11]],[[3,3],[3,3],[3,3]],[[1,3],[2,3+1e-9],[4,3]]];
for(let i=0;i<60;i++){
  const t=Array.from({length:3},()=>vec(2,15));
  check('metrics',Array.from({length:3},()=>vec()),t);
  check('overlaps',a,t);
  check('inspect',{points,triangles,uvs:[a,t]},{size:[7,13],padding:20});
  tris.push(t);
}
for(const t of tris){
  for(const limit of [1,4,100])for(const early of [true,false])near(spans(ref,t,limit,early),spans(api,t,limit,early));
  for(const sampled of [false,true])check('texelMask',[t],10,12,{sampled});
}
check('texelMask',[],0,0);
for(const budget of [undefined,0,15])check('sampleCoverage',[[a],tris,tris.slice(3),[]],crop,image,budget);
const rows=tris.slice(0,14).map((after,face)=>({after,before:face%2?a:b,material:face%3,changed:face%4===0,face}));
function events(api,n){
  const events=[];
  const scan=api.scanOverlaps(rows,r=>r.after,n,(a,b)=>events.push([a.face,b.face]),(a,b)=>a.changed||b.changed);
  const changed=api.changedOverlaps(rows,n,(...ids)=>events.push(ids));
  return {scan,changed,events};
}
for(const n of [0,3,1000])near(events(ref,n),events(api,n));
report();
