import {polygonize} from './portscene-extraction.mjs';
import {sampledSDFTrace} from './geometry-sampled.mjs';
import {point as vec,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function fields(I,{KIT:K,load,AreaLights,CameraLens,SceneOptics},{A,color,integer,range,vector,pixels,fieldPlan}) {
  const P=K.procedural, V=K.V;
  // Keep native fields and their WeakMap-backed sampling, interval and tag plans.
  const {sdfSampler:sampler,sdfTags:tagSampler,sdfTagCatalog:tagCatalog,transformSDF,tagSDF:tag,
    combineSDF}=A;
  function rasterFrame({w,h,rgb,alpha}){
    const size=w*h,data=new Uint8Array(size*4);
    for(let base=0;base<size;base+=2048){
      const count=Math.min(2048,Math.ceil(size-base));
      const colors=new Uint8Array(count*3),coverage=new Uint8Array(count);
      for(let j=0;j<count;j++){
        const k=(base+j)*3;
        colors[j*3]=rgb[k];
        colors[j*3+1]=rgb[k+1];
        colors[j*3+2]=rgb[k+2];
        coverage[j]=alpha?.[base+j]??255;
      }
      const packed=I.packFrame(colors,coverage);
      data.set(packed.slice(0,data.length-base*4),base*4);
    }
    return {width:w,height:h,channels:4,data};
  }
  A.rasterFrame=rasterFrame;
  const extent=A.sdfExtent;
  const emptyTags={objectId:'',materialId:'',color:null};
  const sliceAxes={x:true,y:true,z:true};
  function repeat(source, { count = [2, 1, 1], spacing = [1.5, 1.5, 1.5], center = [0, 0, 0], idPrefix = '' } = {}) {
    if (!vector(count, 3) || !count.every(n => integer(n, 1, 32)) || I.countFor(I.countFor(count[0],count[1]),count[2]) > 256 ||
        !vector(spacing, 3) || !spacing.every(n => range(n, .0001, 1e4)) || !vector(center, 3))
      throw new RangeError('Signed field repeat needs positive spacing and 1–256 copies, up to 32 per axis');
    if (typeof idPrefix !== 'string' || idPrefix.trim() !== idPrefix || idPrefix.length > 92)
      throw new RangeError('Signed field repeat needs an ID prefix up to 92 characters without surrounding whitespace');
    // The public union service caps its argument list at 32. Larger groups
    // need the original private single-fold implementation for work accounting.
    if (I.countFor(I.countFor(count[0],count[1]),count[2])>32)
      return P.sceneGraph.repeatSDF(source,{count,spacing,center,idPrefix});
    const copies = [];
    for(const {ix,iy,iz,position} of I.repeats(...count,vec(spacing),vec(center))){
      const copy=transformSDF(source,{position:xyz(position)});
      copies.push(idPrefix?tag(copy,{objectId:idPrefix+'/'+ix+'/'+iy+'/'+iz}):copy);
    }
    return combineSDF(copies);
  }

  function symmetry(source, { axis = 'x', plane = 0 } = {}) {
    const i = ['x', 'y', 'z'].indexOf(axis);
    if (i === -1 || !Number.isFinite(plane)) throw new RangeError('Signed field symmetry needs an axis and a finite plane');
    const position = [0, 0, 0], scale = [1, 1, 1];
    position[i] = numberValue(I.reflection(plane));
    scale[i] = -1;
    return combineSDF([source, transformSDF(source, { position, scale })]);
  }

  function sdfMesh(source, { bounds: explicitBounds, time = 0, color: tint = '#b7bccb', ...options } = {}) {
    return polygonize(I,load,sampler(source,time),extent(source,explicitBounds),{...options,color:color(tint)});
  }

  function slices(source, { width = 32, height = 32, count = 20, axis = 'z', bounds: explicitBounds, time = 0,
    level = 0, color: tint = '#b7bccb' } = {}) {
    const size = pixels(width, height, 131072);
    if (!integer(count, 1, 256) || I.countFor(size,count) > 131072 || !Object.hasOwn(sliceAxes, axis) || !Number.isFinite(level))
      throw new RangeError('Invalid signed-field slice count, axis or level');
    const domain = extent(source, explicitBounds), sample = sampler(source, time);
    const grid=I.sliceGrid(vec(domain.min),vec(domain.max),width,height,count,String(axis));
    const center=xyz(grid.origin),pixelSize=[grid.step.x,grid.step.y],spacing=grid.step.z;
    const analytic=fieldPlan(source);
    const palette=analytic&&Array.from(analytic.slots,([id,tag])=>({id,rgb:vec(tag.color??[0,0,0])}));
    const base = color(tint), tags = tagSampler(source, time);
    const { objects, materials, objectIndex, materialIndex } = tagCatalog([source]);
    const objectId = [], materialId = [];
    const rgb8 = new Map();
    function pixel(rgb) {
      if (!rgb8.has(rgb)) rgb8.set(rgb, [...rgb.map(n => I.byte(n)), 255]);
      return rgb8.get(rgb);
    }
    const value = Array.from({ length: count }, (_, z) => {
      const data = new Uint8Array(size * 4), owners = new Uint16Array(size), paints = new Uint16Array(size);
      for(let start=0;start<size;start+=1024){
        const n=Math.min(1024,size-start);
        if(analytic){
          const batch=I.sliceBatch(analytic.plan,grid,start,n,z,level,palette,vec(base),objects,materials);
          if(!batch.valid)throw new RangeError('Signed distance sample must be finite');
          data.set(batch.data,start*4);
          owners.set(batch.owners,start);
          paints.set(batch.paints,start);
          continue;
        }
        // External fields can observe the exact order of distance and tag queries.
        for(const [i,site] of I.sliceSites(grid,start,n,z).entries()){
          const point=xyz(site);
          if(sample(...point)>level)continue;
          const surface=tags?.(...point)??emptyTags;
          data.set(pixel(surface.color??base),(start+i)*4);
          owners[start+i]=objectIndex.get(surface.objectId);
          paints[start+i]=materialIndex.get(surface.materialId);
        }
      }
      objectId.push({ width, height, data: owners, channels: 1 });
      materialId.push({ width, height, data: paints, channels: 1 });
      return { width, height, data, channels: 4 };
    });
    return { value, objectId, materialId, layout: { axis, pixelSize, spacing, center, objects, materials } };
  }


  const shadeByte=(level,pigment,steps)=>I.shade(level,pigment,steps);
  const rayPoint=(origin,direction,at)=>xyz(I.rayPoint(vec(origin),vec(direction),at));
  function sdfRender(source, { width = 128, height = 128, time = 0, camera, lights = [], bounds,
    color: tint = '#b88964', background = '#171e31', transparent = false, steps = 104, epsilon,
    stepScale = .76, shades = 8, shadows = true, raySolver = 'march' } = {}) {
    const size = pixels(width, height, 524288), domain = extent(source, bounds);
    const radius = V.dist(domain.min, domain.max) / 2;
    epsilon ??= I.epsilon(radius,width,height);
    if (!integer(steps, 4, 256) || !range(epsilon, 1e-9, radius * .25) || !range(stepScale, .001, 1) ||
        !integer(shades, 0, 256) || typeof transparent !== 'boolean' || typeof shadows !== 'boolean' ||
        !['march', 'intervals'].includes(raySolver) || size * steps > 36e6) throw new RangeError('Signed-field render exceeds its settings or work budget');
    const sample = sampler(source, time), target = V.lerp(domain.min, domain.max, .5);
    const perspective = A.camera({ target, dist: Math.max(.6, radius * 3.7), yaw: .42, pitch: .25, ...camera });
    const view = CameraLens.frame({ cam: perspective, radius }, { t: time }, width, height);
    const focal = I.focal(height,view.tangent,view.ortho ? view.dist : 1);
    const rays = CameraLens.rays(view.view, view.pose.eye, width, height, focal, view.ortho);
    const illumination = A.lightOptions(lights);
    const sun = illumination.liveSun ?? A.light('sun').settings;
    const locals = AreaLights.prepare(illumination.areaLights, { time });
    const shadeSteps = Math.max(0, shades - 1);
    const ambientShade = I.ambientBin(sun.ambient,shadeSteps);
    const saturated = shadeSteps ? ambientShade === shadeSteps : sun.ambient >= 1;
    const shadowCaster = shadows && !saturated;
    const sunCastsShadow = shadowCaster && sun.shadows && sun.intensity > 0;
    // With no other lights, both sun outcomes stay in the ambient bin
    // until the full sunlight reaches its upper rounding boundary.
    const sunShadowThreshold = locals.length === 0 && shadeSteps ? ambientShade + .5 : 0;
    // Broad bins can hide the whole range of several coloured lights.
    const boundLocals = shadowCaster && shadeSteps >= 1 && shadeSteps <= 3 && locals.some(light => light.shadows);
    const pending = boundLocals ? new Float64Array((locals.length + 1) * 8) : null;
    const white = [1, 1, 1];
    if (size * steps * (2 + locals.length) > 84e6) throw new RangeError('Signed-field lights exceed the ray work budget');
    const tags = tagSampler(source, time);
    const { objects, materials, objectIndex, materialIndex } = tagCatalog([source], 'signed-field');
    const base = color(tint), backdrop = color(background).map(n => I.byte(n));
    const rgb = new Uint8Array(size * 3), alpha = transparent ? new Uint8Array(size) : undefined;
    const coverage = new Float32Array(size), depth = new Float32Array(size).fill(Infinity);
    const normal = new Float32Array(size * 3), position = new Float32Array(size * 3);
    const objectId = new Uint32Array(size), materialId = new Uint32Array(size);

    const sampled = sampledSDFTrace(source) ?? P.geometry.sampledSDFTrace?.(source);
    const tiles = bounds === undefined && size >= 1024 ? sampled?.tileRanges(view,focal,width,height) : undefined;
    const intervalPlan = raySolver === 'intervals' ? P.geometry.csgIntervalTrace(source) : null;
    // A ray can visit two endpoints per leaf. Bound that extra traversal
    // separately from the legacy distance-query budget.
    const intervals = intervalPlan && size * (2 + locals.length) * 2 * intervalPlan.leaves ** 2 <= 84e6
      ? intervalPlan : null;
    const sunHint = sampled && sunCastsShadow && { cell: -1 };
    const localHints = sampled && shadowCaster && !boundLocals && locals.map(light => light.shadows && { cell: -1 });
    let queries = 0, hits = 0, sampledRays = 0, intervalRays = 0;
    function trace(origin, direction, start, end, anyHit, hint) {
      if (sampled && bounds === undefined) {
        sampledRays++;
        return sampled.trace(origin,direction,start,end,anyHit,hint);
      }
      const span = [start, end];
      for (let axis = 0; axis < 3; axis++) if (!SceneOptics.slab(span, origin[axis], direction[axis],
        domain.min[axis] - epsilon, domain.max[axis] + epsilon)) return Infinity;
      if (sampled) {
        sampledRays++;
        return sampled.trace(origin,direction,span[0],span[1],anyHit,hint);
      }
      if (intervals) {
        intervalRays++;
        return intervals.firstHit(origin, direction, span[0], span[1]);
      }
      let distance = span[0];
      for (let step = 0; step < steps && distance <= span[1]; step++) {
        const sd = sample(...rayPoint(origin,direction,distance));
        queries++;
        if (Math.abs(sd) <= epsilon) return distance;
        distance = numberValue(I.advance(distance,sd,epsilon,stepScale));
      }
      return Infinity;
    }

    function recordLight(at, heading, reach, cast, gain, rgb) {
      pending[at] = heading[0];
      pending[at + 1] = heading[1];
      pending[at + 2] = heading[2];
      pending[at + 3] = reach;
      pending[at + 4] = Number(cast);
      for (let i = 0; i < 3; i++) pending[at + 5 + i] = gain * rgb[i];
      return at + 8;
    }

    function resolveLights(end, origin, ink, lit) {
      const low = lit.slice(), high = lit.slice();
      for (let at = 0; at < end; at += 8) for (let i = 0; i < 3; i++) {
        const value = pending[at + 5 + i];
        if (!pending[at + 4]) low[i] += value;
        high[i] += value;
      }
      // Visibility only adds nonnegative light. Each bound adds it in the
      // same order as the renderer, including near shade transitions.
      if (low.every((level, i) =>
        shadeByte(level, ink[i], shadeSteps) === shadeByte(high[i], ink[i], shadeSteps))) return low;
      for (let at = 0; at < end; at += 8) {
        if (pending[at + 4] && trace(origin, [pending[at], pending[at + 1], pending[at + 2]], 0, pending[at + 3], true) < Infinity)
          continue;
        for (let i = 0; i < 3; i++) lit[i] += pending[at + 5 + i];
      }
      return lit;
    }

    for (let y = 0, p = 0; y < height; y++) for (let x = 0; x < width; x++, p++) {
      const tile = tiles ? (x>>3)+(y>>3)*tiles.cols : -1;
      if (tiles && !Number.isFinite(tiles.near[tile])) {
        if (!transparent) rgb.set(backdrop, p * 3);
        continue;
      }
      const { origin, direction, axial } = rays(x + .5, height - y - .5);
      const near = tiles ? Math.max(view.clipNear,tiles.near[tile]) : view.clipNear;
      const far = tiles ? Math.min(view.clipFar,tiles.far[tile]) : view.clipFar;
      const at = near <= far ? trace(origin, direction, near / axial, far / axial) : Infinity;
      if (!Number.isFinite(at)) {
        if (!transparent) rgb.set(backdrop, p * 3);
        continue;
      }
      const point = rayPoint(origin, direction, at), [u, v, w] = point;
      const n = V.norm(sampled ? sampled.differences(u,v,w,epsilon) : [sample(u + epsilon, v, w) - sample(u - epsilon, v, w),
        sample(u, v + epsilon, w) - sample(u, v - epsilon, w), sample(u, v, w + epsilon) - sample(u, v, w - epsilon)],
      V.mul(direction, -1));
      const originBias = rayPoint(point, n, epsilon * 5), sunDot = I.sunFacing(vec(n),vec(sun.direction));
      const direct = sun.intensity * sunDot, bright = sun.ambient + direct;
      let pendingEnd = 0, level = sun.ambient;
      if (boundLocals) {
        if (direct > 0) pendingEnd = recordLight(0, sun.direction, radius * 2.5, sunCastsShadow, direct, white);
      } else if (sunDot > 0 && (!sunCastsShadow || bright * shadeSteps >= sunShadowThreshold &&
          trace(originBias, sun.direction, 0, radius * 2.5, true, sunHint) === Infinity)) level = bright;
      let lit = [level, level, level];
      for (let index=0; index<locals.length; index++) {
        const light = locals[index];
        const delta = I.delta(vec(light.at),vec(point)), range = Math.hypot(delta.x,delta.y,delta.z);
        if (range < 1e-7 || range >= light.radius) continue;
        const {heading:h,facing,reach}=I.localLight(vec(n),delta,range,epsilon,
          light.shape==='line',vec(light.normal??[0,0,0]),!!light.twoSided);
        const heading=xyz(h);
        if (facing <= 0 || !boundLocals && shadowCaster && light.shadows &&
            trace(originBias, heading, 0, reach, true, localHints?.[index]) < Infinity) continue;
        const gain = I.gain(facing,range,light.radius,light.intensity);
        if (boundLocals) {
          if (gain > 0) pendingEnd = recordLight(pendingEnd, heading, reach, light.shadows, gain, light.rgb);
        } else for (let i = 0; i < 3; i++) lit[i] += gain * light.rgb[i];
      }
      const surface = tags?.(u, v, w), ink = surface?.color ?? base;
      if (pendingEnd) lit = resolveLights(pendingEnd, originBias, ink, lit);
      for (let i = 0; i < 3; i++) rgb[p * 3 + i] = shadeByte(lit[i], ink[i], shadeSteps);
      hits++;
      if (alpha) alpha[p] = 255;
      coverage[p] = 1;
      depth[p] = at * axial;
      position.set(point, p * 3);
      normal.set(n, p * 3);
      objectId[p] = objectIndex.get(surface?.objectId || 'signed-field');
      materialId[p] = materialIndex.get(surface?.materialId || 'signed-field');
    }
    const frame = { w: width, h: height, rgb, ...(alpha && { alpha }), passes: {
      w: width, h: height, coverage, depth, normal, position, objectPosition: position, objectId, materialId, objects, materials
    } };
    return { value: rasterFrame(frame), frame, report: { width, height, hits, queries, ...(sampled && { sampledRays }), ...(intervals && { intervalRays }),
      projection: view.ortho ? 'orthographic' : 'perspective', camera: P.conversions.fromCameraFrame(view, width, height) } };
  }


  Object.assign(A,{repeatSDF:repeat,symmetrySDF:symmetry,sdfMesh,sdfSlices:slices,renderSDF:sdfRender});
}
