import {point,xyz} from './geometry-values.mjs';
import {decodeVector} from './geometry-vectors.mjs';
import {numberValue} from './numeric-values.mjs';

const coordinates=value=>xyz(value).map(numberValue);
export function linkGeometry(I){
  function measure(points){
    const {spans,distance}=I.measure(points.map(point));
    return {spans:decodeVector(spans),distance:numberValue(distance)};
  }
  function sampleSpan({points,spans,distance,length},down,index,fraction){
    const a=points[index],b=points[index+1];
    const hit=I.sample(point(a),point(b),spans[index],distance,length,point(down??[0,0,0]),fraction);
    return hit.borrow?a:coordinates(hit.point);
  }
  function paths(points,spans,distance,length,down,broken,radius){
    const slot=broken?.segment;
    const active=Number.isInteger(slot)&&slot>=0&&slot<spans.length;
    const cut={active,segment:active?slot:0,fraction:active?Number(broken.fraction):0,radius:active?Number(radius):0};
    const pieces=I.paths(points.map(point),spans,distance,length,point(down??[0,0,0]),cut);
    // Studio returns the original endpoint arrays for untrimmed straight spans.
    return pieces.map(({borrow,segment,points:path})=>borrow?
      [points[segment],points[segment+1]]:path.map(coordinates));
  }
  return Object.freeze({measure,sampleSpan,paths});
}

export function sliceAxes(I){
  return {z:p=>decodeVector(I.sliceZ([...p])),x:p=>decodeVector(I.sliceX([...p])),y:p=>decodeVector(I.sliceY([...p]))};
}
