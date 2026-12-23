import {point,xyz,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coordinates=p=>xyz(p).map(numberValue);
const badSample='Implicit mesh field must return finite values';
function positions(I,axis){
  const out=new Float64Array(axis.n+1);
  for(let i=0;i<out.length;i+=2048){
    out.set(I.coordinates(axis,i,Math.min(2048,out.length-i)).map(numberValue),i);
  }
  return out;
}
function sample(I,g,field,options){
  const xs=positions(I,g.x),ys=positions(I,g.y),zs=positions(I,g.z);
  const values=new Float64Array(g.samples);
  function write(i,d){
    if(options.allowMissing&&d===null)values[i]=NaN;
    else if(!Number.isFinite(d))throw Error(badSample);
    else values[i]=d;
  }
  if(options.prepareColumn){
    for(let z=0;z<zs.length;z++)for(let x=0;x<xs.length;x++){
      const evaluate=options.prepareColumn(xs[x],zs[z]);
      if(typeof evaluate!=='function')throw Error('An implicit mesh column must return a field of y');
      for(let y=0;y<ys.length;y++)write(x+g.width*y+g.plane*z,evaluate(ys[y]));
    }
  }else{
    let i=0;
    for(const z of zs)for(const y of ys)for(const x of xs)write(i++,field([x,y,z]));
  }
  return values;
}

export function implicit(I,data,builder){
  function march(field,bounds,options,emit,stream){
    const o=Object.assign({resolution:.12,maxCells:30000,edgeRefinements:0},options);
    if(typeof field!=='function'||!vector(bounds?.min)||!vector(bounds?.max)||bounds.min.some((v,i)=>v>=bounds.max[i])||
      !Number.isFinite(o.resolution)||o.resolution<=0||!Number.isSafeInteger(o.maxCells)||o.maxCells<8)
      throw Error('Implicit meshes need a finite box, field and sampling budget');
    if(o.prepareColumn!==undefined&&typeof o.prepareColumn!=='function')
      throw Error('Implicit mesh column preparation needs a callback');
    if(!bounds.max.every((v,i)=>Number.isFinite(v-bounds.min[i]))||o.maxCells>2000000||
      !Number.isInteger(o.edgeRefinements)||o.edgeRefinements<0||o.edgeRefinements>12)
      throw Error('Implicit mesh extent and sampling budget exceed supported limits');
    const g=I.grid(point(bounds.min),point(bounds.max),o.resolution,o.maxCells);
    const values=sample(I,g,field,o);
    function refine(edge){
      for(let j=0;j<o.edgeRefinements;j++){
        const d=field(coordinates(edge.p));
        if(o.allowMissing&&d===null)return I.bisect(edge,0,true).p;
        if(!Number.isFinite(d))throw Error(badSample);
        edge=I.bisect(edge,d,false);
      }
      return edge.p;
    }
    function send(faces){
      for(const {a,b,c,normal,emit:valid} of faces)if(valid)
        emit(coordinates(a),coordinates(b),coordinates(c),stream?coordinates(normal):undefined);
    }
    const end=g.samples-g.plane-g.width-1,size=o.edgeRefinements?64:256;
    for(let i=0;i<end;i+=size){
      const n=Math.min(size,end-i)+1;
      const run=delta=>Array.from(values.subarray(i+delta,i+delta+n));
      const window=[g,i,run(0),run(g.width),run(g.plane),run(g.width+g.plane)];
      if(!o.edgeRefinements)send(I.triangles(...window,stream));
      else for(const patch of I.patches(...window))send(I.faces(patch.edges.map(refine),patch.inside,stream));
    }
    return data.freeze({cells:g.cells,counts:[g.x.n,g.y.n,g.z.n],resolution:numberValue(g.step)});
  }
  function implicitSurface(field,bounds,options){
    const mesh=builder(),limit=options?.maxTriangles;
    if(limit!==undefined&&(!Number.isSafeInteger(limit)||limit<1))
      throw Error('Implicit mesh triangle budget must be a positive integer');
    let count=0;
    const sampling=march(field,bounds,options,(a,b,c)=>{
      if(limit!==undefined&&++count>limit)throw Error('Implicit mesh exceeds its triangle budget');
      mesh.triangle(a,b,c,options?.meta);
    },false);
    return {...mesh.finish(),sampling};
  }
  function implicitTriangles(field,bounds,options,emit){
    if(typeof emit!=='function')throw Error('Implicit triangles need an output callback');
    return march(field,bounds,options,emit,true);
  }
  return {implicitSurface,implicitTriangles};
}
