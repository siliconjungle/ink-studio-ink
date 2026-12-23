import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fourDimensions} from '../web/geometry-four.mjs';
import * as linear from '../build/geometry/four.mjs';
import * as polytopes from '../build/geometry/polytopes.mjs';
import {functions as projection} from '../build/geometry/projection.mjs';
import {functions as slices} from '../build/geometry/slices.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';
import {proceduralMesh} from '../web/geometry-mesh.mjs';

const {near,vec,number,report}=suite('Four-dimensional frames, fields and supporting cells');
const P=original.KIT.procedural,A=P.geometry.fourD;
const builder=proceduralMesh(M,original.KIT.mesh,P.transforms.local,P.data).builder;
const B=fourDimensions(linear,polytopes,projection,slices,P.data,builder);
const planes=[['xy',.73],['xz',.2],['zw',-.8],['yw',1.4],['xw',-3.9],['yz',.5]];
function compareFrames(options,sequence){
  const a=A.frame(options),b=B.frame(options),x=A.rotation(sequence),y=B.rotation(sequence);
  near(a.normal,b.normal,'normal',0);
  near(a.axes,b.axes,'axes',0);
  for(let i=0;i<30;i++){
    const p=i%2?vec(4):Float64Array.from(vec(4)),v=vec(),d=number();
    near(a.depth(p),b.depth(p),'depth',0);
    near(a.to3(p),b.to3(p),'projection',0);
    near(a.to4(v,d),b.to4(v,d),'embedding',0);
    near(x.apply(p),y.apply(p),'rotation',0);
    near(x.inverse(p),y.inverse(p),'inverse',0);
  }
  for(const reduce of ['min','max','mean']){
    function record(api,frame,rotation){
      const log=[];
      const field=(x,y,z,w)=>{log.push([x,y,z,w]);return x*y-z+w;};
      const project=api.projectField(field,{frame,rotation,reduce,samples:27,depth:[-.7,1.32]});
      const sample=api.sliceField(field,{frame,rotation});
      return {result:project(.3,.4,.7),single:sample(1,2,.3),log};
    }
    near(record(A,a,x),record(B,b,y),'field '+reduce,0);
  }
}
compareFrames({},[]);
compareFrames({normal:[1,-4,.8,2],offset:.3,axes:[[1,1,0,0],[0,1,1,0],[0,0,1,1]]},planes);
for(let i=0;i<8;i++)compareFrames({normal:vec(4),offset:number()},planes.slice(0,i));
function compareSolid(a,b){
  const {field:left,...s}=a,{field:right,...t}=b;
  near(s,t,'supporting cells',0);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.cells[0].normal));
  for(const c of b.cells)assert.equal(c.origin,b.vertices[c.vertices[0]]);
  for(let i=0;i<60;i++){
    const p=vec(4,1.5);
    near(left(...p),right(...p),'signed distance',0);
  }
}
for(const key of ['tesseract','cell24'])for(const radius of [.1,1,3.7]){
  const a=A[key]({radius}),b=B[key]({radius});
  compareSolid(a,b);
  const spec={vertices:a.vertices.map(v=>Float64Array.from(v)),edges:a.edges.map(e=>Uint16Array.from(e).reverse()),
    cells:a.cells.map(c=>c.vertices.slice().reverse())};
  compareSolid(A.polytope(spec),B.polytope(spec));
}
const vertices=[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,0]];
const ids=vertices.map((_,i)=>i);
const simplex={vertices,edges:ids.flatMap(i=>ids.slice(i+1).map(j=>[i,j])),cells:ids.map(i=>ids.filter(j=>j!==i))};
compareSolid(A.polytope(simplex),B.polytope(simplex));
function invalid(fn){
  let expected;
  try{fn(A);}catch(e){expected=e;}
  assert.ok(expected);
  assert.throws(()=>fn(B),e=>expected.message===e.message&&expected.name===e.name);
}
for(const spec of [{vertices:[]},{vertices:vertices.concat([vertices[0]])},{edges:[]},{tolerance:0},
  {cells:simplex.cells.concat([simplex.cells[0]])},{edges:[[0,0]]},{edges:[[0,1],[1,0]]},
  {cells:simplex.cells.concat([[0,1,2,3,4]])}])invalid(api=>api.polytope({...simplex,...spec}));
for(const fn of [api=>api.rotation([['xx',1]]),api=>api.frame({normal:[0,0,0,0]}),api=>api.frame({axes:[]}),
  api=>api.frame({axes:[vertices[0],vertices[1],vertices[3]]}),api=>api.sliceField(null),
  api=>api.projectField(()=>1,{samples:1}),api=>api.projectField(()=>NaN)(0,0,0),
  api=>api.frame().to4([1,0,Infinity]),api=>api.rotation().inverse([]),api=>api.sliceField(()=>1,{frame:{}}),
  api=>api.cell24({radius:0}),api=>api.tesseract().field(0,0,0)])invalid(fn);
function section(solidA,solidB,frame,sequence,expectedDimension){
  const a={rotation:A.rotation(sequence),frame:A.frame(frame)};
  const b={rotation:B.rotation(sequence),frame:B.frame(frame)};
  for(const options of [{},{perspective:.55,near:.05},{perspective:.15,near:.1},{perspective:2}]){
    const left=A.project(solidA,{...a,...options}),right=B.project(solidB,{...b,...options});
    near(left,right,'projection and near clipping',0);
  }
  const {mesh:left,...x}=A.slice(solidA,a),{mesh:right,...y}=B.slice(solidB,b);
  near(x,y,'section and contacts',0);
  if(expectedDimension!==undefined)assert.equal(y.dimension,expectedDimension);
  near(left(),right(),'section triangles',0);
}
const cubeA=A.tesseract(),cubeB=B.tesseract();
for(let i=1;i<=4;i++){
  const normal=[1,1,1,1].fill(0,i);
  section(cubeA,cubeB,{normal,offset:Math.sqrt(i)/2},[],4-i);
}
section(cubeA,cubeB,{offset:1.5},[],-1);
section(cubeA,cubeB,{},[],3);
const cellsA=A.cell24(),cellsB=B.cell24();
section(cellsA,cellsB,{},[],3);
for(let i=0;i<20;i++){
  const settings={normal:vec(4),offset:number(.95)};
  const rotation=planes.map(([id])=>[id,number(4)]);
  section(i%2?cubeA:cellsA,i%2?cubeB:cellsB,settings,rotation);
}
for(const fn of [api=>api.project({},{}),api=>api.slice({}),api=>api.project(api.cell24(),{perspective:.01}),
  api=>api.slice(api.cell24(),{epsilon:0}),api=>api.slice(api.tesseract(),{rotation:{}})])invalid(fn);
report();
