import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/spatial.mjs';
import {spatialFields} from '../web/portsocial-spatial.mjs';
const ref=original.KIT.world.spatialFields,port=spatialFields(I,original.KIT),s=suite('world spatial fields');
function run(test,api){
  try{return test(api);}catch(e){return {error:[e.name,e.message]};}
}
function check(test){
  const before=run(test,ref),after=run(test,port);
  assert.deepStrictEqual(after,before);
  s.near(before,after,'spatial',0);
  return after;
}
for(const axes of ['x','y','z','xy','yz','xz','xyz']){
  const n=axes.length,bounds={min:Array(n).fill(-1),max:Array(n).fill(3)};
  for(const point of [bounds.min,bounds.max,s.vec(n),s.vec(n,10),Array(n).fill(NaN)]){
    for(const open of [false,true])check(api=>api.inside(point,bounds,open));
  }
  check(api=>api.checkBounds(bounds,n));
  check(api=>api.checkBounds({min:bounds.max,max:bounds.min},n));
  for(const type of ['number','vec2','vec3','category']){
    const categories=['a','b','c'];
    const make=i=>type==='number'?i/7:type==='vec2'?[i,-i]:type==='vec3'?[i,2/i,i*i]:categories[i%3];
    for(const value of [make(2),null,NaN,Array(2),[1,2,Infinity],'other']){
      check(api=>api.matches({type,spatial:{categories}},value));
    }
    for(const sampling of type==='category'?['nearest']:['nearest','linear']){
      const descriptor={type,spatial:{axes,bounds,sampling,categories}};
      const counts=[3,2,1].slice(0,n);
      const values=Array.from({length:counts.reduce((a,b)=>a*b)},(_,i)=>make(i+1));
      const points=[bounds.min,bounds.max,new Float64Array(bounds.min),Array(n).fill(0),Array(n).fill(1),s.vec(n,2),s.vec(n,3)];
      const rows=check(api=>{
        const copy=values.slice(),sample=api.grid(descriptor,{counts,values:copy});
        const result=points.flatMap(point=>[sample(point,false),sample(point,true)]);
        copy[0]=make(43);
        const changed=sample(bounds.min,true);
        return {result,changed,identity:copy[0]===changed.value};
      });
      assert.ok(!rows.error);
    }
  }
}
const descriptor={type:'number',spatial:{axes:'x',sampling:'linear',bounds:{min:[1],max:[1]}}};
for(const spec of [null,{counts:[0]},{counts:[2],values:[1]},{counts:[2],values:[1,2]},{counts:[1],values:[Infinity]}]){
  check(api=>api.grid(descriptor,spec));
}
function read(api,spec,point,frame,explain){
  const ctx={target:{point},args:{explain},system:'scene',field:'velocity',tick:2,time:.4};
  const field=api.define(spec,context=>({status:'ok',value:spec.type==='number'?context.point[0]:context.point,source:{id:1}}));
  const result=field.read(ctx,()=>frame);
  return {result,point:ctx.point,explain:ctx.explain,identity:ctx.point===point,frozen:Object.isFrozen(field.spatial)};
}
const frame={point:[1,2,3],rotation:[[0,1,0],[-1,0,0],[0,0,1]]};
for(const spec of [{type:'number',axes:'xz'},{type:'vec3',space:{entity:'rig'}},{type:'vec3'},{type:'category'},
  {type:'number',axes:'x',bounds:{min:[0],max:[1]},boundary:'half-open'},{type:'bad'}]){
  for(const point of [null,[1,2],[1,2,3],[0,0,0]])for(const explain of [true,false]){
    check(api=>read(api,spec,point,frame,explain));
    check(api=>read(api,spec,point,null,explain));
  }
}
s.report();
