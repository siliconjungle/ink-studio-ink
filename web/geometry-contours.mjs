import {numberValue} from './numeric-values.mjs';

const size=2048;
const valid=p=>Array.isArray(p)&&p.length===2&&p.every(x=>Number.isFinite(x)&&Math.abs(x)<=1e6);
function axis(I,span){
  const values=new Float64Array(span.n+1);
  for(let i=0;i<values.length;i+=size){
    const part=I.coordinates(span,i,Math.min(size,values.length-i));
    values.set(part.map(numberValue),i);
  }
  return values;
}
function probes(samples,start,count){
  return Array.from(samples.subarray(start,start+count),x=>Number.isNaN(x)?
    {relative:0,valid:false}:{relative:x,valid:true});
}
export function contours(I,data){
  function march(field,{bounds,cell=.1,iso=0,maxCells=120000}={}){
    if(typeof field!=='function'||!valid(bounds?.min)||!valid(bounds?.max)||
      bounds.min.some((v,i)=>v>=bounds.max[i])||!Number.isFinite(cell)||cell<1e-6||
      !Number.isFinite(iso)||!Number.isSafeInteger(maxCells)||maxCells<1||maxCells>500000)
      throw Error('Contours need an ordered 2D domain, finite level and valid work limits');
    const g=I.grid(...bounds.min,...bounds.max,cell,maxCells);
    if(!g.valid)throw Error('Contours exceed their cell budget');
    const xs=axis(I,g.x),ys=axis(I,g.y);
    const samples=new Float64Array(xs.length*ys.length);
    let at=0;
    // Keep authored callbacks in row order and stop at their first error.
    for(const y of ys)for(const x of xs){
      const value=field(x,y),relative=value===null?NaN:value-iso;
      if(value!==null&&(!Number.isFinite(value)||!Number.isFinite(relative)))
        throw Error('Contour field must return a finite value or null');
      samples[at++]=relative;
    }
    const ids=new Uint32Array(samples.length*3),points=[],links=[];
    function index({key,x,y}){
      if(ids[key]===0)ids[key]=points.push([numberValue(x),numberValue(y)]);
      return ids[key]-1;
    }
    const end=samples.length-xs.length-1;
    for(let i=0;i<end;i+=size){
      const count=Math.min(size,end-i)+1;
      const cells=I.strip(g,i,probes(samples,i,count),probes(samples,i+xs.length,count));
      for(const {points:crossings,pairs} of cells){
        const slots=crossings.map(index);
        for(let j=0;j<pairs.length;j+=2)links.push({a:slots[pairs[j]],b:slots[pairs[j+1]]});
      }
    }
    const paths=I.stitch(points.length,links);
    return data.freeze(paths.map(({indices,closed})=>({points:indices.map(i=>points[i]),closed})));
  }
  return {march};
}
