import {point,xyz} from './geometry-values.mjs';

// Scene nodes accept packed indices as well as authored polygon arrays.
// Keep the two representations distinct until the indexed mesh requires triangles.
export const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value)&&
  [Object.prototype,null].includes(Object.getPrototypeOf(value));
export const list=value=>Array.isArray(value)||ArrayBuffer.isView(value)&&typeof value.length==='number';
const triple=v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite);

export function schema(I){
  function topology(mesh){
    const indices=mesh?.tri??mesh?.indices??mesh?.triangles;
    const positions=mesh?.pos??mesh?.positions??(indices&&mesh?.points);
    const unpack=(data,limit)=>data&&data.length%3===0&&data.length<=limit*3&&
      Array.from({length:data.length/3},(_,i)=>Array.from(data.slice(i*3,i*3+3)));
    const points=Array.isArray(mesh?.points?.[0])?mesh.points:unpack(positions,250000);
    const faces=mesh?.faces??unpack(indices,500000);
    const validFace=f=>list(f)&&f.length>=3&&f.length<=64&&new Set(f).size===f.length&&
      f.every(Number.isSafeInteger)&&I.validFace(Array.from(f),points.length);
    if(!Array.isArray(points)||!points.length||points.length>250000||!points.every(triple)||
        !Array.isArray(faces)||faces.length>500000||!faces.every(validFace))
      throw new RangeError('Expected a bounded indexed mesh');
    return {points,faces};
  }

  function local(raw){
    const {position,rotation=0,scale=1}=raw||{};
    const at=position||[0,0,0],angles=typeof rotation==='number'?[0,rotation,0]:rotation;
    const size=typeof scale==='number'?[scale,scale,scale]:scale;
    if(!triple(at)||!triple(angles)||!triple(size)||size.some(v=>Math.abs(v)<1e-8))
      throw Error('Transforms need finite position/rotation and nonzero scale');
    return {axes:I.localAxes(point(angles.map(Math.cos)),point(angles.map(Math.sin)),point(size)),offset:point(at)};
  }

  function raster(source){
    if(!Number.isSafeInteger(source?.width)||!Number.isSafeInteger(source.height)||!list(source.data))return false;
    const {width,height,data}=source,channels=source.channels??data.length/(width*height);
    if(!Number.isSafeInteger(channels)||!I.rasterShape(width,height,channels,data.length))return false;
    if(data instanceof Uint8Array||data instanceof Uint8ClampedArray)return true;
    for(let i=0;i<data.length;i++)if(!Number.isFinite(data[i]))return false;
    return true;
  }

  return {topology,local,raster};
}

export function make(pos,tri,vcol,tmat,mats){
  return {pos:Float32Array.from(pos),tri:Uint32Array.from(tri),vcol:vcol?Float32Array.from(vcol):null,
    tmat:tmat?Uint16Array.from(tmat):new Uint16Array(tri.length/3),
    mats:mats?.length?mats:[{name:'default',rgb:[.7,.7,.7]}]};
}

// Box and tube construction only consume the shell's triangle positions.
// Preserve convexity and volume checks before discarding normals and UVs.
export function shell(I,vertices,polygons,resolveColor){
  const points=vertices.map(point),center=I.centroid(points,points.length);
  const planes=[],corners=[];
  const length=p=>Math.hypot(p.x,p.y,p.z);
  for(const indices of polygons){
    const face=indices.map(i=>points[i]),cross=I.faceCross(...face.slice(0,3));
    const size=length(cross);
    if(size<1e-7)throw Error('Degenerate construction face');
    let n=I.normalize(cross,size);
    if(!I.outward(n,face[0],center)){
      face.reverse();
      n={x:-n.x,y:-n.y,z:-n.z};
    }
    const offset=I.planeOffset(n,face[0]);
    if(!I.enclosed(points,face,n,offset))throw Error('Construction faces must enclose a convex volume');
    if(!planes.some(p=>length(I.delta(p.n,n))<1e-7&&Math.abs(p.offset-offset)<1e-7))planes.push({n,offset});
    for(let i=1;i<face.length-1;i++){
      const tri=[face[0],face[i],face[i+1]];
      if(length(I.faceCross(...tri))<1e-8*1e-8)continue;
      for(const p of tri)corners.push(point(xyz(p).map(Math.fround)));
    }
  }
  if(planes.length<4||planes.some(p=>!I.planeInside(p.n,center,p.offset)))
    throw Error('Construction pieces need nonzero enclosed volume');
  const {positions,triangles}=I.weld(corners);
  return make(positions.flatMap(xyz),triangles,null,null,[{name:'["","default"]',rgb:resolveColor()}]);
}
