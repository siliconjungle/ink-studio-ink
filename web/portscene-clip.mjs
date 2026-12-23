import {point,xyz} from './geometry-values.mjs';
import {make} from './portscene-schema.mjs';

// Carry attributes at corners so adjacent triangles can retain separate UV seams.
export function clipMesh(I,mesh,planes,closed,capColor){
  const {pos,tri,tmat,normals,uvs,mats}=mesh;
  const read=(data,i)=>point(data.subarray(i*3,i*3+3));
  const zero=point([0,0,0]);
  const corner=i=>({p:read(pos,i),
    uv:uvs?{x:uvs[i*2],y:uvs[i*2+1],z:0}:zero,n:normals?read(normals,i):zero});
  const input=[];
  for(let first=0;first<tri.length;first+=768){
    const rows=[];
    for(let i=first;i<Math.min(first+768,tri.length);i+=3){
      rows.push({material:tmat[i/3],vertices:[corner(tri[i]),corner(tri[i+1]),corner(tri[i+2])]});
    }
    input.push(rows);
  }
  const halfspaces=planes.map(({normal,offset})=>({normal:point(normal),offset}));
  const positions=[],uv=[],ns=[],materials=[];
  for(const batch of I.clipGeometry(input,halfspaces,closed,mats.length,!!normals)){
    for(const v of batch.corners){
      positions.push(...xyz(v.p));
      uv.push(v.uv.x,v.uv.y);
      ns.push(...xyz(v.n));
    }
    for(const slot of batch.materials)materials.push(slot);
  }
  const palette=closed?[...mats,{name:'cap',rgb:capColor()}]:mats;
  if(!positions.length)throw new RangeError('Geometry has no triangles');
  const ids=Uint32Array.from({length:positions.length/3},(_,i)=>i);
  return {...make(positions,ids,null,materials,palette),uvs:Float32Array.from(uv),normals:Float32Array.from(ns)};
}
