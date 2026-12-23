import {numberValue} from './numeric-values.mjs';

const integer=(v,a,b)=>Number.isSafeInteger(v)&&v>=a&&v<=b;
const chunk=4096;
const read=(buffer,start,end)=>buffer?Array.from(buffer.subarray(start,end)):[];
const slice=(field,start,end)=>({
  costs:read(field?.costs,start,end),owners:read(field?.owners,start,end)
});

function transform(I,mask,size,spacing,wrap,inside,indices){
  const n=mask.length,costs=new Float64Array(n),owners=indices?new Int32Array(n):null;
  for(let start=0;start<n;start+=chunk){
    const initial=I.seed(read(mask,start,start+chunk),start,inside,indices);
    for(let i=0;i<initial.costs.length;i++)costs[start+i]=numberValue(initial.costs[i]);
    if(owners)owners.set(initial.owners,start);
  }
  // Marshal complete lines. A wide line gets one batch to itself. The
  // wrapped copies and the envelope stay inside the Ink kernel.
  let stride=1;
  for(let axis=0;axis<size.length;axis++){
    const width=size[axis];
    if(width===1)continue;
    const lines=n/width,capacity=Math.max(1,Math.floor(chunk/width));
    const offsets=new Uint32Array(capacity*width);
    const values=[],ids=[];
    for(let start=0;start<lines;start+=capacity){
      const end=Math.min(start+capacity,lines);
      let used=0;
      for(let line=start;line<end;line++){
        const base=Math.floor(line/stride)*stride*width+line%stride;
        for(let i=0,p=base;i<width;i++,p+=stride){
          offsets[used]=p;
          values[used]=costs[p];
          if(owners)ids[used]=owners[p];
          used++;
        }
      }
      values.length=used;
      if(owners)ids.length=used;
      const result=I.sweep(values,ids,width,wrap[axis],spacing[axis]);
      for(let i=0;i<used;i++){
        costs[offsets[i]]=numberValue(result.costs[i]);
        if(owners)owners[offsets[i]]=result.owners[i];
      }
    }
    stride*=width;
  }
  return {costs,owners};
}

export function distances(I){
  function distanceTransform(mask,{size,spacing=1,signed=false,indices=true,maxCells=3000000,wrap=false}={}){
    const dimensions=size?.length;
    const invalid=()=>Error('Distance transform needs a bounded binary 2D or 3D domain');
    if(!Array.isArray(size)||(dimensions!==2&&dimensions!==3)||!size.every(n=>integer(n,1,8192)))throw invalid();
    const spacings=typeof spacing==='number'?Array(dimensions).fill(spacing):spacing;
    const wrapped=typeof wrap==='boolean'?Array(dimensions).fill(wrap):wrap;
    const cells=size.reduce((n,v)=>n*v,1);
    if(!Array.isArray(spacings)||spacings.length!==dimensions||
      !spacings.every(v=>Number.isFinite(v)&&v>=1e-6&&v<=1e6)||
      !Array.isArray(wrapped)||wrapped.length!==dimensions||!Array.from(wrapped).every(v=>typeof v==='boolean')||
      !integer(maxCells,1,6000000)||!Number.isSafeInteger(cells)||cells>maxCells||
      (!Array.isArray(mask)&&!ArrayBuffer.isView(mask))||mask.length!==cells||
      typeof signed!=='boolean'||typeof indices!=='boolean')throw invalid();
    const bits=new Uint8Array(cells);
    for(let i=0;i<cells;i++){
      const v=mask[i];
      if(v!==true&&v!==false&&v!==0&&v!==1)throw Error('Distance transform masks need binary values');
      bits[i]=Number(v);
    }
    const outside=transform(I,bits,size,spacings,wrapped,false,indices);
    const inside=signed?transform(I,bits,size,spacings,wrapped,true,indices):null;
    const {costs:squared,owners:nearest}=outside;
    const distance=new Float64Array(cells);
    for(let start=0;start<cells;start+=chunk){
      const end=start+chunk;
      const batch=I.finish(read(bits,start,end),slice(outside,start,end),slice(inside,start,end));
      for(let i=0;i<batch.distance.length;i++){
        distance[start+i]=numberValue(batch.distance[i]);
        squared[start+i]=numberValue(batch.squared[i]);
      }
      if(nearest)nearest.set(batch.nearest,start);
    }
    const shape=Object.freeze(size.slice());
    function at(...p){
      if(p.length!==dimensions||!p.every((v,i)=>integer(v,0,shape[i]-1)))return null;
      const i=I.location(p[0],p[1],p[2]??0,shape[0],shape[1]);
      return {distance:distance[i],squared:squared[i],nearest:nearest?.[i]??null};
    }
    return Object.freeze({size:shape,spacing:Object.freeze(spacings.slice()),distance,squared,nearest,at});
  }
  return {distanceTransform};
}
