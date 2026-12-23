import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const chunk=256;
const zero=[0,0,0],finite=Number.isFinite,integer=Number.isSafeInteger;
const coords=p=>xyz(p).map(numberValue);
const inRange=(n,lo,hi)=>integer(n)&&n>=lo&&n<=hi;
const gridBox=box=>[box?.min,box?.max].every(p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(integer));

function positions(I,axis){
  const out=new Float64Array(axis.n+1);
  for(let first=0;first<out.length;first+=2048){
    const values=I.coordinates(axis,first,Math.min(2048,out.length-first));
    out.set(values.map(numberValue),first);
  }
  return out;
}

function sampleField(I,g,field,sampler,iso,maxSamples,work){
  const xs=positions(I,g.x),ys=positions(I,g.y),zs=positions(I,g.z);
  const values=new Float64Array(g.samples),read=sampler?.sample??field;
  function checked(value){
    const d=value-iso;
    if(!finite(d))throw Error('Dual extraction field must be finite');
    return d;
  }
  function evalAt(x,y,z){
    if(work.samples>=maxSamples)throw Error('Dual extraction exceeds its signed field sample budget');
    work.samples++;
    return checked(read(x,y,z));
  }
  if(sampler){
    sampler.fill(xs,ys,zs,values);
    work.samples=g.samples;
    for(let i=0;i<values.length;i++)values[i]=checked(values[i]);
  }else{
    let index=0;
    for(const z of zs)for(const y of ys)for(const x of xs)values[index++]=evalAt(x,y,z);
  }
  for(let i=0;i<values.length;i+=2048){
    const relative=Array.from(values.subarray(i,i+2048));
    values.set(I.normalize(relative,g.tolerance).map(numberValue),i);
  }
  return {values,evalAt};
}

function extract(I,H,g,field,options,nodes){
  const {points,normals,errors,active,cells,edges}=nodes;
  const {values,evalAt}=field;
  function resolve(edge){
    const {key,axis,inside,a,b,da,db}=edge;
    if(!edges.has(key)){
      const hit=H.crossing(evalAt,coords(a),coords(b),numberValue(da),numberValue(db),{...options,axis});
      edges.set(key,{key,inside,hit});
    }
    return edges.get(key).hit;
  }
  const end=g.samples-g.plane-g.width-1;
  for(let i=0;i<end;i+=chunk){
    const n=Math.min(chunk,end-i)+1;
    const run=delta=>Array.from(values.subarray(i+delta,i+delta+n));
    const batch=I.strip(g,i,run(0),run(g.width),run(g.plane),run(g.width+g.plane));
    for(const item of batch){
      const {site:{x,y,z},slot,lo,hi}=item;
      const bounds={min:coords(lo),max:coords(hi)};
      const fit=H.fit(item.edges.map(resolve),bounds,options.method);
      if(cells)cells[slot]=points.length;
      points.push(fit.point);
      normals.push(fit.normal);
      errors.push(fit.error);
      active.push({key:[x,y,z].join('/'),bounds});
    }
  }
}

function topologyFor(I,H,g,nodes,ownedEdges,crossingKeys){
  const {cells,edges,points}=nodes;
  const quads=[],triangles=[],crossings=ownedEdges&&[],keys=crossings&&crossingKeys&&[];
  const lo=point(ownedEdges?.min??zero),hi=point(ownedEdges?.max??zero);
  function append(group){
    const batch=I.faces(g,group.map(({key,inside})=>({key,inside})),!!ownedEdges,lo,hi);
    for(const {index,slots,id} of batch){
      const face=slots.map(slot=>cells[slot]);
      if(face.some(i=>i<0))continue;
      quads.push(face);
      if(crossings)crossings.push(group[index].hit);
      if(keys)keys.push(id.map(numberValue).join('/'));
      triangles.push(...H.trianglesFor(face,points));
    }
  }
  if(cells){
    let group=[];
    for(const entry of edges.values()){
      group.push(entry);
      if(group.length===chunk){append(group);group=[];}
    }
    if(group.length)append(group);
  }
  return {quads,triangles,...(crossings&&{crossings}),...(keys&&{crossingKeys:keys})};
}

export function dualSurfaces(I,H,data,spatial,gridSampler){
  function dualGrid(field,rawBounds,{
    method='dualContour',cell=.12,iso=0,normal,refine=2,maxCells=250000,maxSamples=3800000,
    latticeBounds,ownedEdges,topology=true,captureField=false,crossingKeys=false
  }={}){
    if(latticeBounds!==undefined&&!gridBox(latticeBounds))
      throw Error('An aligned lattice needs integer XYZ bounds');
    if(ownedEdges!==undefined&&(!latticeBounds||!topology||!gridBox(ownedEdges)||
        ownedEdges.min.some((v,i)=>v<latticeBounds.min[i]||v>=ownedEdges.max[i]||ownedEdges.max[i]>latticeBounds.max[i])))
      throw Error('Owned dual edges need integer bounds within the extraction lattice');
    const origin=point(latticeBounds?.min??zero),end=point(latticeBounds?.max??zero);
    const bounds=spatial.bounds(latticeBounds?{
      min:coords(I.scale(origin,Number(cell))),max:coords(I.scale(end,Number(cell)))
    }:rawBounds);
    const validSize=bounds.max.every((v,i)=>v-bounds.min[i]>1e-7&&v-bounds.min[i]<2e6);
    if(typeof field!=='function'||!['dualContour','surfaceNets'].includes(method)||!validSize||
        !finite(cell)||cell<1e-6||!finite(iso)||normal!==undefined&&typeof normal!=='function'||
        !inRange(refine,0,8)||!inRange(maxCells,1,1000000)||!inRange(maxSamples,1,14000000)||
        ![topology,captureField,crossingKeys].every(x=>typeof x==='boolean'))
      throw Error('Dual extraction needs a bounded signed field and resolution');
    const g=I.grid(point(bounds.min),point(bounds.max),origin,end,!!latticeBounds,cell,maxCells,maxSamples);
    if(!g.valid)throw Error('Dual extraction exceeds its lattice budget');
    const axes=[g.x,g.y,g.z],counts=axes.map(a=>a.n),spacing=axes.map(a=>numberValue(a.step));
    const work={cells:g.voxels,samples:0,active:0};
    const sampled=sampleField(I,g,field,gridSampler?.(field),iso,maxSamples,work);
    const points=[],normals=[],errors=[],active=[];
    const nodes={points,normals,errors,active,edges:new Map(),cells:topology?new Int32Array(g.voxels).fill(-1):null};
    extract(I,H,g,sampled,{method,bounds,epsilon:numberValue(g.epsilon),normal,refine},nodes);
    const surface=topologyFor(I,H,g,nodes,ownedEdges,crossingKeys);
    work.active=points.length;
    const {triangles}=surface;
    return data.freeze({method,bounds,counts,spacing,points,normals,errors,active,...surface,work,
      ...(captureField?{fieldSamples:copySamples(sampled.values)}:{}),
      mesh:metadata=>H.meshFor(points,normals,triangles,metadata)});
  }
  return {dualGrid,
    surfaceNets:(field,bounds,options)=>dualGrid(field,bounds,{...options,method:'surfaceNets'}),
    dualContour:(field,bounds,options)=>dualGrid(field,bounds,{...options,method:'dualContour'})};
}
// Keep the captured sample buffer independent of all the temporary caches.
const copySamples=values=>()=>values.slice();
