// Host contracts adapted from paq-graph-images and pap-graph-types.
// Resolve the Ink color ports lazily so installer order is immaterial.
import {numberValue} from './numeric-values.mjs';
import {makeCorrections} from './portimages-corrections.mjs';
import {makeGenerators} from './portimages-generators.mjs';
import {makeTiles} from './portimages-tiles.mjs';
import {makeSplatter} from './portimages-splatter.mjs';
import {makeScatter} from './portimages-scatter.mjs';
import {makeRegions} from './portimages-regions.mjs';
import {makeMorphology} from './portimages-morphology.mjs';
import {makeNormals} from './portimages-normals.mjs';
import {makeLayers} from './portimages-layers.mjs';
import {makeSpatial} from './portimages-spatial.mjs';
import {makeWarps} from './portimages-warps.mjs';
import {makeTransfers} from './portimages-transfers.mjs';
import {makeTexture} from './portimages-texture.mjs';
import {makeHeight} from './portimages-height.mjs';
import {makeFilters} from './portimages-filters.mjs';

const path='KIT.procedural.graphImages.';
export function install({ink,provide,load}) {
  const chunk=16384;
  const slice=(data,start,count)=>Array.isArray(data)?data.slice(start,start+count):data.subarray(start,start+count);
  const raw=ink('portimages_core'),I=Object.create(raw);
  // The compiled ABI boxes nonfinite results, including empty distance fields.
  for(const key of ['distance','exterior','combine','composite','gain','straight','decode','mul',
    'accumulate','mix','relief','slope','detail','sharpen','magnitude','normalRead','stops','elevation','layerValue','layerColor'])
    Object.defineProperty(I,key,{value:(...args)=>numberValue(raw[key](...args))});
  const service=key=>(...args)=>load(key)(...args);
  const ColorSpace={prepare:service('ColorSpace.prepare'),convert:service('ColorSpace.convert'),
    toOKLab:service('ColorSpace.toOKLab')};
  const ColorCurves={color:service('ColorCurves.color'),scalar:service('ColorCurves.scalar'),rgba:service('ColorCurves.rgba')};
  const axis=mode=>{
    const code=edges.indexOf(mode);
    return (x,size)=>I.address(code,x,size);
  };
  const arithmetic=['add','subtract','multiply','divide','min','max','difference','power','greater','less','equal'];
  const modes=['copy','screen','overlay','hardLight','softLight','addSub','divide','exclusion'];
  const opcodes=(names,start=0)=>Object.fromEntries(names.map((name,i)=>[name,start+i]));
  const RasterChannelMath=opcodes(arithmetic);
  const RasterBlendModes={...opcodes(arithmetic.slice(0,7)),...opcodes(modes,11)};
  const format = 'ink-studio/graph-image';
  const version = 1;
  const record=value=>value!==null && typeof value==='object' && !Array.isArray(value) &&
    [Object.prototype,null].includes(Object.getPrototypeOf(value));
  function raster(value) {
    if(!Number.isSafeInteger(value?.width)||value.width<=0||!Number.isSafeInteger(value.height)||value.height<=0||
        !Number.isSafeInteger(value.width*value.height))return false;
    const {data,width,height}=value;
    if(!Array.isArray(data)&&!(ArrayBuffer.isView(data)&&typeof data.length==='number'))return false;
    const channels=count(value);
    if(typeof channels!=='number'||!I.rasterShape(width,height,channels,data.length))return false;
    if(data instanceof Uint8Array||data instanceof Uint8ClampedArray)return true;
    for(let i=0;i<data.length;i++)if(!Number.isFinite(data[i]))return false;
    return true;
  }
  const intents = ['color', 'height', 'normal', 'mask', 'data'];
  const storage = { unorm8: Uint8Array, unorm16: Uint16Array, float32: Float32Array, float64: Float64Array };
  const colors = ['srgb', 'srgb-linear', 'display-p3', 'display-p3-linear'];
  const edges = ['clamp', 'transparent', 'wrap', 'mirror'];
  const specKeys = ['intent', 'layout', 'precision', 'units', 'colorSpace', 'alpha', 'tiling', 'sampling', 'domain'];
  const optionalSpecKeys = [...specKeys, 'pixelPitchMm', 'materialSeed', 'normalSpace', 'normalOrientation'];
  const own = Object.hasOwn;
  const finite = Number.isFinite;
  const unit = value => typeof value === 'string' && value.trim() === value && value.length > 0 && value.length <= 64;
  const integerMax = precision => precision === 'unorm8' ? 255 : precision === 'unorm16' ? 65535 : 0;
  const fields = (value, keys) => record(value) && Object.keys(value).every(key => keys.includes(key));
  const dimensions = ({ width, height }) => I.extent(width,height);
  const validPivot = pivot => pivot === undefined || Array.isArray(pivot) && pivot.length === 2 &&
    finite(pivot[0]) && finite(pivot[1]);
  const count = source => source.channels ?? source.data.length / (source.width * source.height);
  const precisionOf = data => data instanceof Uint8ClampedArray ? 'unorm8' :
    Object.keys(storage).find(name => data instanceof storage[name]);

  function defaultLayout(intent, channels) {
    if (intent === 'normal') return channels === 4 ? 'xyza' : 'xyz';
    return ['r', 'rg', 'rgb', 'rgba'][channels - 1];
  }

  function descriptor(source, settings) {
    if (!fields(settings, optionalSpecKeys)) throw new TypeError('Invalid graph image descriptor');
    const { intent, layout = defaultLayout(intent, count(source)), precision = precisionOf(source.data) ?? 'float64',
      units = intent === 'height' ? undefined : 'unitless',
      colorSpace = intent === 'color' ? source.colorSpace ?? 'srgb' : 'none',
      alpha = intent === 'color' && layout === 'rgba' || intent === 'normal' && layout === 'xyza' ? 'straight' : 'none',
      sampling = 'nearest', tiling = {}, pixelPitchMm, materialSeed, normalSpace, normalOrientation } = settings;
    if (!intents.includes(intent) || typeof layout !== 'string' || layout.length !== count(source) ||
        !['r', 'rg', 'rgb', 'rgba', 'xyz', 'xyza'].includes(layout) || !own(storage, precision) || !unit(units) ||
        !['none', 'straight', 'premultiplied'].includes(alpha) || alpha !== 'none' && !layout.endsWith('a') ||
        !['nearest', 'linear'].includes(sampling) || !fields(tiling, ['u', 'v']))
      throw new TypeError('Invalid graph image intent, layout, precision, units, alpha or sampling');
    if (pixelPitchMm !== undefined && (!Array.isArray(pixelPitchMm) || pixelPitchMm.length !== 2 ||
        !finite(pixelPitchMm[0]) || pixelPitchMm[0] <= 0 || !finite(pixelPitchMm[1]) || pixelPitchMm[1] <= 0))
      throw new TypeError('Graph image pixel pitch needs two positive millimeter values');
    if (materialSeed !== undefined && !Number.isSafeInteger(materialSeed))
      throw new TypeError('Graph image material seed must be a safe integer');
    if (normalSpace !== undefined && (intent !== 'normal' || !['tangent', 'world'].includes(normalSpace)) ||
        normalOrientation !== undefined && (intent !== 'normal' || normalSpace === 'world' ||
          !['opengl', 'directx'].includes(normalOrientation)))
      throw new TypeError('Normal space and orientation must describe a tangent or world normal image');
    const { u = 'clamp', v = 'clamp' } = tiling;
    if (!edges.includes(u) || !edges.includes(v)) throw new TypeError('Invalid graph image tiling');
    const color = intent === 'color', linear = color && typeof colorSpace === 'string' && colorSpace.endsWith('-linear');
    if (color ? !colors.includes(colorSpace) || !['rgb', 'rgba'].includes(layout) ||
        (alpha === 'none') !== (layout === 'rgb') || units !== 'unitless' :
      colorSpace !== 'none' || intent === 'normal' && !['xyz', 'xyza'].includes(layout) ||
        ['mask', 'height'].includes(intent) && layout !== 'r')
      throw new TypeError('Graph image layout or color space does not match its intent');
    if (source.colorSpace !== undefined && source.colorSpace !== colorSpace)
      throw new TypeError('Graph image declaration cannot change an existing color space tag');
    if (intent === 'height' && integerMax(precision)) throw new TypeError('Height images need floating point precision');
    const domain = integerMax(precision) || intent === 'mask' || color && !linear ? 'unit' :
      intent === 'normal' ? 'signed-unit' : 'finite';
    if (settings.domain !== undefined && settings.domain !== domain)
      throw new TypeError('Graph image domain does not match its encoding');
    return Object.freeze({ intent, layout, precision, units, colorSpace, alpha, domain,
      tiling: Object.freeze({ u, v }), sampling,
      ...(pixelPitchMm !== undefined && { pixelPitchMm: Object.freeze(pixelPitchMm.slice()) }),
      ...(materialSeed !== undefined && { materialSeed }),
      ...(normalSpace !== undefined && { normalSpace }),
      ...(normalOrientation !== undefined && { normalOrientation }) });
  }

  function samples(data, spec, serialized = false) {
    const { precision, layout, alpha, domain } = spec;
    const max = integerMax(precision), width = layout.length;
    const actual = precisionOf(data);
    if (!Array.isArray(data) && actual !== precision) return false;
    if (max && actual && alpha !== 'premultiplied') return true;
    const contract={stride:width,alpha:alpha!=='none',premul:alpha==='premultiplied',color:spec.intent==='color',
      maximum:max,limited:domain==='unit',signed:domain==='signed-unit',single:precision==='float32',serialized};
    for(let i=0;i<data.length;i+=chunk*width){
      const batch=slice(data,i,chunk*width);
      if(!batch.every(finite)||!I.validRun(batch,contract))return false;
    }
    return true;
  }

  function wrap(source, spec) {
    const { width, height, data, pivot } = source;
    const value = Object.freeze({ width, height, channels: count(source), data,
      ...(pivot !== undefined && { pivot: Object.freeze(pivot.slice()) }) });
    return Object.freeze({ format, version, raster: value, descriptor: spec });
  }

  function valid(value, intent) {
    if (!fields(value, ['format', 'version', 'raster', 'descriptor']) || value.format !== format ||
        value.version !== version || !raster(value.raster) || !dimensions(value.raster) || !validPivot(value.raster.pivot) ||
        !fields(value.descriptor, optionalSpecKeys) || specKeys.some(key => !own(value.descriptor, key)) ||
        !fields(value.descriptor.tiling, ['u', 'v']) || Object.keys(value.descriptor.tiling).length !== 2 ||
        intent !== undefined && value.descriptor.intent !== intent) return false;
    try { return samples(value.raster.data, descriptor(value.raster, value.descriptor), true); }
    catch { return false; }
  }

  const grayDescriptor = spec => ['data','mask'].includes(spec?.intent) && spec.layout === 'r' && spec.units === 'unitless';
  const validGray = source => grayDescriptor(source?.descriptor) && valid(source);

  function declare(source, settings) {
    if (!raster(source) || !dimensions(source) || !validPivot(source.pivot))
      throw new TypeError('Graph image needs a bounded source raster and a valid pivot');
    const spec = descriptor(source, settings), { data } = source;
    if (!samples(data, spec)) throw new TypeError('Graph image samples do not match ' + spec.precision + ' ' + spec.domain);
    return wrap(Array.isArray(data) ? { ...source, data: storage[spec.precision].from(data) } : source, spec);
  }

  function requireImage(source, intent) {
    if (!valid(source, intent)) throw new TypeError('Expected a valid typed ' + (intent ? intent + ' ' : '') + 'image');
    return source;
  }

  function alphaAt(data, i, spec) {
    return spec.alpha === 'none' ? 1 : I.decode(data[i + spec.layout.length - 1],integerMax(spec.precision) || 1);
  }

  function convertColor(spec, target) {
    const convert = ColorSpace.prepare(spec.colorSpace, target), rgb = [0, 0, 0];
    const scale = integerMax(spec.precision) || 1;
    return (data, i, out) => {
      const a = alphaAt(data, i, spec);
      const gain = I.gain(scale,a,spec.alpha === 'premultiplied');
      for (let c = 0; c < 3; c++)
        rgb[c] = finite(gain) ? I.mul(data[i+c],gain) : I.straight(data[i+c],scale,a);
      convert(rgb, out);
      return a;
    };
  }

  const luminance = rgb => I.luminance(...rgb);

  function pack(value, spec, opacity, outOfRange) {
    if (!finite(value)) throw new RangeError('Image conversion needs finite samples');
    const low = !opacity && spec.domain === 'signed-unit' ? -1 : 0;
    if (opacity || spec.domain !== 'finite') {
      if (outOfRange === 'error' && (value < low || value > 1))
        throw new RangeError('Image sample ' + value + ' is outside [' + low + ', 1]');
      value = I.bounded(value,low,1);
    }
    const max = integerMax(spec.precision);
    if (max) return I.quantize(value,max);
    if (spec.precision === 'float32' && !finite(Math.fround(value)))
      throw new RangeError('Image sample exceeds float32 range');
    return value;
  }

  function uniform(value, width, height, settings) {
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || !dimensions({ width, height }))
      throw new RangeError('Uniform image extent exceeds the raster budget');
    const { layout } = literalShape(settings, 'image.uniform');
    const input = typeof value === 'number' ? [value] : value, channels = layout.length;
    if (!Array.isArray(input) || input.length !== channels || !Array.from(input).every(finite))
      throw new TypeError('Uniform ' + layout + ' image needs ' + channels + ' finite sample values');
    const spec = descriptor({ width: 1, height: 1, channels, data: input }, { ...settings, layout });
    const alpha = spec.alpha !== 'none', last = channels - 1;
    if (spec.alpha === 'premultiplied' && input.slice(0, last).some(n =>
      !I.validAssociation(n,input[last],spec.intent === 'color' && spec.domain === 'unit')))
      throw new RangeError('Uniform image samples do not match its premultiplied alpha');
    const pixel = storage[spec.precision].from(input, (n, c) => pack(n, spec, alpha && c === last, 'error'));
    if (!samples(pixel, spec)) throw new RangeError('Uniform image samples do not match its alpha encoding');
    const data = new storage[spec.precision](width * height * channels);
    const block=I.repeatPixel(pixel,Math.min(chunk,width*height));
    for(let i=0;i<data.length;i+=block.length)data.set(i+block.length<=data.length?block:block.slice(0,data.length-i),i);
    return wrap({ width, height, channels, data }, spec);
  }

  function convert(source, target, { outOfRange = 'error', dropAlpha = false, onClip } = {}) {
    const { raster: grid, descriptor: from } = requireImage(source);
    if (!fields(target, ['intent', 'layout', 'precision', 'colorSpace', 'alpha']) ||
        !['error', 'clamp'].includes(outOfRange) || typeof dropAlpha !== 'boolean')
      throw new TypeError('Invalid image conversion target or range policy');
    const { intent, layout } = literalShape(target, 'image.convert', from);
    const wasColor = from.intent === 'color', isColor = intent === 'color';
    const scalar = spec => ['data', 'mask'].includes(spec.intent) && spec.layout === 'r' && spec.units === 'unitless';
    const same = from.intent === intent && from.layout === layout;
    if (!same && !(wasColor && isColor) && !((wasColor || scalar(from)) && (isColor || scalar({ intent, layout, units: from.units }))))
      throw new TypeError('Image conversion needs compatible layouts and units. Use image.toHeight for relief.');
    const { width, height, data, pivot, channels } = grid, next = layout.length;
    const { tiling, sampling, pixelPitchMm, materialSeed, units, normalSpace, normalOrientation } = from;
    const keepAlpha = same || wasColor && isColor && layout === 'rgba' && from.alpha !== 'none';
    const { precision = from.precision, alpha = keepAlpha ? from.alpha : undefined,
      colorSpace = isColor ? wasColor ? from.colorSpace : 'srgb-linear' : 'none' } = target;
    const to = descriptor({ width, height, channels: next, data }, {
      intent, layout, precision, colorSpace, alpha, units, tiling, sampling, pixelPitchMm, materialSeed, normalSpace, normalOrientation
    });
    if (!wasColor && !isColor && from.alpha !== to.alpha)
      throw new TypeError('Non-color image conversion must keep its alpha convention');
    if (same && from.precision === to.precision && from.colorSpace === to.colorSpace && from.alpha === to.alpha)
      return source;
    if (intent === 'normal') return normals.reencode(source, precision, outOfRange);
    const output = new storage[to.precision](width * height * next);
    const divisor = integerMax(from.precision) || 1;
    const rgb = [0, 0, 0], hasAlpha = to.alpha !== 'none', last = next - 1;
    const reencode = same && from.colorSpace === to.colorSpace && from.alpha === to.alpha && from.domain === to.domain;
    const toSpace = isColor ? to.colorSpace : 'srgb-linear';
    const colorTarget = isColor && to.domain === 'unit' ? { space: toSpace, outOfRange } : toSpace;
    const decode = wasColor && !reencode && convertColor(from, colorTarget);
    const expand = !wasColor && isColor && ColorSpace.prepare('srgb-linear', colorTarget);
    const measureClip = onClip && outOfRange === 'clamp' && to.domain === 'unit';
    const unlimited = measureClip && isColor && !reencode && (wasColor ?
      convertColor(from, toSpace) : ColorSpace.prepare('srgb-linear', toSpace));
    const plan={stride:channels,count:next-Number(hasAlpha),divisor,sourceAlpha:from.alpha!=='none',
      sourceColor:wasColor,targetColor:isColor,colorTransform:!!(decode||expand),
      associated:to.alpha==='premultiplied',measure:!!measureClip};
    const point=([x,y,z])=>({x,y,z});
    // An observable clipping callback can inspect or mutate the next input
    // sample. Keep that path ordered, as well as fallible gamut conversions.
    const batch=measureClip||wasColor&&!hasAlpha&&!dropAlpha||plan.colorTransform&&outOfRange==='error'?1:chunk;
    let out=0;
    for(let start=0;start<data.length;start+=batch*channels){
      const input=slice(data,start,batch*channels),colors=[],raw=[];
      if(plan.colorTransform){
        for(let i=0;i<input.length;i+=channels){
          const alpha=decode?decode(input,i,rgb):1;
          if(unlimited&&alpha>0){
            const sample=[0,0,0];
            if(wasColor)unlimited(input,i,sample);
            else unlimited(sample.fill(I.decode(input[i],divisor)),sample);
            raw.push(point(sample));
          }
          if(expand)expand(rgb.fill(I.decode(input[i],divisor)),rgb);
          colors.push(point(rgb));
        }
      }
      for(const pixel of I.convertBatch(input,colors,raw,plan)){
        if(pixel.discard&&!hasAlpha&&!dropAlpha)
          throw new RangeError('Image conversion would discard coverage. Set dropAlpha to acknowledge it.');
        if(hasAlpha)output[out+last]=pack(pixel.a,to,true,outOfRange);
        if(pixel.clip)onClip(out/next,numberValue(pixel.low),numberValue(pixel.high));
        let values=pixel.values;
        if(pixel.clip&&!wasColor){
          const current=slice(data,start,channels);
          if(expand)expand(rgb.fill(I.decode(current[0],divisor)),rgb);
          values=I.convertBatch(current,[point(rgb)],[],plan)[0].values;
        }
        for(let c=0;c<values.length;c++)output[out+c]=pack(numberValue(values[c]),to,false,outOfRange);
        if(I.zeroCoverage(plan.associated,hasAlpha?output[out+last]:1))output.fill(0,out,out+last);
        out+=next;
      }
    }
    return wrap({ width, height, channels: next, data: output, pivot }, to);
  }

  function selectChannel(spec, key) {
    const index = key === 'alpha' ? spec.alpha === 'none' ? -1 : spec.layout.length - 1 :
      typeof key === 'number' ? key : typeof key === 'string' && key.length === 1 ? spec.layout.indexOf(key) : -1;
    if (!Number.isSafeInteger(index) || index < 0 || index >= spec.layout.length)
      throw new RangeError('Image layout ' + spec.layout + ' has no channel ' + key);
    return index;
  }

  function splitChannels(source, channels) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const { width, height, pivot, data, channels: stride } = grid;
    if (!record(channels) || !Object.keys(channels).length || Object.keys(channels).length > 4)
      throw new TypeError('Image split needs one to four named output selectors');
    return Object.fromEntries(Object.entries(channels).map(([name, selector]) => {
      const index = selectChannel(spec, selector);
      const coverage = spec.alpha !== 'none' && index === stride - 1;
      const intent = coverage || spec.intent === 'mask' ? 'mask' : spec.intent === 'height' ? 'height' : 'data';
      const plane=new storage[spec.precision](width*height);
      for(let start=0;start<plane.length;start+=chunk){
        const count=Math.min(chunk,plane.length-start);
        plane.set(I.route([{data:slice(data,start*stride,count*stride),stride,index,scale:1,value:0}],count),start);
      }
      return [name, declare({ width, height, pivot, channels: 1, data: plane },
        { ...spec, intent, layout: 'r', colorSpace: 'none', alpha: 'none', domain: undefined,
          units: coverage ? 'unitless' : spec.units, normalSpace: undefined, normalOrientation: undefined })];
    }));
  }

  function alignedGrid(a, b, allowMissing = false) {
    const pair = (left, right) => left === right || (left && right ?
      left[0] === right[0] && left[1] === right[1] : allowMissing);
    return a.raster.width === b.raster.width && a.raster.height === b.raster.height &&
      pair(a.raster.pivot, b.raster.pivot) && pair(a.descriptor.pixelPitchMm, b.descriptor.pixelPitchMm);
  }

  function alignedChannels(a, b) {
    return alignedGrid(a, b) &&
      a.descriptor.sampling === b.descriptor.sampling && a.descriptor.tiling.u === b.descriptor.tiling.u &&
      a.descriptor.tiling.v === b.descriptor.tiling.v;
  }

  function packChannels(sources, routes, target = { intent: 'data' }) {
    const names = record(sources) ? Object.keys(sources) : [];
    if (!names.length || names.length > 32 || !Array.isArray(routes) || routes.length < 1 || routes.length > 4)
      throw new TypeError('Image packing needs named input images and one to four routes');
    if (!fields(target, ['intent', 'layout', 'precision', 'units', 'colorSpace', 'alpha']) || !intents.includes(target.intent))
      throw new TypeError('Invalid image packing descriptor');
    const used = new Map();
    function input(name) {
      if (typeof name !== 'string' || !own(sources, name)) throw new RangeError('Unknown image packing source ' + name);
      if (!used.has(name)) used.set(name, requireImage(sources[name]));
      return used.get(name);
    }
    const assignments = Array.from(routes, route => {
      if (finite(route)) return { value: route };
      if (!fields(route, ['source', 'channel']) || !own(route, 'channel'))
        throw new TypeError('An image packing route needs a source and channel or a finite constant');
      const source = input(route.source), { raster, descriptor } = source;
      return { source, index: selectChannel(descriptor, route.channel), stride: raster.channels,
        scale: integerMax(descriptor.precision) || 1 };
    });
    const first = assignments.find(route => route.source)?.source ?? input(names[0]);
    if ([...used.values()].some(source => !alignedChannels(first, source)))
      throw new RangeError('Image packing sources must match extent, pivot, pitch, tiling and sampling');
    const { raster: grid, descriptor: base } = first;
    const { width, height, pivot } = grid, channels = assignments.length;
    const precisions = new Set([...used.values()].map(source => source.descriptor.precision));
    const units = new Set([...used.values()].map(source => source.descriptor.units));
    if (units.size > 1 && target.units === undefined)
      throw new TypeError('Image packing sources have different units. Set the intended output units explicitly.');
    const precision = precisions.size === 1 ? base.precision :
      [...precisions].every(integerMax) ? 'unorm16' : 'float64';
    const spec = descriptor({ width, height, channels, data: grid.data }, {
      precision, units: base.units, tiling: base.tiling, sampling: base.sampling,
      pixelPitchMm: base.pixelPitchMm, materialSeed: base.materialSeed, ...target
    });
    if (spec.intent === 'color') {
      const colorSources = assignments.slice(0, 3).filter(({ source, index }) =>
        source?.descriptor.intent === 'color' && index < 3);
      if (colorSources.some(({ source }) => source.descriptor.colorSpace !== spec.colorSpace ||
          (source.descriptor.alpha === 'premultiplied') !== (spec.alpha === 'premultiplied')))
        throw new TypeError('Color packing needs matching source color spaces and RGB association. Use image.convert before routing.');
    }
    const data = new storage[spec.precision](width * height * channels);
    for(let start=0;start<width*height;start+=chunk){
      const count=Math.min(chunk,width*height-start);
      const rows=assignments.map(({source,stride,index,scale,value})=>source?
        {data:slice(source.raster.data,start*stride,count*stride),stride,index,scale,value:0}:
        {data:[],stride:0,index:0,scale:1,value});
      const batch=I.route(rows,count);
      for(let i=0;i<batch.length;i++)data[start*channels+i]=pack(batch[i],spec,spec.alpha!=='none'&&i%channels===channels-1,'error');
    }
    if (!samples(data, spec)) throw new RangeError('Packed channels do not match the output alpha encoding');
    return wrap({ width, height, channels, data, pivot }, spec);
  }

  function shuffleChannels(source, routes, target) {
    if (!Array.isArray(routes)) throw new TypeError('Image shuffle needs a list of channel selectors or constants');
    const selections = Array.from(routes, route => {
      if (finite(route)) return route;
      if (typeof route === 'string') return { source: 'source', channel: route };
      if (fields(route, ['channel']) && own(route, 'channel')) return { source: 'source', channel: route.channel };
      throw new TypeError('An image shuffle route needs a channel selector or a finite constant');
    });
    return packChannels({ source }, selections, target);
  }

  function channelMath(a, b, operation, { precision = 'float64', outOfRange = 'error' } = {}) {
    const { raster: left, descriptor: spec } = requireImage(a);
    const right = finite(b) ? null : requireImage(b);
    if (!own(RasterChannelMath, operation) || !['error', 'clamp'].includes(outOfRange))
      throw new RangeError('Invalid image channel math operation or range policy');
    if (!['data', 'mask', 'height'].includes(spec.intent) || spec.alpha !== 'none' ||
        right && (!['data', 'mask', 'height'].includes(right.descriptor.intent) || right.descriptor.alpha !== 'none' ||
          !alignedChannels(a, right) || right.raster.channels !== 1 && right.descriptor.layout !== spec.layout))
      throw new TypeError('Image channel math needs aligned unassociated numeric channels. Split color or alpha first.');
    const { width, height, channels, pivot, data } = left;
    const output = descriptor(left, { ...spec, precision, domain: undefined });
    const out = new storage[output.precision](data.length);
    const opcode = RasterChannelMath[operation], leftScale = integerMax(spec.precision) || 1;
    const rightScale = right ? integerMax(right.descriptor.precision) || 1 : 1;
    const stride=right?.raster.channels;
    for(let start=0;start<width*height;start+=chunk){
      const count=Math.min(chunk,width*height-start);
      const batch=I.channelOp(slice(data,start*channels,count*channels),
        right?slice(right.raster.data,start*stride,count*stride):[],channels,count,right?0:b,opcode,leftScale,rightScale,stride===1);
      for(let i=0;i<batch.length;i++){
        const value=numberValue(batch[i]),index=start*channels+i;
        if(!finite(value))throw new RangeError('Image channel math returned a nonfinite sample at index '+index);
        out[index]=pack(value,output,false,outOfRange);
      }
    }
    return wrap({ width, height, channels, pivot, data: out }, output);
  }

  function blendCrop(crop, width, height) {
    if (!fields(crop, ['left', 'right', 'top', 'bottom'])) throw new TypeError('Invalid image blend crop');
    const { left = 0, right = 1, top = 0, bottom = 1 } = crop;
    if (![left, right, top, bottom].every(n => finite(n) && n >= 0 && n <= 1) || right < left || bottom < top)
      throw new RangeError('Image blend crop needs ordered edges from 0 to 1');
    return [I.cropEdge(left,width),I.cropEdge(right,width),I.cropEdge(top,height),I.cropEdge(bottom,height)];
  }

  function blendImage(background, foreground, {
    mode = 'copy', opacity = 1, mask = null, crop = {}, alpha = 'source', clamp = 'auto'
  } = {}) {
    const { raster: back, descriptor: base } = requireImage(background);
    const { raster: front, descriptor: paint } = requireImage(foreground);
    const { width, height, pivot } = back;
    const color = base.intent === 'color';
    const key = mode === 'switch' ? 'copy' : mode;
    if (!own(RasterBlendModes, key) || !finite(opacity) || opacity < 0 || opacity > 1 ||
        !['source', 'ignore', 'straight', 'premultiplied'].includes(alpha) ||
        !['auto', 'mode', 'output', 'none'].includes(clamp))
      throw new RangeError('Invalid image blend mode, opacity, alpha policy or clamp');
    if (front.width !== width || front.height !== height || base.intent !== paint.intent ||
        base.units !== paint.units || base.colorSpace !== paint.colorSpace || !color && (back.channels !== 1 || front.channels !== 1))
      throw new TypeError('Image blend needs aligned matching RGB(A) or scalar images with the same intent, units and color space');
    if ((alpha === 'straight' || alpha === 'premultiplied') &&
        [base.alpha, paint.alpha].some(encoding => encoding !== 'none' && encoding !== alpha))
      throw new TypeError('Image blend alpha policy requires ' + alpha + ' inputs. Use image.convert.');
    const coverage = mask === null ? null : requireImage(mask, 'mask');
    if (coverage && (coverage.raster.width !== width || coverage.raster.height !== height))
      throw new TypeError('Image blend opacity mask must match the image extent');
    const [left, right, top, bottom] = blendCrop(crop, width, height);
    const withAlpha = color && (base.alpha !== 'none' || paint.alpha !== 'none');
    const channels = withAlpha ? 4 : back.channels;
    const encoding = withAlpha ? alpha === 'premultiplied' || alpha === 'source' && base.alpha === 'premultiplied' ?
      'premultiplied' : 'straight' : 'none';
    const spec = descriptor({ width, height, channels, data: back.data }, {
      ...base, layout: withAlpha ? 'rgba' : base.layout, alpha: encoding
    });
    const output = new storage[spec.precision](width * height * channels);
    const blend = RasterBlendModes[key], ignoreAlpha = alpha === 'ignore';
    const clampMode = clamp === 'mode' || clamp === 'auto' && spec.domain === 'unit';
    const clampOutput = clamp === 'output';
    const packPolicy = clampMode || clampOutput ? 'clamp' : 'error';
    const gateScale = coverage ? (integerMax(coverage.descriptor.precision) || 1) : 1;
    const backScale = integerMax(base.precision) || 1, frontScale = integerMax(paint.precision) || 1;
    const colors = color ? 3 : 1;
    const copyBackground = channels === back.channels && encoding === base.alpha;
    const settings={op:blend,opacity,gateScale,ignore:ignoreAlpha,clampMode,clampOutput,limited:spec.domain==='unit',
      premul:encoding==='premultiplied',copy:copyBackground,maximum:integerMax(spec.precision),single:spec.precision==='float32',
      channels,colors,left,right,top,bottom};
    const row=(grid,descriptor,scale,y)=>({
      data:slice(grid.data,y*width*grid.channels,width*grid.channels),channels:grid.channels,scale,
      premul:descriptor.alpha==='premultiplied',alpha:descriptor.alpha!=='none'
    });
    for(let y=0;y<height;y++){
      const gate=coverage?slice(coverage.raster.data,y*width,width):[];
      const result=I.blendRow(row(back,base,backScale,y),row(front,paint,frontScale,y),gate,settings,width,y);
      if(result.failed)throw new RangeError('Image blend result '+numberValue(result.error)+' is outside [0, 1]');
      for(let i=0;i<result.samples.length;i++){
        const alphaLane=withAlpha&&i%channels===3;
        output[y*width*channels+i]=pack(numberValue(result.samples[i]),spec,alphaLane,alphaLane?'clamp':packPolicy);
      }
    }
    return wrap({ width, height, channels, data: output, pivot }, spec);
  }

  function toHeight(source, { scale, offset = 0, units = 'art-px', channel = 'luminance' } = {}) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const { data, width, height, channels, pivot } = grid;
    if (![scale, offset].every(finite) || !unit(units) ||
        !['luminance', 'r', 'g', 'b', 'alpha'].includes(channel))
      throw new TypeError('Height conversion needs finite scale and offset, units and a channel');
    const color = spec.intent === 'color';
    if (!color && (channels !== 1 || channel !== 'luminance'))
      throw new TypeError('Height conversion needs RGB(A) or one scalar channel');
    const convert = color && convertColor(spec, 'srgb-linear');
    const component = ['r', 'g', 'b'].indexOf(channel), rgb = [0, 0, 0];
    const out = new Float64Array(width * height), divisor = integerMax(spec.precision) || 1;
    for(let start=0;start<out.length;start+=chunk){
      const size=Math.min(chunk,out.length-start);
      const input=color?new Float64Array(size):slice(data,start,size);
      if(color)for(let p=0;p<size;p++){
        const a=convert(data,(start+p)*channels,rgb);
        input[p]=channel==='alpha'?a:component>=0?rgb[component]:luminance(rgb);
      }
      const row=I.reliefBatch(input,color?1:divisor,scale,offset);
      if(!row.every(finite))throw new RangeError('Height conversion produced a nonfinite sample');
      out.set(row,start);
    }
    return declare({ width, height, channels: 1, data: out, pivot },
      { intent: 'height', units, tiling: spec.tiling, sampling: spec.sampling,
        ...(spec.pixelPitchMm && { pixelPitchMm: spec.pixelPitchMm }),
        ...(spec.materialSeed !== undefined && { materialSeed: spec.materialSeed }) });
  }

  function displaySamples(source, bitDepth, outOfRange = 'clamp') {
    const { raster: grid, descriptor: spec } = requireImage(source, 'color');
    if (![8, 16].includes(bitDepth) || !['clamp', 'error'].includes(outOfRange))
      throw new TypeError('Display output needs 8 or 16 bits and clamp or error range handling');
    const { data, channels } = grid, maximum = 2 ** bitDepth - 1;
    const out = bitDepth === 8 ? new Uint8Array(data.length) : new Uint16Array(data.length), rgb = [0, 0, 0];
    const convert = convertColor(spec, { space: 'srgb', range: [0, maximum], outOfRange });
    for(let start=0;start<data.length;start+=chunk*channels){
      const input=new Float64Array(Math.min(chunk*channels,data.length-start));
      for(let i=0;i<input.length;i+=channels){
        const opacity=convert(data,start+i,rgb);
        input.set(rgb,i);
        if(channels===4)input[i+3]=opacity;
      }
      out.set(I.displayBatch(input,channels,maximum),start);
    }
    return { ...grid, data: out, colorSpace: 'srgb' };
  }

  const toDisplay = (source, outOfRange = 'clamp') => displaySamples(source, 8, outOfRange);

  function native(grid,spec) {
    return {grid:field(grid,spec.tiling),linear:spec.sampling==='linear',straight:spec.alpha==='straight',
      alpha:spec.alpha!=='none',maximum:integerMax(spec.precision),domain:['finite','unit','signed-unit'].indexOf(spec.domain)};
  }

  function resize(source, width, height) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || !dimensions({ width, height }))
      throw new RangeError('Image resize extent exceeds the raster budget');
    const {channels,pivot}=grid;
    const out=storage[spec.precision].from(I.resize(grid.data,native(grid,spec),width,height),numberValue);
    return declare({ width, height, channels, data: out, pivot: pivot && [I.pivot(pivot[0],width,grid.width), I.pivot(pivot[1],height,grid.height)] }, spec);
  }

  function toRaster(source) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    return { ...grid, ...(spec.intent === 'color' && { colorSpace: spec.colorSpace }) };
  }

  function inspect(source) {
    const { raster: { width, height }, descriptor: spec } = requireImage(source);
    return { extent: { width, height }, ...spec };
  }

  function literalShape(settings, name, source) {
    if (!record(settings) || !intents.includes(settings.intent))
      throw new TypeError(name + ' needs a literal descriptor with an image intent');
    const { intent, layout = source?.intent === intent ? source.layout :
      intent === 'color' ? 'rgb' : intent === 'normal' ? 'xyz' : 'r' } = settings;
    if (typeof layout !== 'string' || !['r', 'rg', 'rgb', 'rgba', 'xyz', 'xyza'].includes(layout))
      throw new TypeError(name + ' needs a valid image layout');
    return { intent, layout };
  }

  function literalDescriptor({ params, inputs }) {
    const binding = inputs?.descriptor ?? params?.descriptor;
    return own(binding ?? {}, 'value') ? binding.value : binding;
  }

  const typedOutput = intent => ({ value: ['color', 'height', 'normal'].includes(intent) ? intent + 'Image' : 'typedImage' });

  function specialize(node) {
    const settings = literalDescriptor(node);
    if (!record(settings) || !intents.includes(settings.intent))
      throw new TypeError('image.declare needs a literal descriptor with an image intent');
    const { intent } = settings;
    return {
      inputs: { source: intent === 'height' ? 'scalarRaster' : 'raster', descriptor: 'record' },
      outputs: typedOutput(intent),
      run({ source, descriptor }) { return { value: declare(source, descriptor) }; }
    };
  }

  function channelRouter(name) {
    const packing = name === 'image.pack';
    return {
      description: packing ? 'Pack selected typed image channels and numeric constants into one image.' :
        'Reorder, repeat or replace channels of one typed image.',
      specialize(node) {
        const descriptor = literalDescriptor(node) ?? { intent: 'data' };
        const { intent } = literalShape(descriptor, name);
        const source = packing ? { sources: 'record' } : { source: 'typedImage' };
        return {
          inputs: { ...source, routes: 'array', descriptor: { type: 'record', default: { intent: 'data' } } },
          outputs: typedOutput(intent),
          run({ sources, source, routes, descriptor }) {
            return { value: packing ? packChannels(sources, routes, descriptor) : shuffleChannels(source, routes, descriptor) };
          }
        };
      }
    };
  }

  const operations = Object.freeze({
    'image.declare': { description: 'Attach a verified image contract to a legacy raster using a literal descriptor.', specialize },
    'image.uniform': {
      description: 'Promote a scalar or a tuple to a typed constant image. UNORM inputs use normalized values, linear float color can be HDR.',
      specialize(node) {
        const { intent, layout } = literalShape(literalDescriptor(node), 'image.uniform');
        return { inputs: { value: layout === 'r' ? 'number' : layout.length === 3 ? 'vec3' : 'array<number>',
          width: 'pixelCount', height: 'pixelCount', descriptor: 'record' }, outputs: typedOutput(intent),
        run({ value, width, height, descriptor }) { return { value: uniform(value, width, height, descriptor) }; } };
      }
    },
    'image.convert': {
      description: 'Convert the channel layout, precision, color space or alpha convention of a typed image.',
      specialize(node) {
        const { intent } = literalShape(literalDescriptor(node), 'image.convert');
        return { inputs: { source: 'typedImage', descriptor: 'record', outOfRange: { type: 'string', default: 'error' },
          dropAlpha: { type: 'boolean', default: false } }, outputs: typedOutput(intent),
        run({ source, descriptor, ...options }, { materialDiagnostics = false } = {}) {
          const clips = materialDiagnostics && options.outOfRange === 'clamp' ? [] : null;
          const value = convert(source, descriptor, { ...options, ...(clips && { onClip: (p, min, max) => clips.push([p, min, max]) }) });
          return { value, ...(clips?.length && { materialClips: clips }) };
        } };
      }
    },
    'image.split': {
      description: 'Split explicitly selected native channels into named scalar images, including alpha coverage.',
      specialize({ params, inputs }) {
        const binding = inputs?.channels ?? params?.channels;
        const channels = own(binding ?? {}, 'value') ? binding.value : binding;
        const names = record(channels) ? Object.keys(channels) : [];
        if (!names.length || names.length > 4 || !Object.values(channels).every(key =>
          typeof key === 'string' && /^([rgbaxyz]|alpha)$/.test(key) || Number.isSafeInteger(key) && key >= 0 && key < 4))
          throw new TypeError('image.split needs literal channel selectors keyed by output name');
        return { inputs: { source: 'typedImage', channels: 'record' },
          outputs: Object.fromEntries(names.map(name => [name, 'typedImage'])),
          run({ source, channels }) { return splitChannels(source, channels); } };
      }
    },
    'image.pack': channelRouter('image.pack'),
    'image.shuffle': channelRouter('image.shuffle'),
  });
  const field=({width,height,channels},{u,v})=>({width,height,channels,u:edges.indexOf(u),v:edges.indexOf(v)});
  // The transfer tables depend only on the encoding, never on mutable
  // image storage. Build each on its first use after linking.
  const bytes=ink('portimages_bytes');
  let linearTable,nativeTable;
  const byteTable=linearize=>linearize?(linearTable??=bytes.byteTable(true)):(nativeTable??=bytes.byteTable(false));
  const shared={bytes,byteTable,load,P:ink('portimages_patterns'),I,chunk,slice,native,field,record,validGray,RasterBlendModes,valid,grayDescriptor,dimensions,requireImage,declare,descriptor,wrap,storage,pack,integerMax,convertColor,fields,
    axis,ColorSpace,precisionOf,raster,alignedGrid,edges,alphaAt,luminance,ColorCurves};
  const transfers=makeTransfers(shared);
  const {measure,morphology}=makeMorphology(shared);
  const corrections=makeCorrections(shared);
  const sampling=makeSpatial(shared);
  const regions=makeRegions(shared,measure,sampling);
  const normals=makeNormals(shared,sampling.borders),filters=makeFilters(shared);
  const advancedTexture=makeTexture(shared,sampling);
  const advancedHeight=makeHeight(shared,sampling,morphology,filters,normals);
  const {spatial,textureSampling}=sampling;
  const warps=makeWarps(shared,filters,sampling);
  const layerMaterials=makeLayers(shared,normals,sampling);
  const scatter=makeScatter(shared,sampling);
  const {noise,shape}=makeGenerators(shared,sampling);
  const {tileGenerator,tileSampler}=makeTiles(shared,sampling);
  const shapeSplatter=makeSplatter(shared,sampling,scatter);
  const api={shapeSplatter,tileGenerator,tileSampler,noise,shape,layerMaterials,valid,validGray,declare,uniform,convert,split:splitChannels,pack:packChannels,shuffle:shuffleChannels,
    channelMath,blend:blendImage,toHeight,displaySamples,toDisplay,resize,toRaster,inspect};
  // Remaining spatial map composition, warp drivers and procedural
  // generators still have JS orchestration or depend on hybrid services.
  const partialNames=new Set(['shapeSplatter','tileGenerator','tileSampler','noise','shape','regionLookup',
    ...Object.keys(spatial),...Object.keys(warps)]);
  const register=(key,fn)=>{
    const name=key.startsWith('operations.')?key.split('%2E')[1].split('.')[0]:key.split('.').at(-1);
    provide(path+key,fn,{partial:key.startsWith('scatterMappers.')||name.startsWith('scatter')||partialNames.has(name)});
  };
  for(const [key,fn] of Object.entries(api)) register(key,fn);
  for(const [key,op] of Object.entries(operations)) register('operations.'+key.replace('.','%2E')+'.specialize',op.specialize);
  for(const [name,fn] of Object.entries(textureSampling)) register('textureSampling.'+name,fn);
  for(const [name,fn] of Object.entries(transfers)) register('transfers.'+name,fn);
  for(const [key,fn] of Object.entries(regions)) register('regions.'+key,fn);
  for(const [key,fn] of Object.entries(scatter)) register('scatterMappers.'+key,fn);
  const scatterMapping=kind=>({source,base,textures,selection,options},{seed})=>scatter[kind](source,base,textures,selection,options,seed);
  const runs={
    shapeSplatter:({width,height,columns,rows,shapes,volumes,options,time,edits,...maps},{seed})=>
      shapeSplatter(width,height,columns,rows,shapes,volumes,maps,options,seed,time,edits),
    tileGenerator:({width,height,columns,rows,stamp,options},{seed})=>tileGenerator(width,height,columns,rows,stamp,options,seed),
    tileSampler:({width,height,columns,rows,stamps,options,controls,...maps},{seed})=>
      tileSampler(width,height,columns,rows,stamps,maps,options,controls,seed),
    scatterSurface:inputs=>({value:scatter.surface(inputs)}),
    scatterColor:scatterMapping('color'),
    scatterGrayscale:scatterMapping('grayscale'),
    scatterMask:({source,options},{seed})=>scatter.mask(source,options,seed),
    scatterInspect:({source,options})=>scatter.inspect(source,options),
    scatterEdit:({selection,options})=>({value:scatter.edit(selection,options)}),
    noise:({family,width,height,options,time},{seed})=>noise(family,width,height,options,seed,time),
    shape:({source,width,height,options})=>shape(source,width,height,options),
    floodRegions:({source,options},context)=>{
      const value=regions.floodRegions(source,options,context.seed);
      return {value,labels:value.labels,regions:value.regions};
    },
    regionMap:({source,kind,options})=>({value:regions.regionMap(source,kind,options)}),
    regionLookup:({regions:field,source,options})=>({value:regions.regionLookup(field,source,options)}),
    slopeBlur:({source,slope,options})=>({value:advancedTexture.slopeBlur(source,slope,options)}),
    scanCleanup:({source,options,mask,illumination})=>advancedTexture.scanCleanup(source,options,mask,illumination),
    transferPreset:({name})=>transfers.preset(name),
    gradient:({ramp,width,height,options})=>({value:transfers.gradient(ramp,width,height,options)}),
    gradientMap:({source,ramp,options})=>({value:transfers.gradientMap(source,ramp,options)}),
    gradientFromImage:({source,options})=>({value:transfers.gradientFromImage(source,options)}),
    heightFrequency:({source,options})=>advancedHeight.heightFrequency(source,options),
    edgeWear:({source,options,mask})=>advancedHeight.edgeWear(source,options,mask),
    distance:({source,options})=>morphology.distance(source,options),
    outline:({source,options})=>morphology.outline(source,options),
    edgeDetect:({source,options})=>morphology.edgeDetect(source,options),
    propagate:({source,nearest})=>({value:morphology.propagate(source,nearest)}),
    autoLevels:({source,options})=>corrections.autoLevels(source,options),
    curve:({source,curve,options})=>({value:corrections.curve(source,curve,options)}),
    colorSelect:({source,color,options})=>({value:corrections.colorSelect(source,color,options)}),
    colorReplace:({source,from,to,options})=>({value:corrections.colorReplace(source,from,to,options)}),
    channelMath:({a,b,operation,options})=>({value:channelMath(a,b,operation,options)}),
    blend:({background,foreground,...options})=>({value:blendImage(background,foreground,options)}),
    resize:({source,width,height})=>({value:resize(source,width,height)}),
    toHeight:({source,...options})=>({value:toHeight(source,options)}),
    toDisplay:({source,outOfRange})=>({value:toDisplay(source,outOfRange)}),
    toRaster:({source})=>({value:toRaster(source)}),
    inspect:({source})=>({value:inspect(source)}),
    variableBlur:({source,radiusMap,options})=>({value:filters.variableBlur(source,radiusMap,options)}),
    normalCombine:({base,detail,mask,options})=>({value:normals.normalCombine(base,detail,options,mask)}),
    normalSpace:({source,surface,tangent,handedness,options})=>({value:normals.normalSpace(source,options,surface,tangent,handedness)}),
    heightBlend:({base,layer,mask,options})=>normals.heightBlend(base,layer,options,mask)
  };
  for(const [name,fn] of Object.entries(warps)) {
    register('warps.'+name,fn);
    runs[name]=({source,map,direction,intensity,options})=>({value:name==='nonuniformWarp'
      ? fn(source,map,direction,options,intensity) : fn(source,map,options,intensity)});
  }
  for(const [group,methods] of Object.entries({filters,normals,corrections,morphology,spatial,advancedHeight,advancedTexture})) {
    for(const [key,fn] of Object.entries(methods)) {
      register(group+'.'+key,fn);
      if(!['reader','mixVectors','encode','reencode'].includes(key))
        runs[key]??=({source,options})=>({value:fn(source,options)});
    }
  }
  for(const [key,fn] of Object.entries(runs)) register('operations.image%2E'+key+'.run',fn);
}
