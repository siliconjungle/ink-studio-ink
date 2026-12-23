import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateRecipes} from '../scripts/raising/geometry-recipes.mjs';
import {original,suite} from './geometry-reference.mjs';
import {linkGeometry,sliceAxes} from '../web/geometry-recipes.mjs';
import {decodeVector} from '../web/geometry-vectors.mjs';
import {functions as I} from '../build/geometry/links.mjs';
import {functions as R} from '../build/geometry/recipes.mjs';

assert.equal(readFileSync(new URL('../src/geometry_recipes.ink',import.meta.url),'utf8'),generateRecipes());
const {near,random,vec,report}=suite('Raised array recipes, oriented slices and measured flexible links');
const P=original.KIT.procedural,A=original.KIT.world.linkGeometry,B=linkGeometry(I);
near(P.geometry.hermite.corners,decodeVector(R.hermiteCorners()),'cube corners',0);
near(P.geometry.hermite.corners,decodeVector(R.rasterOctants()),'incident cells',0);
near([0,1,3,2,4,5,7,6].map(i=>P.geometry.hermite.corners[i]),decodeVector(R.implicitCorners()),'tetrahedron corners',0);
const ring=[5,1,2,3,7,4];
near(ring.map((v,i)=>[0,v,ring[(i+1)%6],6]),decodeVector(R.implicitTets()),'tetrahedra around body diagonal',0);
near(Array.from({length:9},(_,i)=>i/8),decodeVector(R.spanFractions()),'fractions',0);
near(Array.from({length:128},(_,i)=>[2*Math.PI*i/128,Math.sin(2*Math.PI*i/128)]),
  decodeVector(R.quadrature()),'spectral nodes');
const tau=2*Math.PI;
for(const time of [0,-0,-1.5,1.137,-1e6,1e6])for(const hz of [0,-.75,14.5,1e6]){
  const phase=vec()[0]*1e6;
  near(tau*((time*hz)%1)+phase%tau,decodeVector(R.timePhase(time,hz,phase)),'phase reduction',0);
}
for(let i=0;i<64;i++){
  const p=vec(),n=vec(),length=Math.hypot(...n),scale=vec()[0],offset=vec()[0],value=vec()[0];
  const rgb=vec().map(Math.abs);
  near(rgb.reduce((a,c)=>a*256+Math.round(255*c),0),decodeVector(R.pigment(rgb)),'packed pigment',0);
  near([p[0],offset,p[1]],decodeVector(R.toWorld(p.slice(0,2),offset)),'lift',0);
  near(p.map((x,j)=>x+(offset+scale*value)*(n[j]/length)),decodeVector(R.relief(p,n,length,offset,scale,value)),'relief',0);
  near(Math.max(0,value)*scale,decodeVector(R.density(value,scale)),'density',0);
}
// The installer removes sceneGraphSupport after capturing these transforms.
const expectedAxes={x:([x,y,z])=>[z,y,-x],y:([x,y,z])=>[x,z,-y],z:p=>[...p]};
for(const [axis,orient] of Object.entries(sliceAxes(R))){
  for(const p of [[1,2,3],new Float32Array([3,-2,1]),vec(),vec(),vec()]){
    near(expectedAxes[axis](p),orient(p),axis,0);
  }
}
const a=[0,0,0],b=[0,3,0],c=[-2,5,-3],down=[0,-1,0];
for(const points of [[],[a],[a,a],[a,b],[a,a,b,c,a],[a,[1e-9,0,0],c],[a,[1e-8,0,0],b]]){
  near(A.measure(points),B.measure(points),'measure');
  const shape={points,...A.measure(points)};
  for(const factor of [.5,1,1+1e-9,1.25,5]){
    const length=shape.distance*factor;
    const paths=(fn,cut)=>fn.paths(points,shape.spans,shape.distance,length,down,cut,.05);
    near(paths(A),paths(B),'installed');
    for(const segment of shape.spans.keys()){
      for(const fraction of [-1,0,1e-10,.25,.5,1,1.5]){
        const cut={segment,fraction};
        const sample=fn=>fn.sampleSpan({...shape,length},down,segment,fraction);
        const expected=sample(A),actual=sample(B);
        near(expected,actual,'sample');
        assert.equal(actual===points[segment],expected===points[segment]);
        near(paths(A,cut),paths(B,cut),'broken');
      }
    }
  }
}
const straight=B.paths([a,b],[3],3,3,down);
assert.equal(straight[0][0],a);
assert.equal(straight[0][1],b);
for(let i=0;i<24;i++){
  const points=Array.from({length:2+i%8},()=>vec(3,5));
  const {spans,distance}=A.measure(points),length=distance*(1+3*random());
  near({spans,distance},B.measure(points),'random path');
  const cut={segment:i%spans.length,fraction:random()};
  const args=[points,spans,distance,length,vec(),cut,random()];
  near(A.paths(...args),B.paths(...args),'random cut');
}
report();
