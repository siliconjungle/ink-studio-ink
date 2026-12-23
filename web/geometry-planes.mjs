import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const finite=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
const invalid=()=>Error('Convex face clipping needs bounded finite faces and half spaces');

function pack(faces,closed){
  if(!Array.isArray(faces)||faces.length<(closed?4:0)||faces.length>1024)throw invalid();
  const vertices=[];
  const rows=Array.from(faces,(face,id)=>{
    const ps=face?.points;
    if(!Array.isArray(ps)||ps.length<3||ps.length>512)throw invalid();
    const points=Array.from(ps,p=>{
      if(!finite(p))throw invalid();
      return {p:point(p),id:vertices.push(p)-1};
    });
    return {points,id,cap:false,unchanged:true};
  });
  return {vertices,shell:{faces:rows,next:vertices.length}};
}
function unpack(vertices,faces,planes,capTag,closed){
  // Original points and cap crossings can be shared by several faces.
  // Retain those aliases while keeping user tags outside the numeric ABI.
  const generated=new Map();
  function vertex({p,id}){
    if(id<vertices.length)return vertices[id];
    if(!generated.has(id))generated.set(id,xyz(p).map(numberValue));
    return generated.get(id);
  }
  return rows=>rows.map(row=>{
    const points=row.unchanged?faces[row.id].points:row.points.map(vertex);
    if(!closed)return {...faces[row.id],points};
    const tag=row.cap?(planes[row.id].tag??capTag):faces[row.id].tag;
    return {points,tag};
  });
}

export function planeClipping(I){
  function inputs(planes,subtract=false){
    if(!Array.isArray(planes)||planes.length>1024)throw invalid();
    return Array.from(planes,(p,id)=>{
      if(!finite(p?.normal)||!Number.isFinite(p.offset)){
        if(subtract)throw Error('Convex subtraction needs finite half spaces');
        throw invalid();
      }
      const normal=point(p.normal),size=numberValue(I.normalLength(normal));
      if(subtract){
        if(size<1e-8||!Number.isFinite(size))throw Error('Convex subtraction needs nonzero finite normals');
      }else if(!(size>1e-8))throw invalid();
      return {normal,offset:p.offset,id};
    });
  }
  function clip(faces,planes,closed,capTag){
    const {vertices,shell}=pack(faces,closed);
    const rows=I.clip(shell,inputs(planes),closed);
    return unpack(vertices,faces,planes,capTag,closed)(rows);
  }
  function subtractConvexFaces(faces,planes,{capTag,budget=256}={}){
    if(!Array.isArray(planes)||planes.length>1024||!Number.isSafeInteger(budget)||budget<1||budget>1024)
      throw Error('Convex subtraction needs bounded half spaces and a piece budget');
    const keepout=inputs(planes,true);
    const {vertices,shell}=pack(faces,true);
    const result=I.subtract(shell,keepout,budget);
    if(!result.valid)throw invalid();
    if(result.original)return [faces];
    if(result.over)throw RangeError('Convex subtraction exceeds its piece budget');
    return result.shells.map(unpack(vertices,faces,planes,capTag,true));
  }
  return {
    clipPlanarFaces:(faces,planes)=>clip(faces,planes,false),
    clipConvexFaces:(faces,planes,{capTag}={})=>clip(faces,planes,true,capTag),
    subtractConvexFaces
  };
}
