import {point,xyz} from './geometry-values.mjs';

const integer=(v,min,max)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
const vertex=p=>Array.isArray(p)&&p.length===3&&p.every(v=>Number.isFinite(v)&&Math.abs(v)<=1e6);

export function simplifyMeshes(I,data,builder,load){
  return function simplifyQEM(source,{
    target,ratio=.5,groups=source?.groupsByFace,locked=[],preserveBoundary=true,preserveSeams=true,
    protectedSeams=source?.protectedSeams??[],maxError=Infinity,minNormal=.08,maxPairs=1700000
  }={}){
    const points=source?.points,triangles=source?.triangles,uvs=source?.uvs;
    if(!Array.isArray(points)||points.length>260000||!Array.from(points).every(vertex)||
       !Array.isArray(triangles)||triangles.length>500000||
       groups!==undefined&&(!Array.isArray(groups)||groups.length!==triangles.length)||
       !Array.isArray(locked)||locked.length>points.length||!locked.every(i=>integer(i,0,points.length-1))||
       !Array.isArray(protectedSeams)||typeof preserveBoundary!=='boolean'||typeof preserveSeams!=='boolean'||
       !Number.isFinite(ratio)||ratio<0||ratio>1||target!==undefined&&!integer(target,0,triangles.length)||
       typeof maxError!=='number'||!(maxError>=0)||!Number.isFinite(minNormal)||minNormal<0||minNormal>=1||
       !integer(maxPairs,1,8000000))throw Error('QEM needs indexed triangles and bounded collapse controls');
    let topology;
    if(uvs!==undefined||protectedSeams.length){
      load('MeshUV.validate')(points,triangles,uvs);
      topology=load('MeshUV.topology')(points,triangles,uvs,protectedSeams);
    }

    // Keep user metadata on the host. The numeric kernel needs only an
    // identity for each owner, surface and material combination.
    const keys=new Map(),metadata=[];
    const groupIds=Array.from(triangles,(_,i)=>{
      const raw=groups?.[i];
      const value=typeof raw==='string'?{material:raw}:data.clone(raw??{});
      const key=JSON.stringify([value.owner??'',value.surface??'',value.material??'default']);
      if(!keys.has(key))keys.set(key,keys.size);
      metadata.push(value);
      return keys.get(key);
    });
    const ids=Array.from(triangles,t=>Array.isArray(t)&&t.length===3&&Array.from(t).every(i=>integer(i,0,points.length-1))?t:[]);
    const input={points:points.map(point),triangles:ids,groups:groupIds,uvs:uvs??[],
      locked:topology?locked.concat([...topology.locked]):locked};
    const result=I.simplify(input,{goal:target??I.target(triangles.length,ratio),
      preserveBoundary,preserveSeams,maxError,minNormal,maxPairs});
    if(result.error)throw Error(result.error);
    const {pointMap,sourceFaces,work,status}=result;
    if(topology)work.protectedUVEdges=topology.seams.filter(edge=>edge.protected||edge.kind==='seam').length;
    const positions=result.points.map(xyz),normals=result.normals.map(xyz);
    const groupsByFace=sourceFaces.map(i=>metadata[i]),mappedUVs=uvs&&result.uvs;
    function mesh(extra){
      const out=builder();
      for(const [i,face] of result.triangles.entries())
        out.triangle(...face.map(j=>positions[j]),{...groupsByFace[i],...extra},mappedUVs?.[i],face.map(j=>normals[j]));
      return out.finish();
    }
    return data.freeze({status,points:positions,normals,triangles:result.triangles,groupsByFace,pointMap,sourceFaces,work,
      ...(mappedUVs&&{uvs:mappedUVs}),
      ...(protectedSeams.length&&{protectedSeams:protectedSeams.map(edge=>edge.map(i=>pointMap[i]))}),mesh});
  };
}
