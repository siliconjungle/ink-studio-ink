import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {simplifyMeshes} from '../web/geometry-decimate.mjs';
import {proceduralMesh} from '../web/geometry-mesh.mjs';
import {surface} from '../web/portmesh-surface.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';
import {functions as I} from '../build/geometry/decimate.mjs';
import {functions as U} from '../build/portmesh/core.mjs';

const {near,random,vec,report}=suite('Indexed quadric-error simplification, seams, stable collapse order and budgets');
const P=original.KIT.procedural,A=P.geometry.simplifyQEM;
const builder=proceduralMesh(M,original.KIT.mesh,P.transforms.local,P.data).builder;
const uv=surface(U);
const B=simplifyMeshes(I,P.data,builder,name=>uv[name.split('.')[1]]);
function grid(n,depth=0){
  const points=[],triangles=[],groupsByFace=[];
  for(let y=0;y<n;y++)for(let x=0;x<n;x++){
    const i=points.length;
    points.push([x,y,depth*(Math.sin(x+y)+random())]);
    if(x&&y){
      triangles.push([i-n-1,i-n,i],[i-n-1,i,i-1]);
      const owner=x>n/2?'right':'left';
      groupsByFace.push({owner,surface:'A',material:'slate',attrs:[x,y]},owner);
    }
  }
  const uvs=triangles.map(face=>face.map(i=>[points[i][0]/n,points[i][1]/n]));
  return {points,triangles,groupsByFace,uvs};
}
const tetra={points:[[0,0,0],[0,1,0],[1,0,0],[0,0,1]],triangles:[[0,1,2],[0,2,3],[0,3,1],[2,1,3]]};
const octa={points:[[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]],
  triangles:[[0,2,4],[2,1,4],[1,3,4],[3,0,4],[2,0,5],[1,2,5],[3,1,5],[0,3,5]]};
let accepted=0,rejected=0;
function check(source,controls,render=false){
  const {mesh:left,...a}=A(source,controls),result=B(source,controls),{mesh:right,...b}=result;
  assert.ok(Object.isFrozen(result)&&Object.isFrozen(result.pointMap));
  near(a,b,'collapse '+JSON.stringify(controls),0);
  if(render){
    const extra={owner:'simplified'};
    near(left(extra),right(extra),'rendered attributes',0);
  }
  accepted+=b.work.collapsed;
  rejected+=b.work.rejected;
  return b;
}
check({points:[],triangles:[]},{});
check({points:[[1,3,4]],triangles:[]},{});
check(tetra,{target:0},true);
check(octa,{target:4},true);
check({...octa,points:octa.points.map(p=>p.map(x=>x+751234.2))},{target:3});
check({points:[[0,0,0],[0,0,1],[0,1,0],[1,0,0],[1,1,0]],triangles:[[0,1,2],[1,0,3],[0,1,4]]},
  {target:0,preserveBoundary:false});
for(const depth of [0,.5,1.4]){
  const {points,triangles,groupsByFace,uvs}=grid(6,depth),base={points,triangles};
  check(base,{});
  check(base,{ratio:1},true);
  check(base,{target:8,locked:[0,12,17],maxError:.17,minNormal:.62});
  check(base,{target:0,preserveBoundary:false,minNormal:0},true);
  for(const maxPairs of [1,7,31,90,170]){
    const result=check(base,{target:1,preserveBoundary:false,maxPairs});
    assert.equal(result.status,'budget');
  }
  check({...base,groupsByFace},{preserveBoundary:false},true);
  check({...base,groupsByFace,uvs},{preserveBoundary:false,preserveSeams:false},true);
  check({...base,uvs,protectedSeams:[[1,7],[7,8],[8,14]]},{target:4,preserveBoundary:false},true);
  const seam=uvs.map((corners,i)=>i<7?corners.map(([u,v])=>[u+.11,v]):corners);
  check({...base,uvs:seam},{target:15,preserveBoundary:false},true);
  seam[9][1]=seam[9][0].slice();
  check({...base,uvs:seam},{ratio:.25,preserveBoundary:false,preserveSeams:false});
}
for(let i=0;i<18;i++){
  const n=4+i%4,model=grid(n,0);
  const points=model.points.map(([x,y])=>{
    const [dx,dy,dz]=vec();
    return [x+.28*dx,y+.28*dy,dz*.43];
  });
  check({points,triangles:model.triangles,uvs:i%2?model.uvs:undefined},{
    preserveBoundary:!(i%3),minNormal:.3*random(),ratio:random(),maxPairs:150+i*15});
}
assert.ok(accepted>100&&rejected>0);
for(const [input,options] of [[null],...[{maxPairs:0},{minNormal:1},{preserveBoundary:1},{ratio:1.1},{maxError:NaN},
  {target:-1},{groups:[]},{locked:[8]},{protectedSeams:[[0,4]]}].map(o=>[tetra,o]),
  ...[[[0,2,1],[1,0,2]],[[0,0,2]],[[0,1,7]],[[0,1]],[[1,2,'3']]].map(triangles=>[{...tetra,triangles}]),
  [{points:[[0,0,0],[1,1,1],[2,2,2]],triangles:[[0,1,2]]}],[{...tetra,uvs:[]}]]){
  let expected;
  try{A(input,options);}catch(error){expected=error;}
  assert.ok(expected);
  assert.throws(()=>B(input,options),e=>e.name===expected.name&&e.message===expected.message);
}
report();
