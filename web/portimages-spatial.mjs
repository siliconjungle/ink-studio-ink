// Adapted from paq-coordinate-sampling. Each texture owns its mip readers.
// Sampling and downsampling share the same associated linear-light lanes.
import {numberValue} from './numeric-values.mjs';
import {makeMaps} from './portimages-maps.mjs';
export function makeSpatial({I,chunk,field,requireImage,valid:validImage,grayDescriptor,descriptor,wrap,storage,
  pack,integerMax,alphaAt,convertColor,dimensions,fields,ColorSpace,axis,edges}) {
  const TypedImageSpatialGeometry=makeMaps(I);
  const maxBytes = 192 * 1024 * 1024;
  const finite = Number.isFinite;
  const unit = I.unit;
  const optionsFor = {
    transform: ['units', 'matrix', 'rotation', 'scale', 'offset', 'pivot'],
    crop: ['units', 'rect'],
    symmetry: ['axis', 'side', 'pivot'],
    polar: ['mode', 'center', 'radius', 'rotation'],
    perspective: ['units', 'corners', 'clip']
  };

  function workingSamples(spec, data, channels) {
    const color = spec.intent === 'color';
    const working = color && !spec.colorSpace.endsWith('-linear') ? spec.colorSpace + '-linear' : spec.colorSpace;
    const convert = color && working !== spec.colorSpace;
    const readColor = convert && convertColor(spec, working), encodeColor = convert && ColorSpace.prepare(working,
      { space: spec.colorSpace, outOfRange: spec.domain === 'unit' ? 'clamp' : 'preserve' });
    const max = integerMax(spec.precision) || 1, alpha = spec.alpha !== 'none', count = alpha ? channels - 1 : channels;
    const rgb = new Float64Array(3), encoded = new Float64Array(3);

    function read(i, out, weight, raw=false) {
      const coverage = readColor ? readColor(data, i, rgb) : alpha ? I.decode(data[i+count],max) : 1;
      const gain = I.mul(weight,raw===true||spec.alpha==='premultiplied'&&!convert?1:coverage);
      for (let c = 0; c < count; c++) out[c]=I.accumulate(out[c],gain,readColor?rgb[c]:I.decode(data[i+c],max),1);
      if (alpha) out[count]=I.accumulate(out[count],weight,coverage,1);
    }

    function write(samples, i, output) {
      const coverage = alpha ? unit(samples[count]) : 1;
      if (alpha) output[i + count] = pack(coverage, spec, true, 'clamp');
      if (alpha && !output[i + count]) return;
      if (encodeColor) {
        const association = spec.alpha === 'premultiplied' ? coverage : 1;
        for (let c = 0; c < 3; c++) rgb[c] = I.decode(samples[c],coverage);
        encodeColor(rgb, encoded);
        for (let c = 0; c < 3; c++) {
          // The transfer function maps its unit endpoint to exactly one.
          output[i + c] = pack(I.mul(rgb[c]>=1?1:encoded[c],association), spec, false, 'clamp');
        }
      } else {
        const divisor = spec.alpha === 'straight' ? coverage : 1;
        for (let c = 0; c < count; c++) output[i + c] = pack(I.decode(samples[c],divisor), spec, false, 'clamp');
      }
    }

    return {read,write,straight:alpha&&(spec.alpha!=='premultiplied'||convert)};
  }

  function boxLevel(source, width, height, channels) {
    const data = new Float64Array(width * height * channels);
    const grid={width:source.width,height:source.height,outWidth:width,outHeight:height,channels,straight:!!source.straight};
    const stride=source.width*channels, batch=Math.max(1,Math.floor(chunk/stride));
    const lanes=new Float64Array(channels);
    for(let start=0;start<height;start+=batch){
      const count=Math.min(batch,height-start);
      const [first,end]=I.mipRows(start,count,grid);
      const input=source.data?.subarray(first*stride,end*stride)??new Float64Array((end-first)*stride);
      if(!source.data)for(let i=0;i<input.length;i+=channels){
        lanes.fill(0);
        source.accumulate(first*stride+i,lanes,1,true);
        input.set(lanes,i);
      }
      data.set(I.mipBatch(input,grid,start,count,first).map(numberValue),start*width*channels);
    }
    return { width, height, data, accumulate(i, out, weight) {
      for (let c = 0; c < channels; c++) out[c]=I.accumulate(out[c],weight,data[i+c],1);
    } };
  }

  const maxMip=grid=>I.topMip(grid.width,grid.height);
  const mipExtent=(grid,index)=>I.mipSize(grid.width,grid.height,index);
  const mipBytes = ({width,height},channels) => width * height * channels * Float64Array.BYTES_PER_ELEMENT;

  function mipChain(origin, channels, reserve) {
    const levels = [origin];
    return index => {
      for(const extent of I.mipSchedule(origin.width,origin.height,levels.length,index)){
        reserve?.(mipBytes(extent,channels));
        levels.push(boxLevel(levels.at(-1),extent.width,extent.height,channels));
      }
      return levels[index];
    };
  }

  function sampler({ width, height, accumulate }, channels, filter, ax, ay) {
    function tap(x, y, weight, out) {
      if (!(weight > 0)) return;
      const u = ax(x, width), v = ay(y, height);
      if (u >= 0 && v >= 0) accumulate((v * width + u) * channels, out, weight, x, y);
    }
    return (u,v,weight,out)=>{
      for(const q of I.textureFootprint(width,height,u,v,filter==='linear',weight))
        tap(q.x,q.y,q.w,out);
    };
  }

  function borders(border, fallback) {
    if (typeof border !== 'string' && !fields(border, ['u', 'v'])) throw new RangeError('Invalid image border policy');
    const { u = fallback.u, v = fallback.v } = typeof border === 'string' ? { u: border, v: border } : border;
    if (!edges.includes(u) || !edges.includes(v)) throw new RangeError('Unknown image border policy');
    return { u, v };
  }

  const createCache = () => ({ entries:new WeakMap(), bytes:0 });
  function entry(source, cache) {
    if (!source || typeof source !== 'object') return null;
    if (cache.entries.has(source)) return cache.entries.get(source);
    const spec = source.descriptor;
    const type = spec?.intent === 'color' ? 'colorImage' : grayDescriptor(spec) ? 'grayImage' : null;
    const value = type && validImage(source) ? { type } : null;
    cache.entries.set(source,value);
    return value;
  }

  function readersFor(source, type, cache) {
    const { raster:{width,height,data,channels:stride},descriptor:spec } = source;
    const color = type === 'colorImage', channels = color ? 4 : 1;
    const divisor = integerMax(spec.precision) || 1;
    const rgb = [0,0,0], readColor = color && convertColor(spec,'srgb-linear');
    const accumulate = color ? (i,out,weight,raw=false) => {
      const at = i / channels * stride;
      if (!alphaAt(data,at,spec)) return;
      const weightedAlpha = I.mul(readColor(data,at,rgb),weight);
      for (let c = 0; c < 3; c++) out[c]=I.accumulate(out[c],raw===true?1:weightedAlpha,rgb[c],1);
      out[3]=I.accumulate(out[3],1,weightedAlpha,1);
    } : (i,out,weight)=>{ out[0]=I.accumulate(out[0],weight,I.decode(data[i],divisor),1); };
    const level = mipChain({width,height,accumulate,straight:color},channels,bytes=>{
      if (cache.bytes + bytes > maxBytes) throw new RangeError('Function texture mips exceed the working memory budget');
      cache.bytes += bytes;
    });
    // Studio can share one cache between graph evaluation and direct calls.
    // Keep its reader ABI while retaining access to the decoded level buffers.
    const readers=new Map();
    const get=(index,filter,u,v)=>{
      const key=index+'/'+filter+'/'+u+'/'+v;
      if(!readers.has(key))readers.set(key,sampler(level(index),channels,filter,axis(u),axis(v)));
      return readers.get(key);
    };
    levelOf.set(get,level);
    return get;
  }
  const levelOf=new WeakMap();

  // Bring large UVs back into a range where a texel-scaled coordinate remains meaningful.
  function boundedCoordinate(n, mode) {
    return I.coordinate(n,edges.indexOf(mode));
  }

  function samplePoint(source, type, uv, options = {}, cache = createCache()) {
    const texture = entry(source,cache);
    if (texture?.type !== type) throw new TypeError('Expected a typed '+(type === 'colorImage' ? 'color' : 'grayscale')+' texture');
    if (!Array.isArray(uv) || uv.length !== 2 || !finite(uv[0]) || !finite(uv[1]))
      throw new TypeError('Function texture sampling needs two finite UV coordinates');
    if (!fields(options,['filter','wrapU','wrapV','mip','mipFilter']))
      throw new TypeError('Unknown function texture sampling option');
    const spec = source.descriptor;
    const { filter:requestedFilter='image',wrapU='image',wrapV='image',mip=0,mipFilter='linear' } = options;
    const filter = requestedFilter === 'image' ? spec.sampling : requestedFilter;
    if (!['nearest','linear'].includes(filter) || !finite(mip) || mip < 0 || !['nearest','linear'].includes(mipFilter))
      throw new RangeError('Invalid function texture filter or mip choice');
    const {u,v} = borders({u:wrapU === 'image' ? undefined : wrapU,v:wrapV === 'image' ? undefined : wrapV},spec.tiling);
    const color=type==='colorImage',channels=color?4:1;
    const grid=field({...source.raster,channels},{u,v});
    const levels=I.texturePlan(grid,uv[0],uv[1],mip,filter==='linear',mipFilter==='linear');
    texture.readers??=readersFor(source,type,cache);
    const samples=[],lanes=new Float64Array(4);
    const local=levelOf.get(texture.readers);
    if(!local){
      const sum=new Float64Array(channels);
      for(const step of levels)
        texture.readers(step.index,filter,u,v)(step.u,step.v,step.weight,sum);
      samples.push({x:sum[0],y:sum[1]??0,z:sum[2]??0,a:sum[3]??0,weight:1,raw:false});
    }else for(const {index,addresses} of levels){
      const level=local(index);
      for(const tap of addresses){
        lanes.fill(0);
        level.accumulate(tap.index,lanes,1,true);
        samples.push({x:lanes[0],y:lanes[1],z:lanes[2],a:lanes[3],weight:tap.weight,raw:index===0});
      }
    }
    const result=I.textureResult(samples,color,spec.domain==='unit').map(numberValue);
    return color?result:result[0];
  }

  const textureSampling = Object.freeze({
    createCache,
    valid:(type,source,cache)=>entry(source,cache)?.type === type,
    sampleColor:(source,uv,options,cache)=>samplePoint(source,'colorImage',uv,options,cache),
    sampleGray:(source,uv,options,cache)=>samplePoint(source,'grayImage',uv,options,cache)
  });

  function footprint(map, source, target, unwrapU) {
    const before = new Float64Array(2), after = new Float64Array(2);
    const dx = new Float64Array(2), dy = new Float64Array(2);
    function derivative(u, v, du, dv, center, result) {
      const a=map(u-du,v-dv,before,false),b=map(u+du,v+dv,after,false);
      const ax=a?I.stepUV(center[0]-before[0],source.width,unwrapU):0;
      const ay=a?I.stepUV(center[1]-before[1],source.height,false):0;
      const bx=b?I.stepUV(after[0]-center[0],source.width,unwrapU):0;
      const by=b?I.stepUV(after[1]-center[1],source.height,false):0;
      const takeBefore=I.longer(ax,ay,bx,by);
      result[0] = takeBefore ? ax : bx;
      result[1] = takeBefore ? ay : by;
    }
    return (u, v, center) => {
      derivative(u, v, 1 / target.width, 0, center, dx);
      derivative(u, v, 0, 1 / target.height, center, dy);
      return I.footprint(dx[0],dx[1],dy[0],dy[1]);
    };
  }

  // A registered material layer supplies its own sample decoder and coverage lane.
  function mappedSampler(image, lanes, { filter = image.descriptor.sampling, border = {} }, read) {
    if (!['nearest', 'linear'].includes(filter)) throw new RangeError('Invalid material layer filter');
    const { width, height, channels } = image.raster;
    const { u, v } = borders(border, image.descriptor.tiling);
    const reflected = (coordinate, size, mode) => mode==='mirror'?I.reflected(coordinate,size):1;
    const sample = sampler({ width, height, accumulate(i, out, weight, x, y) {
      read(i / lanes * channels, out, weight, reflected(x, width, u), reflected(y, height, v));
    } }, lanes, filter, axis(u), axis(v));
    return (uv, out) => {
      out.fill(0);
      sample(boundedCoordinate(uv[0], u), boundedCoordinate(uv[1], v), 1, out);
      return out;
    };
  }

  function resample(source, options, name, optionKeys, prepare, cropGeometry) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    if (!fields(options, ['width', 'height', 'border', 'filter', 'mip', 'mipBias', ...optionKeys]))
      throw new TypeError('Unknown image ' + name + ' option');
    const { channels, data: original } = grid;
    const crop = cropGeometry?.(grid, options);
    const span = crop ? crop.span : [1, 1];
    const { width = Math.max(1, Math.round(grid.width * span[0])),
      height = Math.max(1, Math.round(grid.height * span[1])),
      filter = spec.sampling, mip = 'none', mipBias = 0, border = {} } = options;
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || !dimensions({ width, height }))
      throw new RangeError('Image transform extent exceeds the raster budget');
    const [left, top] = crop ? crop.cropOrigin : [0, 0];
    const scale = [grid.width * span[0] / width, grid.height * span[1] / height];
    const pivot = grid.pivot && [I.cropPivot(grid.pivot[0],left,grid.width,scale[0]),I.cropPivot(grid.pivot[1],top,grid.height,scale[1])];
    if (scale.some(n => !(n > 0)) || pivot && !pivot.every(finite)) throw new RangeError('Image crop grid is degenerate');
    const pixelPitchMm = spec.pixelPitchMm?.map((pitch, index) => I.mul(pitch,scale[index]));
    const target = descriptor(grid, { ...spec, pixelPitchMm });
    const auto = mip === 'nearest' || mip === 'linear', fixed = finite(mip) && mip >= 0;
    if (!['nearest', 'linear'].includes(filter) || !auto && mip !== 'none' && !fixed ||
        !finite(mipBias) || Math.abs(mipBias) > 16 || !auto && mipBias !== 0)
      throw new RangeError('Invalid image filter or mip policy');
    const maxLevel = maxMip(grid);
    const requested = auto ? maxLevel : Math.min(maxLevel, fixed ? mip : 0);
    let bytes = width * height * channels * storage[spec.precision].BYTES_PER_ELEMENT;
    for (let i = 1; i <= Math.ceil(requested); i++) bytes += mipBytes(mipExtent(grid,i),channels);
    if (bytes > maxBytes) throw new RangeError('Image transform exceeds its working memory budget');
    const geometry = crop || prepare(grid, options, { width, height });
    const { maps = [geometry.map], angularU = false, combine = 'average' } = geometry;
    const { u, v } = borders(border, { ...spec.tiling, ...(angularU && { u: 'wrap' }) });
    const ax = axis(u), ay = axis(v);
    const lodAt = auto && maxLevel ? maps.map(map => footprint(map, grid, { width, height }, angularU)) : null;
    const { read, write, straight } = workingSamples(spec, original, channels);
    const level = mipChain({width:grid.width,height:grid.height,accumulate:read,straight},channels);
    const readers = [];
    function sampleLevel(index, uv, gain, out) {
      readers[index] ??= sampler(level(index), channels, filter, ax, ay);
      readers[index](uv[0], uv[1], gain, out);
    }

    const data = new storage[spec.precision](width * height * channels);
    const uv = new Float64Array(2), sum = new Float64Array(channels);
    function sample(s, t, path, i = -1) {
      if (!maps[path](s, t, uv)) {
        if (i < 0) sum.fill(0);
        return;
      }
      const lod=lodAt?I.lod(lodAt[path](s,t,uv),mipBias,maxLevel):requested;
      const base = mip === 'nearest' ? Math.round(lod) : Math.floor(lod);
      const mix = mip === 'nearest' ? 0 : lod - base;
      if (i >= 0 && filter === 'nearest' && base === 0 && !mix) {
        const sx = ax(Math.floor(uv[0] * grid.width), grid.width), sy = ay(Math.floor(uv[1] * grid.height), grid.height);
        if (sx >= 0 && sy >= 0) {
          const start = (sy * grid.width + sx) * channels;
          for (let c = 0; c < channels; c++) data[i + c] = original[start + c];
        }
      } else {
        sum.fill(0);
        sampleLevel(base, uv, 1 - mix, sum);
        if (mix) sampleLevel(base + 1, uv, mix, sum);
        if (i >= 0) write(sum, i, data);
      }
    }
    const multi = maps.length > 1, combined = new Float64Array(channels);
    const mode=combine==='min'?1:combine==='max'?2:0;
    const initial = combine === 'min' ? Infinity : combine === 'max' ? -Infinity : 0;
    const xs=I.centers(width),ys=I.centers(height);
    let offset=0;
    for(const t of ys)for(const s of xs){
      const i=offset;
      offset+=channels;
      if (!multi) sample(s, t, 0, i);
      else {
        combined.fill(initial);
        for (let path = 0; path < maps.length; path++) {
          sample(s, t, path);
          for (let c = 0; c < channels; c++) combined[c] = I.merge(combined[c],sum[c],maps.length,mode);
        }
        write(combined, i, data);
      }
    }
    return wrap({ width, height, channels, data, pivot }, target);
  }

  const spatial = Object.freeze(Object.fromEntries(Object.entries(optionsFor).map(([name, keys]) => [name, (source, options = {}) =>
    resample(source, options, name, keys, TypedImageSpatialGeometry[name],
      name === 'crop' ? TypedImageSpatialGeometry.crop : undefined)])));
  return { spatial, resample, sampler, borders, workingSamples, textureSampling, mappedSampler };
};
