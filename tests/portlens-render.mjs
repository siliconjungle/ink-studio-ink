import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/render.mjs';
import {installRendering} from '../web/portlens.mjs';
const {near,report,vec}=suite('Directional shadow, spatial grade, paint and distances');
const api={},pending=new Set(),S='shadowVolume.',G='spatialGrade.';
const get=path=>path.split('.').reduce((v,k)=>v[k],original.KIT.rendering);
installRendering({ink:key=>{assert.equal(key,'portlens_render');return I;},provide(path,fn){
  const key=path.slice('KIT.rendering.'.length);
  assert.equal(typeof get(key),'function');assert(!pending.has(key));api[key]=fn;pending.add(key);
}});
assert.equal(pending.size,10);
function compare(key,run){
  pending.delete(key);near(run(get(key)),run(api[key]),key,0);
}
const call=(key,...args)=>compare(key,fn=>fn(...args));
function invalid(key,...args){
  let error;
  try{get(key)(...args);}catch(e){error=e;}
  assert(error,key);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
const dir=[.2,.9,-.5],basis=get(S+'axes')(dir),center=[0,0,0,1];
for(const vector of [dir,[0,1,0],new Float32Array(dir)])call(S+'axes',vector);
invalid(S+'axes',[0,-1,0]);
invalid(S+'envelope',[],0,0,3);
for(let i=0;i<20;i++){
  const data=vec(30,3);
  call(S+'envelope',data,5,25,5,2,3,.1);
  call(S+'withinTexel',basis,get(S+'axes')([.2+i*.01,.9,-.5]),32,.5);
}
call(S+'withinTexel',null,basis,32,1);
const boxes=[0,1,2,3,4].map(i=>get(S+'envelope')([i===3?100:0,0,0],0,3,3,i*2,2));
for(const box of boxes)call(S+'inLight',box,center,basis);
call(S+'inLight',boxes[0],null,null);
for(const classify of [undefined,b=>b.first===6?1:b.first===2?-1:0])compare(S+'runs',fn=>{
  const out=[42];assert.equal(fn(boxes,center,basis,out,classify),out);return out;
});
compare(S+'runs',fn=>{
  const out=[],history=[];
  fn(boxes,center,basis,out,b=>{history.push(out.slice());return b.first===6?1:0;});
  return {out,history};
});
for(const side of [2,8,12])for(const scale of [1,side/2])
  call('paint.mip',Uint8Array.from({length:side*side*6},(_,i)=>i*37),side,scale);
invalid('paint.mip',[],1,1);
for(const n of [2,5,17]){
  call('lightField.distances',new Int8Array(n*n),n,.2);
  call('lightField.distances',Int8Array.from({length:n*n},(_,i)=>i%13===1?1:-1),n,.3);
}
invalid('lightField.distances',[0],1,0);
const settings={min:[-2,-1,1],max:[2,3,5],size:[4,3,2]};
const channels={light:(x,y,z)=>x+y*.1-z*.2,heat:(_,y)=>y*.3};
call(G+'bake',settings,channels);
invalid(G+'bake',settings,{a:()=>Infinity});
const grade=api[G+'bake'](settings,channels);
for(const def of [null,original.KIT.rendering.spatialGrade.mask('heat'),{type:'query'}])call(G+'channel',grade,def);
compare(G+'context',fn=>{
  const context=fn(grade,{query:{probe:()=>({status:'custom'})}});
  const at=[.5,.8,2.5],probe=context.query.probe;
  const a=probe('spatial-grade',at);
  assert.equal(probe('spatial-grade',at).value,a.value);
  return [a,probe('other',at),probe('spatial-grade',settings.max),probe('spatial-grade',[0,0,0])];
});
assert.deepEqual([...pending],[]);
report();
