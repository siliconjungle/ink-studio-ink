import {vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const pair=q=>[numberValue(q.x),numberValue(q.y)];
export const outlinePoints=(points,limit)=>Array.isArray(points)&&points.length>=3&&points.length<=limit&&
  Array.from(points).every(q=>vector(q,2))?points.map(([x,y])=>({x,y})):[];

export function outlines(monotone,exterior,data){
  function ring({points,error}){
    if(error){
      if(error==='Fitted outlines need at most 128 points per input'||error==='Fitted outline exceeds its point budget')
        throw new RangeError(error);
      const reason=Error(error);
      if(error==='The required region and outline must form one connected exterior')reason.code='DISCONNECTED_PROFILE';
      throw reason;
    }
    return data.freeze(points.map(pair));
  }
  function fitMonotoneOutline({outline,required=null}){
    const result=monotone.fit(outlinePoints(outline,128),outlinePoints(required,128),!!required);
    // Only null and undefined select an absent guard in the authoring API.
    if(!result.error&&required!==null&&!required)throw TypeError("Cannot read properties of undefined (reading 'find')");
    return ring(result);
  }
  function fitExteriorOutline({outline,required=null}){
    return ring(exterior.fit(outlinePoints(outline,1024),outlinePoints(required,1024),required!==null));
  }
  return {fitMonotoneOutline,fitExteriorOutline};
}
