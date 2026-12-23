import {point,xyz,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=p=>xyz(p).map(numberValue);
export function hermite(I,builder){
  function fit(hits,bounds,method){
    const rows=hits.map(({p,n})=>({p:point(p),n:point(n)}));
    const out=I.fit(rows,point(bounds.min),point(bounds.max),method==='surfaceNets');
    return {point:coords(out.point),normal:coords(out.normal),error:numberValue(out.error)};
  }
  function crossing(evalAt,a,b,da,db,{bounds,epsilon,normal,refine=2,axis}){
    let state=I.start(point(a),point(b),da,db);
    for(let i=0;i<refine&&state.again;i++)state=I.refine(state,evalAt(...coords(state.p)));
    const p=coords(state.p),index=Number.isInteger(axis)&&axis>=0&&axis<3?axis:3;
    if(normal){
      const n=normal(...p);
      if(!vector(n))throw Error('Surface normal callback must return a finite vector');
      return {p,n:coords(I.normal(point(n),index,state.wanted))};
    }
    const probes=I.probes(state.p,point(bounds.min),point(bounds.max),epsilon);
    const samples=probes.map(({high,low,width})=>({
      high:evalAt(...coords(high)),low:evalAt(...coords(low)),width
    }));
    return {p,n:coords(I.gradient(samples,index,state.wanted))};
  }
  function trianglesFor(face,points,normals){
    // A triangular face is a shallow copy, even when supplied as a typed array.
    if(face.length===3)return [face.slice()];
    const vertices=Array.from(face,i=>point(points[i]));
    const directions=normals?Array.from(face,i=>point(normals[i])):[];
    return I.triangles(vertices,directions).map(ids=>ids.map(i=>face[i]));
  }
  function meshFor(points,normals,triangles,metadata){
    const output=builder();
    for(const face of triangles){
      output.triangle(...face.map(i=>points[i]),metadata,undefined,face.map(i=>normals[i]));
    }
    return output.finish();
  }
  return {fit,crossing,trianglesFor,meshFor};
}
