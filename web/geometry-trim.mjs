import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const chunk=192;
function vector(data,i){
  return data?{x:data[i*3],y:data[i*3+1],z:data[i*3+2]}:{x:0,y:0,z:0};
}
function corner(mesh,i){
  return {p:vector(mesh.positions,i),n:vector(mesh.normals,i),u:mesh.uv?.[i*2]??0,v:mesh.uv?.[i*2+1]??0};
}
function emit(output,triangle,meta){
  const vertices=[triangle.a,triangle.b,triangle.c];
  const positions=vertices.map(v=>xyz(v.p).map(numberValue));
  const uv=triangle.uv?vertices.map(v=>[numberValue(v.u),numberValue(v.v)]):undefined;
  const normals=triangle.normals?vertices.map(v=>xyz(v.n).map(numberValue)):undefined;
  output.triangle(...positions,meta,uv,normals);
}

export function meshClipping(I,builder){
  function clip(mesh,planes,capMeta,closed){
    if(!mesh?.positions||mesh.positions.length%9||!mesh.positions.every(Number.isFinite)||
      !Array.isArray(mesh.groups)||!Array.isArray(planes))
      throw Error('Convex clipping requires finite triangle geometry and half spaces');
    const count=mesh.positions.length/3;
    if((mesh.uv&&(mesh.uv.length!==count*2||!mesh.uv.every(Number.isFinite)))||
      (mesh.normals&&(mesh.normals.length!==mesh.positions.length||!mesh.normals.every(Number.isFinite))))
      throw Error('Convex clipping attributes must be finite and match vertices');
    let polygons=[];
    const groups=[null];
    for(const g of mesh.groups){
      if(!Number.isSafeInteger(g.start)||!Number.isSafeInteger(g.count)||g.start<0||
        g.count<0||g.start%3||g.count%3||g.start+g.count>count)throw Error('Invalid convex clipping group');
      const group=groups.push({owner:g.owner,surface:g.surface,material:g.material})-1;
      for(let i=g.start;i<g.start+g.count;i+=3){
        const vertices=[corner(mesh,i),corner(mesh,i+1),corner(mesh,i+2)];
        polygons.push({vertices,group,uv:!!mesh.uv,normals:!!mesh.normals});
      }
    }
    groups[0]=Object.assign({},groups[polygons[0]?.group],{surface:'cut'},capMeta);
    for(const raw of planes){
      const error='Convex clipping needs finite nonzero plane normals and offsets';
      if(!Array.isArray(raw?.normal)||raw.normal.length!==3||!raw.normal.every(Number.isFinite)||
        !Number.isFinite(raw.offset))throw Error(error);
      const {valid,plane}=I.plane(point(raw.normal),raw.offset);
      if(!valid)throw Error(error);
      const kept=[],corners=[];
      for(let i=0;i<polygons.length;i+=chunk){
        const result=I.trim(polygons.slice(i,i+chunk),plane,closed);
        for(const p of result.polygons)kept.push(p);
        for(const p of result.corners)corners.push(p);
      }
      if(closed&&corners.length>=3){
        const cap=I.cap(corners,plane.normal);
        if(cap.vertices.length)kept.push(cap);
      }
      polygons=kept;
    }
    const output=builder();
    for(let i=0;i<polygons.length;i+=chunk){
      const triangles=I.triangles(polygons.slice(i,i+chunk),closed);
      for(const triangle of triangles)emit(output,triangle,groups[triangle.group]);
    }
    return output.finish();
  }

  function clipHeightMesh(mesh,height,{slopeBound,resolution=.12,budget=100000}={}){
    if(typeof height!=='function'||!Number.isFinite(slopeBound)||slopeBound<0||
      !Number.isFinite(resolution)||resolution<=0||!Number.isSafeInteger(budget)||budget<1||budget>1000000)
      throw Error('Height clipping needs a finite slope bound, positive resolution and a triangle budget');
    const output=builder();
    let visited=0;
    function read({p}){
      const h=height(numberValue(p.x),numberValue(p.z));
      if(!Number.isFinite(h))throw Error('Clip height must be finite');
      return h;
    }
    const sample=v=>I.sample(v,read(v));
    function edge(a,b){
      let probe=I.edge(a,b,slopeBound);
      while(probe.remaining)probe=I.advance(a,b,probe,read(probe.vertex));
      // The authored sampler also observes the retained root itself.
      read(probe.vertex);
      return probe.vertex;
    }
    function trim(row,group,depth){
      if(++visited>budget)throw Error('Height clipping exceeds its triangle budget');
      const plan=I.plan(row,slopeBound,resolution,depth);
      if(plan.children.length){
        const vertices=row.concat(plan.split.map(sample));
        for(const child of plan.children)trim(child.map(i=>vertices[i]),group,depth+1);
      }else if(plan.path.length){
        const vertices=plan.path.map(({a,b,cross})=>cross?edge(row[a],row[b]):row[a].vertex);
        for(const tri of I.heightTriangles(vertices))emit(output,tri,group);
      }
    }
    for(const group of mesh.groups){
      for(let i=group.start;i<group.start+group.count;i+=3)
        trim([i,i+1,i+2].map(index=>sample(corner(mesh,index))),group,0);
    }
    return output.finish();
  }
  return {
    clipConvex:(mesh,planes,capMeta)=>clip(mesh,planes,capMeta,true),
    clipSurface:(mesh,planes)=>clip(mesh,planes,null,false),
    clipHeightMesh
  };
}
