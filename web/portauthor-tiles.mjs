// Record, identity, and exception handling for the numeric atlas kernels.
import {numericKernels} from './portauthor-values.mjs';

export function installTiles(functions,provide){
  const I=numericKernels(functions);
  const numeric=value=>typeof value==='number'?value:NaN;
  function validId(value){
    return typeof value==='string' && value!=='constructor' && value.length<=64 &&
      I.validId(Array.from(value,c=>c.charCodeAt(0)));
  }
  function dimensions(width,height){
    if(!I.edge(numeric(width))||!I.edge(numeric(height)))
      throw new RangeError('Tileset images need dimensions from 1 to 2048 texels per side');
  }
  function positiveScale(value,label){
    if(!I.positive(numeric(value)))throw new RangeError(label+' must be a finite positive number');
    return value;
  }
  function scalePatch(scene,texelsPerUnit){
    if(!scene||Object.getPrototypeOf(scene)!==Object.prototype||typeof scene.id!=='string'||!Array.isArray(scene.solids))
      throw new TypeError('A tileset needs a retained scene with an ID and solids');
    const density=texelsPerUnit===null?null:positiveScale(texelsPerUnit,'Texels per unit');
    return {tilesetDefaults:{...scene.tilesetDefaults,texelsPerUnit:density}};
  }
  function sourceCorners(binding,count){
    if(count===4)return [0,1,2,3];
    const slots=binding?.data?.uvCorners;
    if(count===3 && binding && !binding.review &&
      I.source(binding.domain==='faces',binding.data?.format==='ink-studio/tileset-face-source',binding.data?.version===1) &&
      Array.isArray(slots) && slots.length===3 && I.slots(numeric(slots[0]),numeric(slots[1]),numeric(slots[2])))
      return slots.slice();
  }
  function oriented(uvs,{rotation,flipX,flipY}){
    const result=[];
    for(let i=0;i<4;i++)result[I.destination(i,numeric(rotation),!!flipX,!!flipY)]=uvs[i];
    return result;
  }
  function cropSource(asset,crop,texelBounds=[crop.x,crop.y,I.endOf(crop.x,crop.width),I.endOf(crop.y,crop.height)],paint){
    const [left,right]=I.centers(texelBounds[0],texelBounds[2],crop.x,crop.width,asset.width);
    const [top,bottom]=I.centers(texelBounds[1],texelBounds[3],crop.y,crop.height,asset.height);
    const uvs=[[left,bottom],[right,bottom],[right,top],[left,top]];
    return {source:{format:'ink-studio/tileset-face-source',version:1,selection:crop,
      atlasSize:[asset.width,asset.height],...(paint&&{paint})},pigmentUV:paint?oriented(uvs,paint):uvs};
  }

  const choices=[0,90,180,270].flatMap(rotation=>[false,true].map(flipX=>({rotation,flipX,flipY:false})));
  function orientationOf(points,hint,slots=[0,1,2,3]){
    if(points.length!==slots.length)return {};
    const [left,top,right,bottom]=I.bounds(points);
    const reference=[[left,bottom],[right,bottom],[right,top],[left,top]];
    const fits=paint=>{
      const uv=oriented(reference,paint);
      return slots.every((slot,i)=>{
        if(!uv[slot])throw new TypeError("Cannot read properties of undefined (reading 'every')");
        return I.matches(uv[slot],points[i]);
      });
    };
    if(hint&&fits(hint))return {paint:hint,orientationStatus:'retained'};
    const matches=choices.filter(fits);
    return matches.length?{paint:matches[0],orientationStatus:matches.length>1?'ambiguous':'uv-inferred'}:{};
  }
  function retainedHint(value){
    if(!value||Object.getPrototypeOf(value)!==Object.prototype||
      Object.keys(value).some(k=>!['rotation','flipX','flipY'].includes(k)))return;
    const {rotation=0,flipX=false,flipY=false}=value;
    if([0,90,180,270].includes(rotation)&&typeof flipX==='boolean'&&typeof flipY==='boolean')
      return {rotation,flipX,flipY};
  }
  function recover(asset,tileset,texels,binding,slots){
    const bounds=I.bounds(texels), data=binding?.data, prior=data?.selection;
    const margins=pick=>I.margins(...bounds,pick.x,pick.y,pick.width,pick.height);
    const valid=pick=>[pick.x,pick.y,pick.width,pick.height].every(Number.isSafeInteger)&&
      I.fits(pick.x,pick.width,asset.width)&&I.fits(pick.y,pick.height,asset.height);
    const usable=!binding?.review&&!data?.review&&prior?.tileset===tileset&&
      data.atlasSize?.[0]===asset.width&&data.atlasSize?.[1]===asset.height&&valid(prior)&&I.contained(margins(prior));
    const [x,y,width,height]=usable?[prior.x,prior.y,prior.width,prior.height]:I.selection(...bounds);
    const selection={format:'ink-studio/tileset-selection',version:1,tileset,x,y,width,height};
    if(!valid(selection))throw new RangeError('Use whole texels inside the tileset with positive width and height');
    const hint=usable?retainedHint(data.paint??{}):undefined;
    const orientation=orientationOf(texels,hint,slots);
    const [left,top,right,bottom]=margins(selection).map(value=>I.inset(value));
    return {selection,...orientation,uvInset:{left,top,right,bottom},sourceStatus:usable?'retained':'uv-inferred',
      ...(binding&&!usable&&{sourceNotice:'retained-source-needs-review'})};
  }
  function touches(triangle,min,max){
    if(triangle.length<3 && I.overlaps(triangle,min,max)){
      if(triangle.length===2 && !I.touches([...triangle,triangle[0]],min,max))return false;
      // As in Studio, an overlapping incomplete triangle has no next edge.
      throw new TypeError('undefined is not iterable (cannot read property Symbol(Symbol.iterator))');
    }
    return I.touches(triangle,min,max);
  }
  for(const [api,methods] of Object.entries({
    tilesets:{validId,dimensions,positiveScale,scalePatch},tilesetFaces:{sourceCorners,cropSource},
    tilesetEyedrop:{orientationOf,recover},tilesetAtlasSelection:{touches}
  }))for(const [key,fn] of Object.entries(methods))provide('KIT.authoring.'+api+'.'+key,fn);
  return {dimensions,positiveScale};
}
