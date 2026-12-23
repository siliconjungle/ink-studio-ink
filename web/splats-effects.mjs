import {point} from './geometry-values.mjs';
import {installStamps} from './splats-stamps.mjs';
import {installEmitter} from './splats-emitter.mjs';
import {installLayers} from './splats-layers.mjs';

const vector = (value,n) => Array.isArray(value) && value.length===n && Array.from(value).every(Number.isFinite);
const xyz = p => point([+p[0],+p[1],+p[2]]);
const pair = ([u,v]) => ({u,v});
const tuple = ({u,v}) => [u,v];
const modes = ['smooth','step','linear'];

export function installEffects({ink,provide,load}) {
  const I = ink('splats_effects');
  installStamps({ink,provide,load},vector);
  installEmitter({ink,provide,load},I,vector);
  installLayers({ink,provide,load},I,vector,coordinates,queried,raster);
  const axesError = 'Projection axes need distinct, nonzero directions';
  function project({ type = 'plane', origin = [0, 0, 0], along = [1, 0, 0], across = [0, 0, 1],
    up = [0, 1, 0], points, radius = 1 } = {}) {
    if (!vector(origin, 3) || !vector(along, 3) || !vector(across, 3) || !vector(up, 3))
      throw new TypeError('Projections need finite XYZ axes and origin');
    if (type === 'ribbon') {
      if (!Array.isArray(points) || points.length < 2 || points.length > 64 ||
          !Array.from(points).every(point => vector(point, 3)))
        throw new TypeError('Ribbon projection needs 2–64 world-space points');
      const plan = I.ribbon(points.map(point),point(up));
      if (!plan.ok) throw new RangeError(axesError);
      return position => tuple(I.nearest(plan.segments,xyz(position)));
    }
    const basis = I.basis(point(along),point(across),point(up),type==='cylinder');
    if (!basis.ok) throw new RangeError(axesError);
    if (type==='plane') {
      if (!basis.usable) throw new RangeError('An axis mask needs a nonzero direction');
      return position => tuple(I.projected(basis,xyz(position),xyz(origin),0));
    }
    if (type==='cylinder') {
      if (!(Number.isFinite(radius) && radius > 0)) throw new RangeError('Cylinder projection needs a positive radius');
      if (!basis.usable) throw new RangeError(axesError);
      return position => tuple(I.projected(basis,xyz(position),xyz(origin),radius));
    }
    throw new RangeError('Unknown projection: '+type);
  }

  function raster(spec = {}) {
    const { width, height, frames, fps = 1, channels = 4, repeat = false, wrap = false } = spec;
    if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) || width < 1 || height < 1 ||
        ![3, 4].includes(channels) || !Array.isArray(frames) || !frames.length ||
        width * height * frames.length > 2 ** 20 || !Number.isFinite(fps) || fps <= 0 ||
        typeof repeat !== 'boolean' || typeof wrap !== 'boolean')
      throw new TypeError('Raster effects need bounded RGB or RGBA frames and a positive frame rate');
    const pixels = Array.from(frames, frame => {
      if (!(Array.isArray(frame) || ArrayBuffer.isView(frame)) || frame.length !== width * height * channels ||
          !Array.from(frame).every(n => Number.isInteger(n) && n >= 0 && n <= 255))
        throw new TypeError('Raster frames need one RGB or RGBA byte tuple per pixel');
      return Uint8Array.from(frame);
    });
    const image = {width,height,channels,fps,repeat,wrap,frames:pixels.length};
    return ({u,v},offset,scale,time,slot,result) => {
      const {frame,offset:q}=I.texel(image,{u,v},pair(offset),pair(scale),time);
      if (q<0) return 0;
      const data=pixels[frame];
      if(result){
        const [r,g,b,a]=ink('splats_layers').pixel(data[q],data[q+1],data[q+2],channels===4?data[q+3]:255);
        result.set([r,g,b]);
        return a;
      }
      return I.channel(slot,data[q],data[q+1],data[q+2],channels===4?data[q+3]:255);
    };
  }

  function coordinates({ projection = {}, space = 'rest', field }, channels, context) {
    if (space !== 'rest' && space !== 'world') throw new TypeError('Projection space must be rest or world');
    const source = Object.hasOwn(context?.fields || {}, field) ? context.fields[field] : undefined;
    if ((field !== undefined || channels.length) && (!source || typeof source.frame !== 'function' || !Array.isArray(source.channels)))
      throw new RangeError('Unknown projected field: ' + field);
    for (const name of channels)
      if (!source.channels.includes(name)) throw new RangeError('Unknown field channel: ' + name);
    const mapping = typeof projection === 'function' ? projection : project(projection);
    let frame, frameTime, revision;
    return sample => {
      const point = pointFor(sample, space);
      const uv = mapping(point, sample);
      if (!uv || !Number.isFinite(uv[0]) || !Number.isFinite(uv[1])) return null;
      const time = sample.time || 0;
      if (source && (frameTime !== time || revision !== source.revision)) {
        frame = source.frame(time);
        frameTime = time;
        revision = source.revision;
      }
      const [u, v] = uv;
      return { u, v, at: name => (source?.dimensions === 3 ?
        frame?.sample(name, ...point) : frame?.sample(name, u, v)) ?? 0 };
    };
  }

  function fieldMask(definition, context) {
    const { channel, range = [0, 1], invert = false } = definition;
    if (typeof channel !== 'string' || !vector(range, 2) || !(range[1] > range[0]))
      throw new TypeError('Field masks need a channel and increasing range');
    const lookup = coordinates(definition, [channel], context);
    return sample => {
      const loc = lookup(sample);
      const coverage = loc ? I.coverage(loc.at(channel), ...range, 0, !!invert) : Number(!!invert);
      return coverage;
    };
  }

  const pointFor = (sample, space) => space === 'world' ? sample.worldPosition ?? sample.position : sample.position;
  function queried(source, context) {
    const { field, path = [], args, fallback, space = 'world' } = source;
    if (typeof field !== 'string' || !field.trim() || !['rest', 'world'].includes(space) ||
        (fallback !== undefined && !Number.isFinite(fallback)))
      throw new TypeError('A query sample needs a field, valid space and optional finite fallback');
    if (!Array.isArray(path) || path.length > 64 || !Array.from(path).every(key =>
      typeof key === 'string' && key.length || Number.isSafeInteger(key) && key >= 0))
      throw new TypeError('Query paths need property names or array indices');
    if (args !== undefined && (!args || Object.getPrototypeOf(args) !== Object.prototype))
      throw new TypeError('Query arguments need a settings object');
    return sample => {
      const point = pointFor(sample, space);
      const result = point && context?.query?.probe(field, point, args);
      let value = result?.status === 'ok' ? result.value : undefined;
      for (const key of path) value = value != null && Object.hasOwn(value, key) ? value[key] : undefined;
      return Number.isFinite(value) ? value : fallback;
    };
  }

  function prepareMask(definition, context, { validateOnly = false } = {}) {
    if (definition === undefined || definition === false) return null;
    if (!definition || Object.getPrototypeOf(definition) !== Object.prototype)
      throw new TypeError('Expected spatial mask settings or false');
    const { type, range = [0, 1], invert = false, interpolation = 'smooth' } = definition;
    const space = definition.space ?? (type === 'query' ? 'world' : 'rest');
    if (!vector(range, 2) || !(range[1] > range[0]) || !Number.isFinite(range[1] - range[0]) ||
        typeof invert !== 'boolean' || !['linear', 'smooth', 'step'].includes(interpolation) ||
        !['world', 'rest'].includes(space))
      throw new RangeError('A mask needs increasing finite bounds, a space, interpolation and a boolean invert');
    let read;
    switch (type) {
      case 'axis': {
        const {direction,offset} = load('ContributionRules.axis')(definition);
        read = sample => {
          const point = pointFor(sample, space);
          return point && I.axis(xyz(point), xyz(direction), offset);
        };
        break;
      }
      case 'field': {
        const { channel, field } = definition;
        if (typeof channel !== 'string' || !channel || typeof field !== 'string' || !field)
          throw new TypeError('A projected field mask needs a field and channel');
        const lookup = coordinates({ ...definition, space }, [channel],
          validateOnly && !context?.fields?.[field] ? { fields: { [field]: { channels: [channel], frame: () => null } } } : context);
        read = sample => pointFor(sample, space) ? lookup(sample)?.at(channel) : undefined;
        break;
      }
      case 'query':
        read = queried({ ...definition, space }, context);
        break;
      case 'texture': {
        const { channel = 'alpha', scale = [1, 1], offset = [0, 0], raster: texture } = definition;
        const channels = ['red', 'green', 'blue', 'luminance', 'alpha'];
        if (!channels.includes(channel) || !vector(scale, 2) || scale.some(n => n <= 0) || !vector(offset, 2))
          throw new TypeError('A texture mask needs a channel, positive XY scale and finite offset');
        const lookup = coordinates({ projection: definition.projection, space }, [], context);
        const pixels = raster(texture), slot = channels.indexOf(channel);
        read = sample => {
          const loc = pointFor(sample, space) && lookup(sample);
          if (!loc) return undefined;
          return pixels(loc, offset, scale, sample.time ?? 0, slot);
        };
        break;
      }
      case 'indexed': {
        const spec = { origin:'top-left', ...definition.raster };
        const pixelStamps = load('KIT.pixelStamps');
        const { entries, at } = pixelStamps.prepare(spec), texel = pixelStamps.layout(spec);
        const lookup = coordinates({ projection:definition.projection, space },[],context);
        read = sample => {
          const loc = pointFor(sample,space) && lookup(sample);
          if (!loc) return undefined;
          const i = texel(loc.u,loc.v);
          const frame = entries[at(sample.time)];
          return i < 0 || frame.slots[i] === null ? 0 : I.channel(4,0,0,0,frame.alpha?.[i] ?? 255);
        };
        break;
      }
      default: throw new RangeError('Unknown spatial mask: ' + type);
    }
    return sample => {
      const value = read(sample);
      if (!Number.isFinite(value)) return 0;
      return I.coverage(value, ...range, modes.indexOf(interpolation), invert);
    };
  }

  provide('SplatEffects.vector',vector);
  provide('SplatEffects.fieldMask',fieldMask);
  for (const root of ['SplatEffects.','KIT.splatEffects.']) {
    provide(root+'project',project);
    provide(root+'prepareMask',prepareMask);
  }
}
