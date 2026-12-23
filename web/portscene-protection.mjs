import {box,point as vec,xyz} from './geometry-values.mjs';

export function protection(I,load){
  const K=load('KIT'),P=K.procedural,{V}=K;
  const kinds=['corner','seam','wall','opening'];
  const record=(value,keys)=>value && Object.getPrototypeOf(value)===Object.prototype &&
    Object.keys(value).length===keys.length && keys.every(key=>Object.hasOwn(value,key));
  const point=p=>Array.isArray(p) && p.length===3 && Array.from(p).every(n=>Number.isFinite(n) && Math.abs(n)<=1e8);
  const solid=kind=>kind==='wall';

  function check(value) {
    if (value===undefined) return [];
    if (!Array.isArray(value) || value.length>32) throw new TypeError('SDF protection takes up to 32 named feature volumes');
    const ids=new Set();
    for (const row of value) {
      if (!record(row,['id','kind','bounds']) || !load('TargetSelectors.name')(row.id) || ids.has(row.id) || !kinds.includes(row.kind) ||
          !record(row.bounds,['min','max']) || !point(row.bounds.min) || !point(row.bounds.max) ||
          !I.validBox(box(row.bounds)))
        throw new RangeError('An SDF protection needs a unique ID, a corner, seam, wall or opening kind, and positive XYZ bounds');
      ids.add(row.id);
    }
    return value;
  }

  function blocked(guards,corners,change) {
    if (!guards.length) return;
    const hull=P.spatial.boxOf(corners);
    const hit=guards[I.blocked(guards.map(g=>({kind:g.kind,bounds:box(g.bounds)})),box(hull),change??'')];
    return hit && {code:'protected-sdf-feature',feature:hit.id,kind:hit.kind};
  }

  function triangle(chunk,index) {
    const range=I.faceIndices(index);
    return chunk.indices.slice(...range).map(vertex=>chunk.positions.slice(...I.faceIndices(vertex)));
  }

  function faceKey(chunk,index,material=true,points=triangle(chunk,index)) {
    const labels=points.map(p=>p.join(','));
    const order=I.orderedKeys(labels.map(label=>label.split('').map(c=>c.charCodeAt(0))));
    const key=order.map(i=>labels[i]).join('/');
    return material ? key+':'+chunk.faceMaterials[index] : key;
  }

  function faces(chunks,guard,cell,firstOnly=false) {
    const faces=[];
    for (const chunk of chunks) {
      if (!chunk.triangles || !I.affected([box(chunk.bounds)],box(guard.bounds),cell)) continue;
      for (let index=0;index<chunk.triangles;index++) {
        const points=triangle(chunk,index);
        if (!I.intersects(points.map(vec),box(guard.bounds))) continue;
        if (firstOnly) return true;
        faces.push(faceKey(chunk,index,guard.kind==='seam',points));
      }
    }
    return firstOnly ? false : faces.sort();
  }

  function inside(chunks,origin) {
    // Use a non-axis-aligned ray. Mesh picking supplies the nearest two-sided hit.
    const direction=xyz(I.direction());
    let nearest, chosen, maxDistance=Infinity;
    for (const chunk of chunks) {
      if (!chunk.mesh) continue;
      const hit=K.sceneMeshes.intersect(chunk.mesh,{origin,direction,maxDistance},{V,rayBox:P.spatial.rayBox});
      if (hit && I.closer(hit.distance,maxDistance)) {
        maxDistance=hit.distance;
        nearest=hit;
        chosen=chunk;
      }
    }
    if (!nearest) return false;
    const [a,b,c]=triangle(chosen,nearest.triangle);
    return I.facing([a,b,c].map(vec),vec(direction));
  }

  function failure(guard,reason) {
    const {id,kind}=guard;
    throw Object.assign(new RangeError('Protected '+kind+' '+id+': '+reason),{code:'protected-sdf-feature',feature:id,kind,reason});
  }

  function retainFaces(guard,before,after) {
    if (before.length!==after.length || !I.retained(Array.from(after,(face,i)=>!(i in after)||face===before[i]),before.length))
      failure(guard,'protected geometry or seam material changed');
  }

  function verify(guards,chunks,bricks,previous,dirty) {
    const checked=[];
    for (const guard of guards) {
      if (dirty && !I.affected(dirty.map(box),box(guard.bounds),bricks.cell)) continue;
      const probes=I.probes(box(guard.bounds)).map(xyz);
      if (guard.kind==='wall' || guard.kind==='opening') {
        if (probes.some(p=>I.crosses(solid(guard.kind),bricks.distance(...p))))
          failure(guard,'signed field crossed the reserved volume');
        if (faces(chunks,guard,bricks.cell,true) || inside(chunks,probes[13])!==solid(guard.kind))
          failure(guard,'mesh lost the reserved volume at this lattice resolution');
      } else {
        const next=faces(chunks,guard,bricks.cell);
        if (!next.length) failure(guard,'no protected mesh faces at this lattice resolution');
        if (previous) {
          const old=faces(previous.chunks,guard,bricks.cell);
          retainFaces(guard,old,next);
          if (probes.some(p=>I.changed(bricks.distance(...p),previous.bricks.distance(...p))))
            failure(guard,'protected geometry or seam material changed');
        }
      }
      checked.push(guard.id);
    }
    return checked;
  }

  return {check,blocked,verify,faceKey,retainFaces};
}
