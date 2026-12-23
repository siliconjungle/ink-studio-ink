import {xyz as point} from './portfield-sample.mjs';
import {numberValue} from './numeric-values.mjs';

export function installChunks({ink,provide,load}){
  const I=ink('portfield_chunks');
  const finite = Number.isFinite, integer = Number.isSafeInteger;
  const name = value => typeof value === 'string' && value.length > 0;
  const vector = (value, n, check) => Array.isArray(value) && value.length === n && Array.from(value).every(check);
  function grid({ size = 16, dimensions = 3, origin = Array(dimensions === 2 ? 2 : 3).fill(0) } = {}) {
    if (![2, 3].includes(dimensions) || !vector(origin, dimensions, finite) || !finite(size) || size <= 0)
      throw new RangeError('Chunk grids need two or three dimensions, a finite origin and positive cell size');
    const c={size,origin:origin.slice()};
    const coordinates = value => {
      if (!vector(value, dimensions, integer)) throw new RangeError('Expected signed safe-integer chunk coordinates');
      return Object.freeze(value.slice());
    };
    function index(point) {
      if (!vector(point, dimensions, finite)) throw new TypeError('Expected a finite grid point');
      const ids=I.index(c,point);
      if(!ids.length)throw new RangeError('Point exceeds the coordinate precision of this grid');
      return Object.freeze(ids);
    }
    function bounds(at){
      const {min,max}=I.bounds(c,coordinates(at));
      if (!min.every((value, axis) => finite(value) && finite(max[axis]) && max[axis] > value))
        throw new RangeError('Chunk bounds exceed the coordinate precision of this grid');
      return Object.freeze({ min: Object.freeze(min), max: Object.freeze(max) });
    }
    function cover({ min, max } = {}, { limit = 4096 } = {}) {
      if (!vector(min, dimensions, finite) || !vector(max, dimensions, finite) ||
          max.some((value, axis) => value <= min[axis]) || !integer(limit) || limit < 1)
        throw new RangeError('Chunk windows need finite, nonempty bounds and a positive limit');
      const result=I.cover(c,index(min),index(max),max,limit);
      if(!result.length)throw new RangeError('Chunk window exceeds its limit');
      return Object.freeze(result.map(Object.freeze));
    }
    function key(place, at) {
      if (!name(place)) throw new TypeError('A chunk address needs a place ID');
      return JSON.stringify([place, ...coordinates(at)]);
    }
    function address(value) {
      const parts = typeof value === 'string' && JSON.parse(value);
      if (!Array.isArray(parts) || !name(parts[0])) throw new TypeError('Expected a grid chunk key');
      const [place, ...at] = parts, index = coordinates(at);
      if (value !== key(place, index)) throw new TypeError('Expected a canonical grid chunk key');
      return Object.freeze({ place, index });
    }
    return Object.freeze({ index, bounds, cover, key, address });
  };

  const xyz = p => Array.isArray(p) && p.length === 3 && Array.from(p).every(finite);
  const screen = Object.freeze([-1, 1, -1, 1]);

  function camera({ eye, right, up, back, tangent, aspect, ortho = false, near = .4, far = 400, observer = eye, pixelHeight } = {}) {
    if (![eye, right, up, back, observer].every(xyz) || ![tangent, aspect, near, far].every(finite) ||
        pixelHeight !== undefined && (!Number.isSafeInteger(pixelHeight) || pixelHeight < 1) ||
        tangent <= 0 || aspect <= 0 || near <= 0 || far <= near || typeof ortho !== 'boolean')
      throw new TypeError('Streaming needs a finite camera pose, projection and depth range');
    if(!I.valid(pose({eye,right,up,back,tangent,aspect,ortho,near,far,pixelHeight})))
      throw new RangeError('Streaming camera axes must form an orthonormal basis');
    return Object.freeze({ ...Object.fromEntries(Object.entries({ eye, right, up, back, observer })
      .map(([key, value]) => [key, Object.freeze(value.slice())])), tangent, aspect, ortho, near, far, ...(pixelHeight !== undefined && { pixelHeight }) });
  }

  function bounds(value) {
    if (!xyz(value?.min) || !xyz(value.max) || value.min.some((v, axis) => v > value.max[axis]))
      throw new TypeError('Streaming chunks need ordered finite XYZ bounds');
    return Object.freeze({ min: Object.freeze(value.min.slice()), max: Object.freeze(value.max.slice()) });
  }
  function pose({eye,right,up,back,tangent,aspect,ortho,near,far,pixelHeight=0}){
    return {eye:point(eye),right:point(right),up:point(up),back:point(back),tangent,aspect,ortho,near,far,pixelHeight};
  }
  function frustum(camera,window=screen,entrance){
    return I.frustum(pose(camera),window,entrance?[{origin:point(entrance.origin),normal:point(entrance.normal)}]:[])
      .map(row=>row.map(numberValue));
  }
  function visible({min,max},planes,conservative=false){
    return I.visible({min,max},planes,!!conservative);
  }
  function distance({min,max},point){
    return numberValue(I.distance({min,max},point));
  }
  function projected({min,max},camera,window){
    if(!camera.pixelHeight)throw new TypeError('Projected chunk budgets need camera.pixelHeight');
    const {scale,pixels}=I.projected({min,max},pose(camera),window);
    return {scale:numberValue(scale),pixels:numberValue(pixels)};
  }
  function aperture(camera, opening) {
    if (typeof opening?.camera !== 'function' || !opening.from || !opening.to ||
        !(opening.halfWidth > 0) || !(opening.halfHeight > 0))
      throw new TypeError('Streaming portal views need an oriented doorway');
    const { origin, normal, right, up } = opening.from;
    const hit=I.aperture(pose(camera),{origin:point(origin),normal:point(normal),right:point(right),up:point(up),
      w:+opening.halfWidth,h:+opening.halfHeight});
    return hit.window.length?{area:hit.area,window:Object.freeze(hit.window.map(numberValue))}:null;
  }
  const R=ink('portfield_realizer'),MAX_CHUNKS=4096;
  const order=(a,b)=>a<b?-1:a>b?1:0;
  const spatial=value=>load('KIT.procedural.spatial.bounds')(value);
  function descriptor(raw) {
    if (!raw || !name(raw.key) || !(name(raw.revision) || Number.isSafeInteger(raw.revision))) {
      throw new Error('Chunks need a stable key and a string or integer revision');
    }
    const dependencies = raw.dependencies ?? [];
    if (!Array.isArray(dependencies) || dependencies.length > MAX_CHUNKS || !dependencies.every(name)) {
      throw new Error('Chunk dependencies must be bounded lists of ids');
    }
    return Object.freeze({
      key: raw.key,
      revision: raw.revision,
      bounds: raw.bounds == null ? null : load('KIT.procedural.data.freeze')(spatial(raw.bounds)),
      dependencies: Object.freeze([...new Set(dependencies)].sort(order)),
      input: raw.input
    });
  }

  function realizer({ preview, refine = preview }, initial, sequence) {
    if (typeof preview !== 'function' || typeof refine !== 'function') {
      throw new Error('A chunk realizer needs preview and refinement builders');
    }
    let current = initial,
      active = null,
      serial = sequence;
    const clean=()=>({ids:[],regions:[],all:false});
    let dirt=clean(),names=[];
    function cancel() {
      if (!active) return false;
      const request = active;
      active = null;
      request.abort();
      return true;
    }

    async function update(descriptors, { quality = 'final', changedIds = [], regions = [] } = {}) {
      if (
        !['preview', 'final'].includes(quality) ||
        !Array.isArray(descriptors) ||
        descriptors.length > MAX_CHUNKS ||
        !Array.isArray(changedIds) ||
        changedIds.length > MAX_CHUNKS ||
        !changedIds.every(name) ||
        !Array.isArray(regions) ||
        regions.length > MAX_CHUNKS
      ) {
        throw new Error('Invalid chunk update or dirty-region budget');
      }
      const next = descriptors.map(descriptor).sort((a, b) => order(a.key, b.key));
      if (next.some((entry, i) => i && entry.key === next[i - 1].key)) throw new Error('Chunk keys must be unique');
      const normalizedRegions = regions.map(spatial);
      cancel();
      const request = new AbortController();
      active = request;

      // Re-intern names per request. Retain only the dirty IDs across aborts.
      const keys=new Map(),values=[];
      const token=value=>{
        if(!keys.has(value))keys.set(value,values.push(value)-1);
        return keys.get(value);
      };
      const encode=(entry,quality)=>({key:token(entry.key),revision:token(entry.revision),
        deps:entry.dependencies.map(token),box:entry.bounds??{min:[],max:[]},final:quality==='final'});
      const prior=Array.from(current.values());
      const builder=quality==='final'?refine:preview;
      try{
        dirt=R.invalidate({...dirt,ids:names.map(token)},changedIds.map(token),normalizedRegions);
        names=dirt.ids.map(id=>values[id]);
        const plan=R.plan(prior.map(row=>encode(row.descriptor,row.quality)),next.map(row=>encode(row,quality)),dirt,keys.size);
        const staged=[];
        for(const action of plan.steps){
          const entry=next[action.index],previous=prior[action.previous];
          if(!action.build){staged.push(previous);continue;}
          const value = await builder(
            entry,
            Object.freeze({
              signal: request.signal,
              quality,
              previous: previous?.value,
              previousQuality: previous?.quality
            })
          );
          if (active !== request) return null;
          const chunk = Object.freeze({ key: entry.key, descriptor: entry, quality, value });
          staged.push(chunk);
        }
        if(active!==request)return null;
        current=new Map(staged.map(row=>[row.key,row]));
        names=[];
        dirt=clean();
        return Object.freeze({sequence:++serial,quality,
          replaced:Object.freeze(plan.replaced.map(i=>staged[i])),
          removed:Object.freeze(plan.removed.map(i=>prior[i].key)),
          regions:Object.freeze([...plan.oldBounds.map(i=>prior[i].descriptor.bounds),
            ...plan.newBounds.map(i=>next[i].bounds)])});
      } catch (error) {
        if (active !== request) return null;
        throw error;
      } finally {
        if (active === request) active = null;
      }
    }

    return Object.freeze({
      update,
      cancel,
      fork: () => realizer({ preview, refine }, current, serial),
      get: key => current.get(key) ?? null,
      entries: () => Object.freeze([...current.values()])
    });
  }

  provide('KIT.procedural.chunks.create',(options={})=>realizer(options,new Map(),0));
  provide('KIT.procedural.chunks.grid',grid);
  for(const [key,fn] of Object.entries({camera,bounds,frustum,visible,distance,projected,aperture}))
    provide('KIT.procedural.chunks.visibility.'+key,fn);
}
