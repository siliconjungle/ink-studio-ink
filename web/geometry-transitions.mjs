import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=p=>xyz(p).map(numberValue);
const limit=(v,max)=>Number.isSafeInteger(v)&&v>=1&&v<=max;
export function transitions(I,H,data,octree){
  function stitchVoxelLevels(tree,{method='dualContour',maxSamples=4400000,maxSegments=3800000}={}){
    if(!tree?.grid||!Array.isArray(tree.leaves)||!['dualContour','surfaceNets'].includes(method)||
        !limit(maxSamples,14000000)||!limit(maxSegments,13000000))
      throw Error('Voxel transitions need a signed octree and bounded extraction');
    const {grid,bounds,edge,spacing}=tree;
    const {find,world,readField=grid.field,iso,normal,refine}=grid;
    const g=I.grid(edge,point(spacing),grid.zero);
    const work={samples:0,segments:0,crossings:0,transitionFaces:0,transitionTriangles:0};
    const cache=new Map(),seen=new Set(),active=new Map(),surfaces=[];
    function evaluate(x,y,z){
      if(work.samples>=maxSamples)throw Error('Voxel transitions exceed the signed sample budget');
      work.samples++;
      const d=readField(x,y,z)-iso;
      if(!Number.isFinite(d))throw Error('Voxel transition field must be finite');
      return d;
    }
    function signed(key,p){
      if(!cache.has(key))cache.set(key,numberValue(I.signed(evaluate(...world(p)),g)));
      return cache.get(key);
    }
    function neighbors(edge,where){
      return I.incident(edge,where).map(p=>find(...coords(p)));
    }
    function trace(segment){
      const {axis,key,run}=segment;
      if(seen.has(key))return;
      if(work.segments>=maxSegments)throw Error('Voxel transitions exceed the edge budget');
      seen.add(key);
      work.segments++;
      const near=neighbors(segment,0);
      const finer=nodes=>I.finer(nodes.map(node=>node?.width??0),run);
      if(segment.splittable&&(finer(near)||finer(neighbors(segment,1))||finer(neighbors(segment,2)))){
        for(const piece of I.split(g,segment))trace(piece);
        return;
      }
      const a=coords(segment.a),b=coords(segment.b);
      const lo=signed(segment.lo,a),hi=signed(segment.hi,b);
      if(!I.opposed(lo,hi))return;
      const nodes=[...new Set(near.filter(Boolean))];
      const hit=H.crossing(evaluate,world(a),world(b),lo,hi,{bounds,epsilon:numberValue(g.epsilon),normal,refine,axis});
      work.crossings++;
      for(const node of nodes){
        if(!active.has(node))active.set(node,{index:active.size,hits:[]});
        active.get(node).hits.push(hit);
      }
      const face=I.face(nodes.map(n=>n.depth),lo,near.every(Boolean));
      if(face.indices.length)surfaces.push({indices:face.indices.map(i=>active.get(nodes[i]).index),axis,transition:face.transition});
    }
    for(const node of tree.leaves){
      for(const segment of I.seeds(g,point(node.origin),node.width,node.bits))trace(segment);
    }
    const points=[],normals=[],errors=[],cells=[];
    for(const [node,{hits}] of active){
      const box={min:world(node.origin),max:world(coords(I.far(point(node.origin),node.width)))};
      const fitted=H.fit(hits,box,method);
      points.push(fitted.point);
      normals.push(fitted.normal);
      errors.push(fitted.error);
      cells.push({key:node.key,depth:node.depth,bounds:box});
    }
    const faces=[],triangles=[],used=new Set();
    for(const face of surfaces){
      const key=I.identity(face.indices).join('/');
      if(used.has(key))continue;
      used.add(key);
      const split=H.trianglesFor(face.indices,points,normals);
      faces.push(face);
      triangles.push(...split);
      if(face.transition){
        work.transitionFaces++;
        work.transitionTriangles+=split.length;
      }
    }
    return data.freeze({method,bounds,points,normals,errors,cells,faces,triangles,work,
      mesh:metadata=>H.meshFor(points,normals,triangles,metadata)});
  }
  function adaptiveSurface(field,bounds,{method,maxTransitionSamples,maxSegments,...options}={}){
    const tree=octree(field,bounds,options);
    return Object.freeze({tree,...stitchVoxelLevels(tree,{method,maxSamples:maxTransitionSamples,maxSegments})});
  }
  return {stitchVoxelLevels,adaptiveSurface};
}
