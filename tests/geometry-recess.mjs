import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {recessedProfiles} from '../web/geometry-recess.mjs';
import {triangulation} from '../web/geometry-delaunay.mjs';
import {proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';
import {functions as D} from '../build/geometry/delaunay.mjs';
import * as recess from '../build/geometry/recess.mjs';
import * as grid from '../build/geometry/recess_grid.mjs';

const {near,vec,report}=suite('Radial and triangulated recessed profile meshes, fields and streamed samples');
const P=original.KIT.procedural,A=P.geometry.recessedProfile;
const builder=proceduralMesh(M,original.KIT.mesh,P.transforms.local,P.data).builder;
const B=recessedProfiles(recess,grid,P.data,builder,triangulation(D,P.data).triangulatePolygon);
const box=(x,y,w,h)=>[[x,y],[x+w,y],[x+w,y+h],[x,y+h]];
const circle=(x,y,r,n)=>Array.from({length:n},(_,i)=>[x+r*Math.cos(2*Math.PI*i/n),y+r*Math.sin(2*Math.PI*i/n)]);
const square=box(-1,-1,2,2),hole=box(-.5,-.5,1,1);
const notch=[[-1,-1],[1,-1],[1,1],[.5,1],[.5,-.5],[-.5,-.5],[-.5,1],[-1,1]];
const base={outline:square,recess:hole,span:[-.5,.7],inset:.4};
const materials={'front':{material:'timber'},'recess-back':{material:'ceramic'},'reveal':{surface:'inside'}};
function samples(s,spacing){
  const rows=[];
  try{
    const result=s.sample(spacing,p=>rows.push(p));
    return {rows,result};
  }catch(error){return {rows,type:error.name,error:error.message};}
}
function compare(options,spacing=.39){
  const a=A(options),b=B(options);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.bounds)&&Object.isFrozen(b.bounds.max));
  near(a.bounds,b.bounds,'bounds',0);
  const queries=[[0,0,.3],[0,0,.7],[-.5,.5,.7],[-1,.5,.7],[1,1,-.5],[.5,.5,.3],
    ...Array.from({length:127},()=>vec(3,1.2))];
  for(const q of queries){
    near(a.distance(q),b.distance(q),'signed distance',0);
    near(a.surfaceAt(q),b.surfaceAt(q),'closest bounded surface',0);
  }
  const meta={owner:'cabinet',surface:'outer'};
  for(const overrides of [materials,null])near(a.mesh(meta,overrides),b.mesh(meta,overrides),'mesh',0);
  const expected=samples(a,spacing);
  assert.ok(expected.rows.length&&!expected.error);
  near(expected,samples(b,spacing),'sample order',0);
  assert.throws(()=>b.sample(spacing,()=>{throw Error('stop');}),/stop/);
  for(const value of [0,Infinity,-.1])assert.throws(()=>b.sample(value,()=>{}),/positive spacing/);
  return b;
}
for(const center of [undefined,null]){
  compare({...base,center});
  compare({...base,center,outline:square.slice().reverse(),recess:circle(.1,.1,.44,7).reverse()});
  compare({...base,center,outline:circle(0,0,1,16),recess:circle(0,0,.5,8)});
}
compare({...base,center:[1,.5],outline:circle(1,.5,1,9),recess:box(.7,.2,.4,.6)},.1);
compare({...base,center:null,outline:notch,recess:box(-.9,-.8,.3,1.5)},.045);
compare({center:null,outline:box(0,0,.06,3),recess:box(.01,.02,.03,2.8),inset:.02,span:[0,.04]},.017);

for(const spec of [{...base,span:[0,5000]},{...base,center:null}]){
  const spacing=spec.center===null?1e-12:.1;
  const expected=samples(A(spec),spacing);
  assert.equal(expected.type,'RangeError');
  near(expected,samples(B(spec),spacing),'work budget prefix',0);
}
for(const spec of [{center:[-1,0]},{center:[0,NaN]},{span:[1,1]},{inset:0},{inset:2},
  {outline:notch},{center:null,recess:box(1,1,1,1)},{recess:square},{recess:[[1,2],[2,2]]},
  {outline:square.concat(square)},{outline:notch,center:null,recess:box(-.8,.4,1.6,.2)}]){
  let message;
  try{A({...base,...spec});}catch(error){message=error.message;}
  assert.ok(message);
  assert.throws(()=>B({...base,...spec}),error=>error.message===message);
}
report();
