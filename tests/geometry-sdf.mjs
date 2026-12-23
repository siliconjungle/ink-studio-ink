import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as I} from '../build/geometry/sdf.mjs';
import {functions as metadata} from '../build/geometry/metadata.mjs';

const {near,number,vec,report}=suite('Sculpt solids, samples and field queries');
const build=makeSculpt(I,metadata,math(m),original.makeSculpt);
function scene(create){
  const B=original.makeBuilder(184),S=create(B,{measureBounds:true});
  S.res=.31;
  const group=S.grp(.24),mat={r:[1,2,3],sdfSpray:{key:'paint'}};
  const solids=[
    S.ball([0,0,0],1,mat,{...group,tag:'ball',objectId:'head',surfaceId:'core'}),
    S.ball([.7,.25,0],[.8,.6,1],mat,{...group,ax:S.AZ,tag:'shoulder'}),
    S.box([-1,0,0],[1,.6,.8],[2,3],{rd:.14,ax:S.AX,tag:'box',target:{castsShadow:false}}),
    S.lathe([1.5,-1,0],2,[.5,.2],{r:[2],omitFromProxy:true},{tag:'lathe'}),
    S.lathe([0,0,1.5],1.5,x=>.5+.14*Math.sin(11*x),mat,{ax:S.AZ,maxRadius:.7,tag:'turned'}),
    S.torus([0,1,0],1,.22,mat,{tag:'halo'}),
    S.tube([[0,0,0],[0,.5,0],[1,1,1],[1,1,1],[0,2,0]],.24,.08,mat,{tag:'tube'}),
    S.tube(Array.from({length:23},(_,i)=>[i/6-2,-.8,Math.sin(i/4)]),t=>.24-.2*t,null,mat,{tag:'wave'}),
    S.ball([0,0,-1],.87,mat,{bump:[.05,1.23],bumpPhase:2,tag:'rough'}),
    S.box([-.2,0,0],[.7,.5,.6],[4,5],{tag:'cut',neg:true,rd:.1})
  ];
  S.ready();
  return {S,solids,proxy:S.proxySdf()};
}
const scenes=[original.makeSculpt,build].map(scene);
near(...scenes.map(({S})=>S.geometryBounds()),'geometry bounds');
near(...scenes.map(({S})=>S.modelBounds(.2)),'model bounds');
for(const [index,a] of scenes[0].solids.entries()){
  const b=scenes[1].solids[index];
  near(a.bc,b.bc,'center');near(a.br,b.br,'radius');near(a.geometryBounds,b.geometryBounds,'bounds');
  near(a.analytic,b.analytic,'analytic');
  near(...scenes.map(({S,solids})=>S.geometryBound(solids[index])),'measurement');
  const sample=shape=>{const out=[];shape.sample((...p)=>out.push(p));return out;};
  near(sample(a),sample(b),'samples '+index);
  for(let i=0;i<128;i++){
    const p=vec(3,3);
    near(a.sd(...p),b.sd(...p),'distance '+index);
    near(a.sourceLocal(p),b.sourceLocal(p),'local');
    if(a.along)near(a.along(...p),b.along(...p),'along');
  }
}
for(let i=0;i<1024;i++){
  const p=vec(3,3);
  const run=({S,proxy})=>[S.surfaceAt(...p,true),S.sdf(...p),S.sdf.forShadow(...p),proxy(...p)];
  near(...scenes.map(run),'surface '+i);
}
for(let i=0;i<180;i++){
  const x=number(2),z=number(2);
  near(...scenes.map(({S})=>S.heightAt(x,z,4)),'height');
}
for(const {S} of scenes)assert.throws(()=>S.lathe([0,0,0],1,1,{}, {maxRadius:-1}),/Lathe radius bound/);
report();
