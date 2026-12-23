import {point,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const triples=(values,limit)=>values&&values.length%3===0&&values.length<=limit*3&&
  Array.from({length:values.length/3},(_,i)=>Array.from(values.slice(3*i,3*i+3)));
const faceLike=f=>(Array.isArray(f)||ArrayBuffer.isView(f))&&f.length>=3&&f.length<=64&&
  f.every(i=>Number.isSafeInteger(i)&&i>=0&&i<250000);
const unpack=f=>Array.isArray(f)?f:Array.from(f);
const invalid=()=>new RangeError('Expected a bounded indexed mesh');
const overBudget=()=>new RangeError('Mesh paths exceed the edge budget');

export function indexedPaths(I,load){
  function topology(mesh){
    const indices=mesh?.tri??mesh?.indices??mesh?.triangles;
    const positions=mesh?.pos??mesh?.positions??(indices&&mesh?.points);
    const points=Array.isArray(mesh?.points?.[0])?mesh.points:triples(positions,250000);
    const faces=mesh?.faces??triples(indices,500000);
    if(!Array.isArray(points)||!points.length||points.length>250000||!points.every(p=>vector(p))||
       !Array.isArray(faces)||faces.length>500000)throw invalid();
    // Keep the original nested arrays and typed faces visible to callers.
    for(let i=0;i<faces.length;i+=4096){
      const part=faces.slice(i,i+4096);
      if(!part.every(faceLike)||!I.validFaces(points.length,part.map(unpack)))throw invalid();
    }
    return {points,faces};
  }

  function costs(points,faces,budget,callback){
    const {rows,over}=I.edges(faces,budget);
    if(over)throw overBudget();
    // An author callback can edit the next pair of vertices. Resolve length
    // immediately before each invocation, after the entire budget check.
    const signed=faces.map(face=>face.some(i=>Object.is(i,-0)));
    return rows.map(({a,b,faces})=>{
      const from=points[a],to=points[b],length=numberValue(I.distance(point(from),point(to)));
      const cost=callback({from,to,a:a===0&&signed[faces[0]]?-0:a,b,length,faces});
      if(!(cost>=0))throw new RangeError('Edge costs must be nonnegative or infinity');
      return {a,b,cost:+cost};
    });
  }

  function meshPaths(mesh,{sources,edgeCost,maxCost=Infinity,maxEdges=1e6}={}){
    const {points,faces}=topology(mesh),n=points.length;
    const vertex=i=>Number.isSafeInteger(i)&&i>=0&&i<n;
    if(!Array.isArray(sources)||!sources.length||!sources.every(vertex)||
       (edgeCost!==undefined&&typeof edgeCost!=='function')||!(maxCost>=0)||!Number.isSafeInteger(maxEdges)||maxEdges<1)
      throw new RangeError('Mesh paths need source vertices and bounded edge costs');
    const indexed=faces.map(unpack);
    const result=edgeCost?I.solve(n,costs(points,indexed,maxEdges,edgeCost),sources,+maxCost):
      I.paths(points.map(point),indexed,sources,+maxCost,maxEdges);
    if(result.over)throw overBudget();
    const distances=Float64Array.from(result.nodes,v=>numberValue(v.distance));
    const predecessor=Int32Array.from(result.nodes,v=>v.parent-1);
    const origin=Int32Array.from(result.nodes,v=>v.source-1);
    function path(target){
      if(!vertex(target))throw new RangeError('Unknown mesh vertex');
      if(origin[target]<0)return null;
      // Assemble a fresh view from the public, mutable typed arrays.
      const indices=[];
      for(let i=target;i>=0;i=predecessor[i])indices.push(i);
      indices.reverse();
      return {indices,points:indices.map(i=>points[i].slice()),distances:indices.map(i=>distances[i]),
        cost:distances[target],source:origin[target]};
    }
    let field;
    function distanceAt(p){
      if(!field){
        const channels=I.channels(Array.from(distances));
        field=load('KIT.procedural.attributes.mesh')(mesh,{vertex:{
          reachable:{type:'number',values:Float64Array.from(channels.reachable)},
          distance:{type:'number',values:Float64Array.from(channels.distance)}
        }});
      }
      const hit=field.sample(p);
      return hit?numberValue(I.interpolate(hit.values.reachable,hit.values.distance)):Infinity;
    }
    return {distances,predecessor,origin,path,distanceAt,curves:targets=>targets.map(path).filter(Boolean)};
  }
  return {topology,meshPaths};
}
