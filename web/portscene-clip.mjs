import {point,xyz} from './geometry-values.mjs';
import {make} from './portscene-schema.mjs';

// Carry attributes at corners so adjacent triangles can retain separate UV seams.
export function clipMesh(I,mesh,planes,closed,capColor){
  const {pos,tri,tmat,normals,uvs,mats}=mesh;
  const length=p=>Math.hypot(p.x,p.y,p.z);
  const distance=(a,b)=>length(I.delta(a,b));
  const normalize=v=>I.normalize(v,length(v));
  const read=(data,i)=>point(data.subarray(i*3,i*3+3));
  const zero=point([0,0,0]);
  const corner=(i,n)=>({p:read(pos,i),
    uv:uvs?{x:uvs[i*2],y:uvs[i*2+1],z:0}:zero,n:normals?read(normals,i):n});
  const cross=(a,b,c)=>I.faceCross(a,b,c);
  const polygons=[];
  for(let i=0;i<tri.length;i+=3){
    const a=tri[i],b=tri[i+1],c=tri[i+2];
    const face=cross(read(pos,a),read(pos,b),read(pos,c));
    if(length(face)<1e-8*1e-8)continue;
    const n=point(xyz(normalize(face)).map(Math.fround));
    polygons.push({material:tmat[i/3],vertices:[corner(a,n),corner(b,n),corner(c,n)]});
  }

  let current=polygons;
  for(const raw of planes){
    const size=Math.hypot(...raw.normal),n=I.scale(point(raw.normal),1/size),offset=raw.offset/size;
    const next=[],cuts=[];
    for(const {material,vertices} of current){
      const output=[];
      for(let i=0;i<vertices.length;i++){
        const a=vertices[i],b=vertices[(i+1)%vertices.length];
        const edge=I.edgeTest(a.p,b.p,n,offset);
        if(edge.inside)output.push(a);
        if(edge.crossing){
          const v=I.cut(a,b,edge.t);
          output.push({...v,n:normalize(v.n)});
          if(closed&&!cuts.some(p=>distance(p,v.p)<1e-7))cuts.push(v.p);
        }
      }
      const kept=output.filter((v,i)=>!i||distance(v.p,output[i-1].p)>1e-7);
      if(kept.length>2&&distance(kept[0].p,kept.at(-1).p)<1e-7)kept.pop();
      if(kept.length>=3)next.push({material,vertices:kept});
    }
    if(closed&&cuts.length>=3){
      const center=I.cutCenter(cuts,cuts.length),x=normalize(I.cutAxis(n)),y=I.perpendicular(n,x);
      const vertices=cuts.map(p=>({p,n,uv:I.project(p,center,x,y)}));
      const angle=v=>Math.atan2(v.uv.y,v.uv.x);
      vertices.sort((a,b)=>angle(a)-angle(b));
      next.push({material:mats.length,vertices});
    }
    current=next;
  }
  const positions=[],uv=[],ns=[],materials=[];
  function emit(a,b,c,material){
    if(length(cross(a.p,b.p,c.p))<1e-8*1e-8)return;
    for(const v of [a,b,c]){
      positions.push(...xyz(v.p));
      uv.push(v.uv.x,v.uv.y);
      ns.push(...xyz(v.n));
    }
    materials.push(material);
  }
  for(const {material,vertices:v} of current){
    if(closed&&v.length>3){
      const mean=key=>I.average(v.map(row=>row[key]),v.length);
      const center={p:mean('p'),uv:mean('uv'),n:normalize(mean('n'))};
      for(let i=0;i<v.length;i++)emit(center,v[i],v[(i+1)%v.length],material);
    }else for(let i=1;i<v.length-1;i++)emit(v[0],v[i],v[i+1],material);
  }
  const palette=closed?[...mats,{name:'cap',rgb:capColor()}]:mats;
  if(!positions.length)throw new RangeError('Geometry has no triangles');
  const ids=Uint32Array.from({length:positions.length/3},(_,i)=>i);
  return {...make(positions,ids,null,materials,palette),uvs:Float32Array.from(uv),normals:Float32Array.from(ns)};
}
