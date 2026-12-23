import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {dualSurfaces} from '../web/geometry-dual.mjs';
import {hermite} from '../web/geometry-hermite.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as D} from '../build/geometry/dual.mjs';
import {functions as H} from '../build/geometry/hermite.mjs';
import {functions as S} from '../build/geometry/spatial.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';

const {near,report}=suite('Surface Nets and dual contours, signed lattices, edge ownership and budgets');
const P=original.KIT.procedural,A=P.geometry;
const builder=proceduralMesh(M,kitMesh(M,F,L),P.transforms.local,P.data).builder;
const B=dualSurfaces(D,hermite(H,builder),P.data,spatial(S),A.sdfSampling.grid);
const box={min:[-1,-1,-1],max:[1,1,1]};
const sphere=(x,y,z)=>Math.hypot(x,y,z)-.735;
const plane=(x,y,z)=>x-.3*y+.1*z;
function replay(name,sdf,options,bounds=box,custom=false){
  function sample(api){
    const calls=[];
    const field=(x,y,z)=>{calls.push([x,y,z]);return sdf(x,y,z);};
    if(custom)A.sdfSampling.setGrid(field,{
      sample:field,
      fill(xs,ys,zs,out){
        calls.push([xs,ys,zs]);
        let index=0;
        for(const z of zs)for(const y of ys)for(const x of xs)out[index++]=sdf(x,y,z);
      }
    });
    const normal=options.normal&&((...p)=>{calls.push(['normal',...p]);return options.normal(...p);});
    const surface=api[name](field,bounds,{...options,normal});
    assert.ok(Object.isFrozen(surface)&&Object.isFrozen(surface.points));
    const {mesh,fieldSamples,...state}=surface;
    if(fieldSamples){
      const initial=fieldSamples()[0];
      fieldSamples()[0]=123;
      assert.equal(fieldSamples()[0],initial);
    }
    const value=mesh({owner:'cliff',material:'rock'});
    return {state,calls,values:fieldSamples?.(),value};
  }
  near(sample(A),sample(B),name);
}
for(const name of ['dualContour','surfaceNets']){
  replay(name,sphere,{cell:.33,normal:(x,y,z)=>[x,y,z],captureField:true,refine:4});
  replay(name,plane,{cell:.43,topology:false,refine:0,iso:-.2});
  replay(name,sphere,{cell:.46,iso:.015,captureField:true},box,true);
  replay(name,(x,y,z)=>Math.max(Math.abs(x)-.42,Math.abs(y)-.33,Math.abs(z)-.56),{cell:.345,refine:1},
    {min:[-1,-.8,-.91],max:[1,.72,.94]});
}
replay('dualGrid',()=>.6,{cell:.7});
replay('dualGrid',x=>x+1e-15,{cell:.5,captureField:true});
replay('dualGrid',(x,y,z)=>Math.sin(7*x+2*y-3*z),{cell:.25,refine:0,normal:()=>[0,0,0]});
const latticeBounds={min:[-4,-3,-3],max:[4,4,3]},ownedEdges={min:[-2,-1,-1],max:[1,2,2]};
for(const owned of [undefined,latticeBounds,ownedEdges]){
  replay('dualGrid',plane,{cell:.25,latticeBounds,ownedEdges:owned,crossingKeys:true,captureField:true});
}
replay('dualGrid',x=>x-.22,{cell:.125,normal:()=>[1,0,0]}, {min:[-32,0,0],max:[32,.125,.125]});

function reject(field,options,bounds=box){
  const run=api=>{
    let calls=0;
    const fn=field&&((...p)=>{calls++;return field(...p);});
    try{api.dualGrid(fn,bounds,options);}catch(error){return {calls,name:error.name,message:error.message};}
    assert.fail('Expected rejection');
  };
  near(run(A),run(B),'error');
}
for(const options of [
  {maxCells:1},{maxSamples:124,cell:.5},{maxSamples:125,cell:.5},{method:'other'},{refine:9},
  {normal:1},{cell:0},{cell:Infinity},{iso:NaN},{captureField:2},{crossingKeys:1},{topology:null},
  {latticeBounds:{min:[1,1],max:[3,3]}},{ownedEdges},{latticeBounds,ownedEdges,topology:false},
  {latticeBounds,ownedEdges:{min:[-6,-1,-1],max:[1,1,1]}},
  {cell:.5,normal:()=>[0,0,NaN]}
])reject(plane,options);
reject(null,{});
reject(x=>x>0?NaN:-1,{cell:.4});
reject(plane,{cell:1e-6},{min:[0,0,0],max:[1e6,1,1]});
reject(plane,{}, {min:[1,1,1],max:[-1,-1,-1]});
report();
