import {point as vec,xyz,box} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function derived(I,load){
  const K=load('KIT');
  const point=p=>Array.isArray(p) && p.length===3 && Array.from(p).every(Number.isFinite);
  const fields=(value,keys)=>value && Object.getPrototypeOf(value)===Object.prototype &&
    Object.keys(value).every(key=>keys.includes(key));

  function settings(raw={}) {
    if (!fields(raw,['depthProxy','shadow','bakePaint','splats']) ||
        ['depthProxy','shadow'].some(key=>raw[key]!==undefined && typeof raw[key]!=='boolean') ||
        raw.bakePaint!==undefined && typeof raw.bakePaint!=='function')
      throw new TypeError('SDF derived assets accept depthProxy, shadow, bakePaint, and splats');
    const {depthProxy=false,shadow=false,bakePaint,splats=false}=raw;
    const maxSplats=splats===true ? 200000 : splats?.maxSplats ?? 200000;
    if (splats!==false && splats!==true && (!fields(splats,['maxSplats']) ||
        !Number.isSafeInteger(maxSplats) || maxSplats<1 || maxSplats>500000))
      throw new RangeError('SDF splat bakes need a budget of 1 to 500000 patches');
    return {depthProxy,shadow,bakePaint,maxSplats:I.budget(!!splats,maxSplats)};
  }

  function paint(bake,source,base) {
    const result=bake?.(source);
    if (result===undefined) return {uvs:new Float32Array(I.uvLength(source.positions.length)),materials:base};
    if (!fields(result,['uvs','materials']) || !result.uvs || !Array.isArray(result.materials) ||
        result.materials.length!==base.length || base.some((row,i)=>result.materials[i]?.id!==row.id))
      throw new TypeError('SDF paint bakes need UVs and the same ordered material IDs');
    for (const material of result.materials) {
      const texture=load('SemanticTextureMipmaps.texture')(material.texture);
      const data=texture?.pixels;
      for(let i=0;i<(data?.length??0);i+=4096)
        if(!I.opaque(data.slice(i,i+4096)))throw new RangeError('SDF paint bakes need opaque pigment');
    }
    return result;
  }

  function splats(mesh,positions,indices,max) {
    if (mesh.triangles>max) throw new RangeError('SDF splat patches exceed the field budget');
    const builder=load('makeBuilder')(1,undefined,{initialCapacity:mesh.triangles});
    for (let triangle=0;triangle<mesh.triangles;triangle++) {
      const vertices=indices.slice(...I.faceIndices(triangle)).map(i=>positions.slice(...I.faceIndices(i)));
      const cover=I.cover(vertices.map(vec)).map(xyz);
      const {color,material}=K.sceneMeshes.trianglePigment(mesh,triangle);
      const pigment=I.pigment(color);
      K.surfacePatches.triangle(builder,cover,{...pigment,object:mesh.objectId,
        material,target:{entity:mesh.objectId,surface:mesh.id}});
    }
    return Object.freeze(builder.finish({id:mesh.id,dither:0},{consumePendingPaint:false}));
  }

  function assemble(chunks,trace,options,previousShape,describe) {
    const meshes=Object.freeze(chunks.flatMap(chunk=>chunk.mesh ? [chunk.mesh] : []));
    const {objectId,bounds}=trace;
    const shape=previousShape ?? (() => {
      function distance(x,y,z) {
        return numberValue(I.collision(box(bounds),{x,y,z},trace.distance(x,y,z)));
      }
      return Object.freeze({
        collision:Object.freeze({id:objectId,bounds,distance:point=>distance(...point)}),
        ...(options.shadow && {shadow:Object.freeze({bounds,distance})})
      });
    })();
    const assets=Object.freeze({
      meshes,
      paintBakes:Object.freeze(meshes.map(K.sceneMeshes.layer)),
      depthProxies:Object.freeze(chunks.flatMap(chunk=>chunk.depthProxy ? [chunk.depthProxy] : [])),
      ...(options.maxSplats && {splats:Object.freeze(chunks.flatMap(chunk=>chunk.splats ? [chunk.splats] : []))}),
      ...shape,
      pick({origin,direction,maxDistance=100}={}) {
        if (!point(origin) || !point(direction) || I.directionLength(vec(direction))<1e-8 || !Number.isFinite(maxDistance) || maxDistance<=0)
          throw new TypeError('SDF picking needs a finite ray and positive distance');
        const axis=xyz(I.unit(vec(direction)));
        let nearest;
        for (const mesh of meshes) {
          const hit=K.sceneMeshes.rayQuery(mesh,K)({origin,direction:axis,maxDistance:nearest?.distance ?? maxDistance});
          if (hit && (!nearest || I.closer(hit.distance,nearest.distance))) nearest=hit;
        }
        return nearest ? describe?.(nearest) ?? nearest : null;
      }
    });
    return {assets,shape};
  }

  return {settings,paint,splats,assemble,splatWorld:(snapshot,options)=>splatWorld(I,load,snapshot,options)};
}

export function splatWorld(I,load,snapshot,options={}){
  if(!snapshot?.assets?.splats)throw new TypeError('Enable derived splats before building their presentation world');
  const parts=snapshot.assets.splats;
  const {pal,bg,fog,outline,seed}=parts[0]??load('makeBuilder')(1,undefined,{initialCapacity:1}).finish({},{consumePendingPaint:false});
  return load('SplatProvenance.join')(parts,{id:snapshot.objectId,pal,bg,fog,outline,seed,dither:0,
    radius:numberValue(I.radius(box(snapshot.bounds))),...options,brickSnapshot:snapshot});
}
