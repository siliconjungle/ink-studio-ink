import {polygonize} from './portscene-extraction.mjs';
// Call user-provided fields in lattice order. Brick buffers and mutable callbacks
// remain private to the field handle, just like the Studio renderer's volumes.
import {point,xyz,box,bounds as unpack} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function density(I,load){
  function volumeBounds(value) {
    const { min, max } = value || {};
    if (![min, max].every(v => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite)) ||
        min.some((n, i) => n >= max[i])) throw new RangeError('Density needs finite XYZ bounds with positive extent');
    return { min: min.slice(), max: max.slice() };
  }

  function bounded({ bounds: extent, sample, skip } = {}) {
    const { min, max } = volumeBounds(extent);
    if (typeof sample !== 'function' || (skip !== undefined && typeof skip !== 'function'))
      throw new TypeError('Density needs a sample function and an optional conservative skip function');
    const domain=box({min,max});
    return Object.freeze({
      bounds: Object.freeze({ min: Object.freeze(min), max: Object.freeze(max) }),
      sample(x, y, z, time = 0, context) {
        if (!I.inside(domain,{x:+x,y:+y,z:+z})) return 0;
        const value = sample(x, y, z, time, context);
        if (!Number.isFinite(value) || value < 0) throw new RangeError('Density samples must be finite and nonnegative');
        return value;
      },
      skip
    });
  }

  function fromSdf({ bounds: extent, field, feather = .18, noise, breakup = .5, drift = [0, 0], windInfluence = 0, conservative = false } = {}) {
    const sdf = typeof field === 'function' ? field : field?.sdf?.bind(field) || field?.sd?.bind(field);
    if (typeof sdf !== 'function' || (noise !== undefined && typeof noise !== 'function') ||
        !Number.isFinite(feather) || feather < 0 || !Number.isFinite(breakup) || breakup < 0 || breakup > 1 ||
        !Array.isArray(drift) || drift.length !== 2 || !drift.every(Number.isFinite) || !Number.isFinite(windInfluence))
      throw new TypeError('Shape density needs an SDF, nonnegative feather and optional noise');
    return bounded({
      bounds: extent,
      sample(x, y, z, time, context) {
        const distance = sdf(x, y, z, time);
        if (!Number.isFinite(distance)) throw new RangeError('The shape SDF must return finite distances');
        if (distance >= 0) return 0;
        let variation=1;
        if(noise){
          const local=windInfluence&&context?.windOffset?.(x,y,z);
          const move=(n,i)=>numberValue(I.advect(n,drift[i],time,local?local[i]:(context?.wind?.[i]||0),windInfluence,!!local));
          variation=+noise(move(x,0),y,move(z,1),time);
        }
        return numberValue(I.density(distance,feather,breakup,variation));
      },
      skip: conservative ? (x, y, z, direction, time) => numberValue(I.safeStep(+sdf(x,y,z,time))) : undefined
    });
  }

  function sparse(field, { resolution = [48, 32, 48], brick = 4, time = 0, maxCells = 2e6 } = {}) {
    const { min, max } = volumeBounds(field?.bounds);
    if (typeof field?.sample !== 'function' || !Array.isArray(resolution) || resolution.length !== 3 ||
        !resolution.every(n => Number.isSafeInteger(n) && n > 0 && n <= 256) ||
        !Number.isSafeInteger(brick) || brick < 2 || brick > 16 || !Number.isFinite(time) ||
        !Number.isSafeInteger(maxCells) || maxCells < 1 || resolution.reduce((a, b) => a * b) > maxCells)
      throw new RangeError('Invalid sparse density resolution, brick size or cell budget');
    const grid=I.grid(box({min,max}),point(resolution),brick);
    const data=new Map(),allocated=new Set();
    for(let start=0;start<grid.n;start+=512){
      const sites=I.sites(grid,start,Math.min(512,grid.n-start));
      for(const [i,p] of sites.entries()){
        const value=field.sample(...xyz(p).map(numberValue),time);
        if(!value)continue;
        const {address,neighbors}=I.write(grid,start+i);
        if(!data.has(address.id))data.set(address.id,new Float32Array(grid.capacity));
        data.get(address.id)[address.slot]=value;
        for(const id of neighbors)allocated.add(id);
      }
    }
    const out=bounded({bounds:{min,max},
      sample(x,y,z){
        const taps=I.taps(grid,{x,y,z});
        const values=taps.map(({address:{id,slot}})=>data.get(id)?.[slot]||0);
        return numberValue(I.interpolate(taps,values));
      },
      skip(x,y,z,direction){
        const result=I.skip(grid,{x,y,z},point(direction));
        return allocated.has(result.id)?0:numberValue(result.distance);
      }
    });
    return Object.freeze({ ...out, bricks: data.size, resolution: resolution.slice(), brick });
  }

  const vector = (p,n) => Array.isArray(p) && p.length===n && Array.from(p).every(Number.isFinite);
  const positive = (n,name) => {
    if (!Number.isFinite(n) || n<=0) throw new RangeError(name+' must be positive');
    return n;
  };

  function fromPath({ path, points, radius=.6, aspect=1, feather=.24, ...appearance } = {}) {
    if (path!==undefined && points!==undefined) throw new TypeError('Density needs one path or point list');
    const line = points ?? path?.points;
    if (!Array.isArray(line)||line.length<2||line.length>8192||!Array.from(line).every(p=>vector(p,3)))
      throw new TypeError('Path density needs a route or 2–8192 finite XYZ points');
    const [start,end]=Array.isArray(radius)&&radius.length===2 ? radius : [radius,radius];
    positive(start,'Path start radius');
    positive(end,'Path end radius');
    positive(aspect,'Path vertical aspect');
    const route=I.path(line.map(point),start,end,aspect);
    if(!(route.total>0)||!Number.isFinite(route.total))
      throw new RangeError('Path density requires a finite nonzero route length');
    const field=fromSdf({...appearance,feather,bounds:unpack(route.bounds),conservative:false,
      field:(x,y,z)=>numberValue(I.pathDistance(route.segments,{x,y,z},aspect))});
    const segmentBounds=route.segments.map(({bounds})=>Object.freeze({
      min:Object.freeze(xyz(bounds.min)),max:Object.freeze(xyz(bounds.max))}));
    return Object.freeze({...field,segmentBounds:Object.freeze(segmentBounds)});
  }

  function terrainSampler(terrain, extent) {
    if (typeof terrain==='function') return terrain;
    if (typeof terrain?.heightAt==='function') return terrain.heightAt.bind(terrain);
    if (typeof terrain?.sample==='function') return terrain.sample.bind(terrain);
    const { resolution, values }=terrain??{};
    if (!vector(resolution,2) || !resolution.every(n=>Number.isInteger(n)&&n>=2&&n<=512) ||
        !(Array.isArray(values)||ArrayBuffer.isView(values)) ||
        values.length!==resolution[0]*resolution[1] || !Array.from(values).every(Number.isFinite))
      throw new TypeError('Terrain density needs a height sampler or a finite XZ height grid');
    const [width,rows]=resolution, copy=Float64Array.from(values);
    const xz=terrain.bounds??{ min:[extent.min[0],extent.min[2]], max:[extent.max[0],extent.max[2]] };
    if (!vector(xz?.min,2)||!vector(xz?.max,2)||xz.min.some((v,i)=>v>=xz.max[i]))
      throw new RangeError('Terrain height grid needs positive XZ bounds');
    const [x0,z0]=xz.min, [x1,z1]=xz.max;
    return (x,z) => {
      if (x<x0||x>x1||z<z0||z>z1) return null;
      return numberValue(I.terrain(x,z,x0,z0,x1,z1,width,rows,copy));
    };
  }

  function fromTerrain({ bounds, terrain, depth=1, ceiling, feather=.22, ...appearance } = {}) {
    const extent=volumeBounds(bounds);
    const height=terrainSampler(terrain,extent);
    positive(depth,'Terrain mist depth');
    if (ceiling!==undefined&&!Number.isFinite(ceiling)) throw new RangeError('Terrain mist ceiling must be finite');
    const domain=box(extent);
    return fromSdf({ ...appearance, feather, bounds:extent, conservative:false,
      field(x,y,z,time) {
        const sample=height(x,z,time);
        if (sample==null) return 0;
        const ground=typeof sample==='number' ? sample : sample.terrainHeight??sample.height??sample.elevation;
        if (!Number.isFinite(ground)) throw new RangeError('Terrain density needs finite heights');
        return numberValue(I.terrainDistance({x,y,z},domain,ground,depth,ceiling??Infinity));
      }
    });
  }

  function level(value) {
    if (!Number.isFinite(value) || value <= 0) throw new RangeError('Density threshold must be positive');
    return value;
  }

  function toMesh(field, { iso = .5, time = 0, resolution = .12, ...options } = {}) {
    level(iso);
    const extent = volumeBounds(field?.bounds);
    if (typeof field?.sample !== 'function' || !Number.isFinite(time) || !Number.isFinite(resolution) || resolution <= 0)
      throw new RangeError('Density meshing needs a field, time and positive pitch');
    const bounds=unpack(I.expand(box(extent),resolution));
    return polygonize(I,load,(x,y,z)=>numberValue(I.subtract(iso,+field.sample(x,y,z,time))),bounds,{...options,resolution});
  }

  function scatter(field, { minDensity = .15, time = 0, mask, radius = .18, ...options } = {}) {
    level(minDensity);
    if (typeof field?.sample !== 'function' || !Number.isFinite(time) || (mask !== undefined && typeof mask !== 'function'))
      throw new TypeError('Density scattering needs a field, time and optional mask function');
    const bounds = volumeBounds(field.bounds);
    const accept = p => I.above(+field.sample(...p,time),minDensity) && (!mask || mask(p));
    const center = xyz(I.center(box(bounds)));
    return load('KIT.procedural.sampling.poisson')({ reseed: 128, ...(accept(center) && { seeds: [center] }), ...options,
      bounds, radius, mask: accept });
  }

  return {bounded,fromSdf,fromPath,fromTerrain,sparse,toMesh,scatter};
}
