import {view} from './portpixel-rows.mjs';
const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const tuple=(a,n,test)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(test);
export function installMove({ink,provide},{image}){
  const I=ink('portpixel_move');
  const maxPixels=1048576, maxRegions=65536;
  const validId=id=>int(id,-1,0xffffffff);
  const pair=(value,min,max)=>tuple(value,2,n=>Number.isFinite(n) && n>=min && n<=max);
  const coordinate=value=>pair(value,-1e6,1e6);
  const identity={offset:[0,0],scale:[1,1],angle:0,depth:0,opacity:1};

  function regionTransforms(transforms, background) {
    if (!Array.isArray(transforms) || transforms.length>maxRegions)
      throw new RangeError('Region motion needs a bounded list of transforms');
    const entries=new Map();
    for (const transform of transforms) {
      const {id,offset=identity.offset,pivot,scale=identity.scale,angle=0,depth=0,opacity=1}=transform ?? {};
      const size=typeof scale==='number' ? [scale,scale] : scale;
      if (!validId(id) || id===background || entries.has(id))
        throw new RangeError('Region transform IDs must be unique and distinct from the background ID');
      if (!coordinate(offset) || (pivot!==undefined && !coordinate(pivot)) ||
          !pair(size,-256,256) || size.some(n=>Math.abs(n)<.001) ||
          !Number.isFinite(angle) || Math.abs(angle)>1e6 || !Number.isFinite(depth) ||
          !Number.isFinite(opacity) || opacity<0 || opacity>1)
        throw new RangeError('Invalid region offset, pivot, scale, angle, depth, or opacity');
      entries.set(id,{id,offset,pivot:pivot??[],scale:size,angle,depth,opacity});
    }
    return entries;
  }

  function moveRegions(source, labels, transforms = [], {background=0,keepUnlabeled=true,filter='nearest'} = {}) {
    const {width,height}=source ?? {};
    const labelView=view(labels), ids=labelView.data;
    const count=width*height;
    if (count>maxPixels || labelView.width!==width || labelView.height!==height || ids.length!==count)
      throw new RangeError('Region motion needs aligned paint and one-channel labels within its pixel budget');
    if (!validId(background) || typeof keepUnlabeled!=='boolean' || !['nearest','linear'].includes(filter))
      throw new TypeError('Invalid region background, unlabeled handling, or filter');
    const entries=regionTransforms(transforms,background);
    const {data,pivot}=image(source);
    const result=I.move({w:width,h:height,ids:Array.from(ids),data:Array.from(data),
      background,keep:keepUnlabeled,linear:filter==='linear'},Array.from(entries.values()));
    if(result.issue===1)throw new RangeError('Region labels must be integer IDs from -1 through 4294967295');
    if(result.issue===2)throw new RangeError('Region motion exceeds its region budget');
    if(result.issue===3)throw new RangeError('Region motion exceeds its transformed sample budget');
    const plane=data=>({width,height,channels:1,data});
    return {value:{width,height,channels:4,data:Uint8Array.from(result.data),...(pivot&&{pivot})},
      labels:plane(Float64Array.from(result.ids)),gaps:plane(Uint8Array.from(result.gaps))};
  }
  const prefix='KIT.procedural.pixelEffects.';
  provide(prefix+'moveRegions',moveRegions);
  provide(prefix+'operations.fx%2EmoveRegions.run',({source,labels,transforms,options})=>moveRegions(source,labels,transforms,options));
}
