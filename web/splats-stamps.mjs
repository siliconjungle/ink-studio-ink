import {point} from './geometry-values.mjs';

const pair=([u,v])=>({u,v});
const uv=({u,v})=>[u,v];
const empty={w:0,h:0,data:[],sx:0,sy:0,u:0,v:0,radius:0};
export function installStamps({ink,provide,load},vector) {
  const I=ink('splats_stamps');
  function domain({width,height,cell=.1,origin=[0,0],mask}) {
    const spacing=typeof cell==='number'?[cell,cell]:cell;
    if(![width,height].every(x=>Number.isSafeInteger(x)&&x>=1&&x<=768)||width*height>220000||
        !vector(spacing,2)||!spacing.every(x=>number(x,1e-5,10000))||
        !vector(origin,2)||!origin.every(x=>number(x,-1e7,1e7))||
        (mask!==undefined&&typeof mask!=='function'))throw new Error('Motion grids need finite XZ dimensions and spacing');
    const geometry={width,height,ox:origin[0],oz:origin[1],dx:spacing[0],dz:spacing[1]};
    const bounds={min:origin.slice(),max:uv(I.maximum(geometry))};
    const size=width*height;
    const open=mask?I.centers(geometry).map(({u,v},i)=>Number(!!mask(u,v,i))):Array(size).fill(1);
    return {geometry,bounds,open,size};
  }
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const number = (value, lo, hi) => Number.isFinite(value) && value >= lo && value <= hi;
  const scalar = (lo, hi, label, value) => {
    if (!number(value, lo, hi)) throw new RangeError(label + ' is out of range');
    return value;
  };

  function field({ channels, stamps = [], strokes = [], ...grid } = {}) {
    if (!record(channels) || !Object.keys(channels).length || Object.keys(channels).length > 12)
      throw new TypeError('An effect field needs 1–12 named channels');
    const names = Object.keys(channels);
    const settings = names.map(name => {
      if (!record(channels[name])) throw new TypeError('Channel settings must be an object');
      const { decay = 0, combine = 'max' } = channels[name];
      if (!/^[\w-]+$/.test(name) || !['max', 'sum'].includes(combine))
        throw new TypeError('Channels need a name and max or sum blending');
      return { decay: scalar(0, 1000, 'Channel decay', decay), combine };
    });
    const {geometry, bounds, open, size} = domain(grid);
    const {width,height}=geometry;
    const events = [];
    const indices = new Map(names.map((name, i) => [name, i]));
    let revision = 0, previous;
    function prepare({ at, time = 0, radius = 0.1, values, lifetime = Infinity, shape = 'disk', source,
      speed = 0, width = radius, velocity = [0, 0], mask, size, direction = [1, 0] } = {}) {
      if (!vector(at, 2) || !vector(velocity, 2) || !record(values) || !Object.keys(values).length ||
          !['disk', 'ring', 'mask'].includes(shape) || source !== undefined &&
          !(typeof source === 'string' && source.length > 0 && source.length <= 256))
        throw new TypeError('A field stamp needs UV, velocity, a shape, channel values and an optional source ID');
      if (lifetime !== Infinity) scalar(1e-6, 1e6, 'Stamp lifetime', lifetime);
      scalar(-1e6, 1e6, 'Stamp time', time);
      scalar(1e-6, 1e5, 'Stamp radius', radius);
      scalar(1e-6, 1e5, 'Stamp width', width);
      scalar(0, 1e5, 'Stamp spread speed', speed);
      const writes = Object.entries(values).map(([name, amount]) => {
        const index = indices.get(name);
        if (index === undefined) throw new RangeError('Unknown field channel: ' + name);
        return {channel:index,value:scalar(-1e4, 1e4, 'Stamp amount', amount),
          decay:settings[index].decay,sum:settings[index].combine==='sum'};
      });
      let footprint=empty;
      if (shape === 'mask') {
        const { width: w, height: h, data } = mask ?? {};
        const length = vector(direction, 2) && Math.hypot(...direction);
        if (!Number.isInteger(w) || !Number.isInteger(h) || w < 1 || h < 1 || w > 32 || h > 32 ||
            !(Array.isArray(data) || ArrayBuffer.isView(data)) || data.length !== w*h ||
            !Array.from(data).every(value => number(value, 0, 1)) ||
            !vector(size, 2) || !size.every(value => number(value, 1e-5, 100)) ||
            !Number.isFinite(length) || length <= 1e-8 || speed !== 0)
          throw new RangeError('Mask stamps need a bounded scalar raster, positive UV size, direction and zero spread');
        footprint = I.mask(w,h,Array.from(data,Math.fround),...size,...direction);
        radius = footprint.radius;
      }
      return {source,stamp:{at:pair(at),time,radius,lifetime,ring:shape==='ring',speed,width,
        velocity:pair(velocity),writes,mask:footprint}};
    }
    function append(items) {
      if (events.length + items.length > 4096) throw new RangeError('Effect field exceeds its stamp budget');
      events.push(...items);
      revision++;
      previous = undefined;
    }
    function stamp(options) {
      append([prepare(options)]);
    }
    function stampMany(items) {
      if (!Array.isArray(items) || items.length + events.length > 4096)
        throw new RangeError('Effect field exceeds its stamp budget');
      if (items.length) append(Array.from(items, prepare));
    }
    function stroke({ keys, spacing = 0.05, ...options } = {}) {
      scalar(0.001, 1e5, 'Stroke time spacing', spacing);
      if (!Array.isArray(keys) || keys.length < 2 || keys.length > 1024 ||
          !Array.from(keys).every((key, i) => vector(key, 3) && (!i || key[0] > keys[i - 1][0])))
        throw new TypeError('Field stroke keys need increasing [time, u, v] rows');
      const pending = [];
      for (let i = 1; i < keys.length; i++) {
        const rows=I.stroke(point(keys[i-1]),point(keys[i]),spacing,pending.length+events.length);
        if(!rows.length)throw new RangeError('Effect stroke exceeds its stamp budget');
        for(const {x,y,z} of rows)pending.push(prepare({...options,time:x,at:[y,z]}));
      }
      const [time, u, v] = keys.at(-1);
      pending.push(prepare({ ...options, time, at: [u, v] }));
      append(pending);
    }
    if (!Array.isArray(stamps) || stamps.length > 4096 || !Array.isArray(strokes) || strokes.length > 4096)
      throw new TypeError('Effect fields need bounded stamp and stroke lists');
    stampMany(stamps);
    strokes.forEach(stroke);

    function frame(time) {
      scalar(-1e6,1e6,'Effect field time',time);
      if(previous?.time===time)return previous;
      const {active,work}=I.plan(geometry,events.map(e=>e.stamp),time);
      if(work>16000000)throw new RangeError('Effect frame exceeds its sampling budget');
      const sources=events.map(e=>e.source);
      const values=I.render(geometry,open,active,names.length);
      const buffers=names.map((_,i)=>values.slice(i*size,(i+1)*size));
      previous = Object.freeze({
        time, width, height, bounds,
        sample(name, u, v) {
          const index = indices.get(name);
          return index === undefined ? 0 : I.sample(geometry,open,buffers[index],u,v);
        },
        // A copy keeps the deterministic snapshot independent of host uploads.
        data(name) {
          const index = indices.get(name);
          return index === undefined ? undefined : Float32Array.from(buffers[index]);
        },
        traceCell(name, x, y) {
          const index = indices.get(name);
          if (index === undefined || !Number.isInteger(x) || !Number.isInteger(y) ||
              x < 0 || y < 0 || x >= width || y >= height)
            throw new RangeError('Field trace needs a named channel and a cell inside the field');
          const {cell,p,count,source}=I.trace(geometry,active,open,index,x,y);
          return {value:buffers[index][cell],uv:uv(p),contributors:count,source:sources[source-1]??null};
        }
      });
      return previous;
    }
    return Object.freeze({
      channels: Object.freeze(names), frame, stamp, stampMany, stroke,
      get revision() { return revision; },
      clear() {
        events.length = 0;
        revision++;
        previous = undefined;
      }
    });
  }

  function prepareField(value) {
    if (typeof value?.frame === 'function') return value;
    if (value?.type === 'deposition') {
      const { type, ...settings } = value;
      return load('KIT.deposition.create')(settings);
    }
    return field(value);
  }

  function context({ fields = {}, shaders = {}, query } = {}) {
    if (!record(fields) || !record(shaders) || Object.keys(fields).length > 24 ||
        !Object.values(shaders).every(shader => typeof shader === 'function') ||
        (query !== undefined && typeof query?.probe !== 'function'))
      throw new TypeError('Surface effects need named fields and shader functions');
    return {
      fields: Object.fromEntries(Object.entries(fields).map(([name, value]) =>
        [name, prepareField(value)])),
      shaders,
      ...(query && { query })
    };
  }

  provide('KIT.splatEffects.field',field);
  provide('KIT.splatEffects.context',context,{partial:true});
}
