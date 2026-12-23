import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {sampledFields,sampledSDFTrace} from '../web/geometry-sampled.mjs';
import {functions as I} from '../build/geometry/sampled.mjs';
import {functions as R} from '../build/geometry/sampled_trace.mjs';
import {functions as T} from '../build/geometry/sampled_tiles.mjs';

const {near,vec,number,report}=suite('Trilinear sampled SDFs, sparse ray traversal, grazing roots and tile ranges');
const A=original.KIT.procedural.geometry,B=sampledFields(I,R,T);
assert.equal(sampledSDFTrace({}),undefined);
const identity=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1];
const tilted=[.8,0,-.6,0,.2,1,0,0,.6,0,.8,0,0,0,0,1];
function lattice(shape,origin,spacing,fn){
  const values=[];
  const step=typeof spacing==='number'?[spacing,spacing,spacing]:spacing;
  for(let z=0;z<shape[2];z++)for(let y=0;y<shape[1];y++)for(let x=0;x<shape[0];x++)
    values.push(fn(origin[0]+x*step[0],origin[1]+y*step[1],origin[2]+z*step[2]));
  return {shape,origin,spacing,values};
}
function compare(spec){
  const a=A.sampledSDF(spec),b=B.sampledSDF(spec);
  const ref=A.sampledSDFTrace(a),trace=sampledSDFTrace(b);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.bounds)&&Object.isFrozen(b.bounds.min));
  assert.equal(sampledSDFTrace(a),undefined);
  near(a.bounds,b.bounds,'extent',0);
  spec.origin[0]=999;
  spec.values.fill(7);
  for(const v of [a.bounds.min,a.bounds.max,[0,0,0],[.125,.125,.125],[.9999999999,.5,0],
    ...Array.from({length:60},()=>vec(3,1.4))]){
    near(a.sample(...v),b.sample(...v),'sample',0);
    for(const h of [.0001,.04,.6])near(ref.differences(...v,h),trace.differences(...v,h),'difference',0);
  }
  const rays=[[[0,0,0],[1,1,1]],[[1,1,1],[-1,-1,-1]],[[0,0,0],[1,1,0]],[[0,.5,0],[1,0,0]],
    [[.5,0,0],[0,1,0]],[[0,0,2],[0,0,-1]],[[.5,.5,2],[0,0,-1]],[[.125,.125,.125],[-1,0,0]],
    [[-.5,0,0],[1,0,0]],[[3,3,3],[0,0,-1]],[[1,0,0],[Number.MIN_VALUE,0,1]]];
  for(let i=0;i<84;i++){
    const origin=vec(3,2),direction=origin.map(v=>-v+number(.35));
    rays.push([origin,direction]);
  }
  const hintA={cell:-1},hintB={cell:-1};
  for(const [origin,direction] of rays){
    const ray={origin,direction,maxDistance:10};
    near(a.raycast(ray),b.raycast(ray),'first hit '+JSON.stringify(ray),0);
    for(const anyHit of [false,true,true]){
      const expected=ref.trace(origin,direction,0,10,anyHit,hintA);
      const actual=trace.trace(origin,direction,0,10,anyHit,hintB);
      near([expected,hintA],[actual,hintB],'ordered traversal '+JSON.stringify(ray),0);
    }
  }
  for(const view of [identity,tilted])for(const ortho of [false,true])for(const eye of [[0,0,0],[.5,.5,4]]){
    const args=[{view,ortho,pose:{eye}},35.5,87,65];
    near(ref.tileRanges(...args),trace.tileRanges(...args),'camera tiles',0);
  }
  return b;
}
for(const fn of [()=>-1,()=>1,()=>0,(x,y)=>(x-.5)*(y-.5),
  (x,y,z)=>(x-.1)*(y-.55)*(z-.7),(x,y,z)=>x+y+z-1.2]){
  compare(lattice([2,2,2],[0,0,0],1,fn));
}
compare(lattice([18,11,15],[-1,-1,-1],[.125,.18,.17],(x,y,z)=>Math.hypot(x,y,z)-.68));
compare(lattice([35,8,6],[-1,-1,-1],[.0625,.28,.39],(x,y,z)=>x+.3*y+z*.07));
const b=compare(lattice([67,3,4],[-1,-1,-1],[.03125,.75,.56],(x,y,z)=>Math.hypot(x-.7,y,z)-.31));
for(const ray of [{},{origin:[0,0,0],direction:[0,0,0]},{origin:[0,0,0],direction:[1,1,1],maxDistance:0}])
  assert.throws(()=>b.raycast(ray),/Sampled SDF ray/);
const valid={shape:[2,2,2],origin:[0,0,0],spacing:1,values:Array(8).fill(0)};
for(const bad of [{shape:[1,2,4]},{shape:[500,500,500]},{spacing:[1,1,-1]},{values:[1]},
  {values:Array(8).fill(1e39)},{origin:[1e30,0,0]}]){
  const spec={...valid,...bad};
  let error;
  try{A.sampledSDF(spec);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B.sampledSDF(spec),{name:error.name,message:error.message});
}
report();
