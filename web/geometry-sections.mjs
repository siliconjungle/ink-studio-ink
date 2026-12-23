import {point,xyz,transform} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const finite=(v,n)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
const uv=([x,y])=>({x,y});
const pair=p=>[numberValue(p.x),numberValue(p.y)];
const valid=(outline,span,frame,limit)=>Array.isArray(outline)&&outline.length>=3&&outline.length<=limit&&
  Array.from(outline).every(p=>finite(p,2))&&finite(span,2)&&span[0]<span[1]&&finite(frame?.t,3)&&finite(frame?.R,9);
const profile=(outline,span,frame)=>({outline:outline.map(uv),span:uv(span),frame:transform(frame)});

export function sections(module,data){
  const I=module.functions;
  function profilePlaneSection({outline,span,frame,plane,tolerance=1e-7}={}){
    if(!valid(outline,span,frame,4096)||!finite(plane?.point,3)||!finite(plane?.normal,3)||
      !Number.isFinite(tolerance)||tolerance<0||tolerance>.1)
      throw Error('Profile sections need a finite outline, depth span, frame and plane');
    const result=I.planeSection(profile(outline,span,frame),{
      point:point(plane.point),normal:point(plane.normal),tolerance});
    if(result.error)throw Error(result.error);
    return result.points.map(xyz);
  }
  function profileCylinderSection({outline,span,frame,cylinder}={}){
    const names=['origin','cosine','sine','axis'];
    if(!valid(outline,span,frame,256)||!names.every(key=>finite(cylinder?.[key],3)))
      throw Error('Cylinder sections need a finite profile, depth span, frame and cylinder axes');
    const result=I.cylinderSection(profile(outline,span,frame),Object.fromEntries(names.map(k=>[k,point(cylinder[k])])));
    if(result.error)throw Error(result.error);
    const query=retained(module,result.pieces,result.pieces.length>=4)('at');
    function at(u){
      if(!Number.isFinite(u))throw Error('Cylinder sections need a finite chart station');
      return query(u).map(pair);
    }
    const bands=result.bands.map(band=>({min:pair(band.min),max:pair(band.max)}));
    return Object.freeze({at,bands:data.freeze(bands)});
  }
  return {profilePlaneSection,profileCylinderSection};
}
