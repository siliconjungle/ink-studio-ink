// Mutable buffers and callbacks follow scene-optics.js and scene-exposure.js.
import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=v=>xyz(v).map(numberValue);

export function volumes(I,volumeLight){
  const dot=(a,b)=>numberValue(I.dot(point(a),point(b)));
  const sub=(a,b)=>unpack(I.delta(point(a),point(b)));
  function update(range,span){
    if(span.changed){
      range[0]=numberValue(span.lo);
      range[1]=numberValue(span.hi);
      // A typed range may round either endpoint on assignment.
      return range[1]>range[0];
    }
    return span.hit;
  }
  function slab(range,position,direction,low,high){
    return update(range,I.slab(range[0],range[1],position,direction,low,high));
  }
  function radial(range,a,b,c){
    return update(range,I.radial(range[0],range[1],a,b,c));
  }
  function interval(volume, from, dir, stop, start) {
    const range = [Math.max(start, volume.near), Math.min(stop, volume.far ?? stop)];
    if (range[1] <= range[0]) return null;
    const band=volume.depthBand;
    if (band && !slab(range,dot(from,band.axis),dot(dir,band.axis),band.low,band.high)) return null;
    switch (volume.type) {
      case 'fog':
        return slab(range, from[1], dir[1], volume.bottom ?? -Infinity, volume.top ?? Infinity) ? range : null;
      case 'box':
      case 'field':
        return [0, 1, 2].every(i => slab(range, from[i], dir[i], volume.min[i], volume.max[i])) ? range : null;
      case 'sphere': {
        const delta = sub(from, volume.at);
        return radial(range,...unpack(I.tube(point(delta),point(dir),0,0,volume.radius))) ? range : null;
      }
      case 'shaft': {
        const delta = sub(from, volume.from);
        const p = dot(delta, volume.axis),
          d = dot(dir, volume.axis);
        if (!slab(range, p, d, 0, volume.height)) return null;
        return radial(range,...unpack(I.tube(point(delta),point(dir),p,d,volume.radius)))
          ? range
          : null;
      }
    }
  }

  // A fragment changes the end of the view ray, never its intersection with a volume.
  function rayBounds(volumes, origin, direction, horizon, counters) {
    const ranges = [];
    let near = Infinity, far = -Infinity;
    if (counters) counters.boundsTests += volumes.length;
    for (const volume of volumes) {
      const range = interval(volume,origin,direction,horizon,0);
      if (!range) continue;
      ranges.push([range[0],range[1],volume]);
      near = Math.min(near,range[0]);
      far = Math.max(far,range[1]);
    }
    return { ranges, near, far };
  }

  // Integrate overlapping constant-density media in front-to-back depth order.
  function trace(volumes, origin, direction, stop, result = [0, 0, 0, 1], options) {
    const scale = options?.fogScale ?? 1, counters = options?.counters;
    if (counters) counters.traces++;
    if (scale === 0) {
      result[0] = result[1] = result[2] = 0;
      result[3] = 1;
      return result;
    }
    const hits = [], start = options?.start ?? 0, bounds = options?.rayBounds;
    if (bounds) {
      if (counters) counters.boundsCacheHits++;
      for (const [near,far,volume] of bounds.ranges) {
        const from = Math.max(start,near), to = Math.min(stop,far);
        if (to > from) hits.push([from,volume,1],[to,volume,-1]);
      }
    } else {
      if (counters) counters.boundsTests += volumes.length;
      for (const volume of volumes) {
        const range = interval(volume,origin,direction,stop,start);
        if (range) hits.push([range[0],volume,1],[range[1],volume,-1]);
      }
    }
    if (!hits.length) {
      result[0] = result[1] = result[2] = 0;
      result[3] = 1;
      return result;
    }
    hits.sort((a, b) => a[0] - b[0]);
    if (options?.cloudShadow || options?.flash || options?.exposure?.fog || options?.cutouts?.fog || hits.some(([, volume]) =>
      volume.type === 'field' || volume.densityField || volume.depthBand?.sample || volume.paletteField ||
      (volume.lit && options?.media)))
      return volumeLight.integrate(hits, origin, direction, stop, result, options);
    result[0] = result[1] = result[2] = 0;
    result[3] = 1;
    if(Array.isArray(result)||result instanceof Float32Array||result instanceof Float64Array){
      const only=!!options?.extinctionOnly;
      const events=hits.map(([t,v,sign])=>({t,density:v.density,sign,rgb:only?{x:0,y:0,z:0}:point(v.rgb)}));
      const value=I.analytic(events,scale,only,result instanceof Float32Array);
      if(counters&&value.count)counters.analyticSegments+=value.count;
      [result[0],result[1],result[2]]=unpack(value.color);
      result[3]=numberValue(value.trans);
      return result;
    }
    // Unusual output buffers can coerce each assignment differently.
    const rgb = [0, 0, 0];
    let density = 0,
      last = 0;
    for (const [t, volume, sign] of hits) {
      if (density > 1e-10 && t > last) {
        if (counters) counters.analyticSegments++;
        const alpha = numberValue(I.opacity(density,t,last,scale));
        if (!options?.extinctionOnly) for (let i = 0; i < 3; i++) result[i] = numberValue(I.radiance(result[i],result[3],alpha,rgb[i],density));
        result[3] = numberValue(I.transmit(result[3],alpha));
      }
      density = I.product(density,volume.density,sign);
      if (!options?.extinctionOnly) for (let i = 0; i < 3; i++) rgb[i] = I.medium(rgb[i],volume.rgb[i],volume.density,sign);
      last = t;
    }
    return result;
  }

  return {slab,rayBounds,trace};
}

export function exposure(I,optics){
  const brand = Symbol.for('ink-studio.scene-exposure');
  const channelDefaults = { rain:0, fog:.12, light:.25, wind:.08 };
  const number = (value, low, high, name) => {
    if (!Number.isFinite(value) || value < low || value > high) throw new RangeError(name + ' is out of range');
    return value;
  };
  const box = (zone, origin, direction, start, end, inset = 0) => {
    const range = [start, end];
    for (let axis = 0; axis < 3; axis++) {
      const low = zone.min[axis] + inset, high = zone.max[axis] - inset;
      if (!(low < high)) return null;
      if (Math.abs(direction[axis]) < 1e-10) {
        if (origin[axis] < low || origin[axis] > high) return null;
      } else if (!optics.slab(range, origin[axis], direction[axis], low, high)) return null;
    }
    return range;
  };

  function compile(value) {
    if (value?.[brand]) return value;
    if (!Array.isArray(value?.zones)) throw new TypeError('Scene exposure needs a zones array');
    const zones = Array.from(value.zones, (zone,index) => {
      const { min, max, fade = 1 } = zone ?? {};
      if (![min,max].every(p => Array.isArray(p) && p.length === 3 && Array.from(p).every(Number.isFinite)) ||
          min.some((n,i) => n >= max[i] || !Number.isFinite(max[i] - n)))
        throw new RangeError('Exposure zones need finite XYZ bounds with positive extent');
      number(fade, 0, Infinity, 'Exposure fade');
      return { index, id:typeof zone.id === 'string' ? zone.id : null, min:min.slice(), max:max.slice(), fade, ...Object.fromEntries(Object.entries(channelDefaults)
        .map(([key, fallback]) => [key, number(zone[key] ?? fallback, 0, 1, 'Exposure ' + key)])) };
    });
    const channels = {};
    function zoneGain(zone,key,x,y,z) {
      const {min,max,fade} = zone;
      const gain=numberValue(I.gain({x,y,z},point(min),point(max),key==='rain'?0:fade,zone[key]));
      return gain<0?null:gain;
    }
    const get = (key, candidates) => (x,y,z) => {
      let gain = 1;
      for (const zone of candidates) gain = Math.min(gain,zoneGain(zone,key,x,y,z) ?? 1);
      return gain;
    };
    const fogZones = zones.filter(zone => zone.fog < 1), dryZones = zones.filter(zone => zone.rain === 0);
    for (const key of Object.keys(channelDefaults)) {
      const candidates = key === 'fog' ? fogZones : zones.filter(zone => zone[key] < 1);
      if (candidates.length) channels[key] = get(key, candidates);
    }
    const rainBlocked = dryZones.length ? (from, to) => {
      const direction = unpack(I.delta(point(to),point(from)));
      return dryZones.some(zone => box(zone, from, direction, 0, 1));
    } : null;

    function fogDistance(origin, direction, start, end) {
      if (end <= start) return 0;
      const cuts = [];
      for (const zone of fogZones) {
        const outer = box(zone, origin, direction, start, end);
        if (!outer) continue;
        cuts.push(...outer);
        if (zone.fade) {
          const core = box(zone, origin, direction, outer[0], outer[1], zone.fade);
          if (core) cuts.push(...core);
        }
      }
      if (!cuts.length) return end-start;
      cuts.push(start, end);
      cuts.sort((a,b) => a-b);
      let distance = 0;
      for (let i = 1; i < cuts.length; i++) {
        const lo = cuts[i-1], length = cuts[i] - lo;
        if (!length) continue;
        // Sample within each boundary span, including narrow sheltered cores.
        for (let j = 0; j < 4; j++) {
          const at=unpack(I.sample(point(origin),point(direction),lo,length,j));
          distance += length/4 * channels.fog(...at);
        }
      }
      return distance;
    }

    function sample(x,y,z) {
      return Object.fromEntries(Object.keys(channelDefaults).map(key => [key, channels[key]?.(x,y,z) ?? 1]));
    }
    function inspect(x,y,z) {
      const local = zones.flatMap(zone => {
        const gains = Object.fromEntries(Object.keys(channelDefaults).map(key=>[key,zoneGain(zone,key,x,y,z)]));
        return gains.rain === null ? [] : [{index:zone.index,id:zone.id,min:zone.min.slice(),max:zone.max.slice(),fade:zone.fade,gains}];
      });
      return { gains:sample(x,y,z),zones:local };
    }
    return Object.freeze({ [brand]:true, ...channels, sample, inspect, rainBlocked,
      fogDistance: channels.fog ? fogDistance : null });
  }

  function settings(authored, override) {
    const source = override === true ? authored : override ?? authored;
    return !source ? null : compile(source);
  }

  return {compile,settings};
}
