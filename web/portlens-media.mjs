// Studio ripple-field, scene-optics and volume-light host objects and callbacks.
import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=v=>xyz(v).map(numberValue);
export function media(I,opticalMaterials,areas,shared={}){
  const dot=(a,b)=>numberValue(I.dot(p(a),p(b)));
  function checkedDensity(value){
    if(typeof value!=='number'||!I.density(value))throw new RangeError('Volume density must be nonnegative');
    return value;
  }
  const point = (value, name) => {
    if (!Array.isArray(value) || value.length !== 3 || !value.every(Number.isFinite))
      throw new TypeError(name + ' must be a finite XYZ vector');
    return value.slice();
  };
  function unit(value, name) {
    const v = point(value, name),
      size = numberValue(I.magnitude(p(v)));
    if (!(size > 1e-9)) throw new RangeError(name + ' must be nonzero');
    return unpack(I.divide(p(v),size));
  }
  const positive = (n, name) => {
    if (!(Number.isFinite(n) && n > 0)) throw new RangeError(name + ' must be positive');
    return n;
  };
  const nonnegative = (n, name) => {
    if (!(Number.isFinite(n) && n >= 0)) throw new RangeError(name + ' must be nonnegative');
    return n;
  };

  const cardinal = { x: [1, 0, 0], y: [0, 1, 0], z: [0, 0, 1] };
  const axisVector = (v, fallback) => (typeof v === 'string' && Object.hasOwn(cardinal, v) ? cardinal[v] : (v ?? fallback));
  function dropOf({ at, start = 0, repeat, strength = 1 }) {
    if (!Number.isFinite(start) || !Number.isFinite(strength))
      throw new TypeError('Ripple start and strength must be finite');
    if (repeat !== undefined) positive(repeat, 'Ripple repeat');
    return { at: point(at, 'Ripple source'), start, repeat, strength };
  }

  function wavefront(drop, time, speed) {
    return numberValue(I.wave(time,drop.start??0,speed,drop.repeat||0));
  }

  function ringSampler(drops, { along, across, amplitude, scale, speed, width, damping }) {
    return function sample(position, time = 0, footprint = 0, out = [0, 0, 0]) {
      const amp = numberValue(I.amplitude(amplitude,footprint,scale));
      let dx = 0,
        dz = 0;
      if (amp) {
        const x = dot(position, along), y = dot(position, across);
        for (const drop of drops()) {
          const front = wavefront(drop, time, speed);
          if (front < 0) continue;
          const u = x - dot(drop.at, along), v = y - dot(drop.at, across);
          const k = numberValue(I.ring(u,v,front,scale,width,damping)) * (drop.strength ?? 1);
          dx += u * k;
          dz += v * k;
        }
      }
      [out[0],out[1],out[2]]=unpack(I.gradient(p(along),p(across),dx,dz,amp));
      return out;
    };
  }
  function field({
    axis,
    cross,
    amplitude = 0.3,
    scale = 0.3,
    speed = 1,
    width = scale * 2.5,
    damping = 0.3,
    drops = [],
    capacity = 64
  } = {}) {
    const along = unit(axisVector(axis, cardinal.x), 'Ripple axis');
    const across = unit(axisVector(cross, cardinal.z), 'Ripple cross axis');
    if (Math.abs(dot(along, across)) > 1e-5) throw new RangeError('Ripple axes must be perpendicular');
    nonnegative(amplitude, 'Ripple amplitude');
    nonnegative(damping, 'Ripple damping');
    positive(scale, 'Ripple wavelength');
    positive(speed, 'Ripple speed');
    positive(width, 'Ripple packet width');
    if (!Number.isInteger(capacity) || capacity < 1 || capacity > 64) throw new RangeError('Ripple capacity must be 1–64');
    if (!Array.isArray(drops) || drops.length > capacity) throw new TypeError('Ripple drops exceed the field capacity');
    const active = new Map();
    let serial = 0;
    function add(drop) {
      if (active.size >= capacity) throw new RangeError('A ripple field can have up to ' + capacity + ' sources');
      const id = ++serial;
      active.set(id, dropOf(drop));
      return id;
    }
    drops.forEach(add);
    const sample = ringSampler(() => active.values(), { along, across, amplitude, scale, speed, width, damping });
    function prune(time, reach) {
      if (!Number.isFinite(time)) throw new TypeError('Ripple time must be finite');
      nonnegative(reach, 'Ripple reach');
      let removed = 0;
      for (const [id, drop] of active) {
        if (!drop.repeat && I.expired(time,drop.start,speed,reach,width)) {
          active.delete(id);
          removed++;
        }
      }
      return removed;
    }
    const axes = Object.freeze([...along, ...across]);
    const shape = Object.freeze([amplitude, scale, width, damping]);
    function frame(time, storage = new Float32Array(active.size * 4)) {
      if (!Number.isFinite(time)) throw new TypeError('Ripple time must be finite');
      if (!amplitude || !active.size) return { axes, shape, drops: storage, count: 0 };
      let count = 0;
      for (const drop of active.values()) {
        const front = wavefront(drop, time, speed);
        if (front <= 0 || !drop.strength) continue;
        const offset = count * 4;
        if (offset + 4 > storage.length) throw new RangeError('Ripple frame storage is too small');
        storage[offset] = dot(drop.at, along);
        storage[offset + 1] = dot(drop.at, across);
        storage[offset + 2] = front;
        storage[offset + 3] = drop.strength;
        count++;
      }
      return { axes, shape, drops: storage, count };
    }
    return {
      add,
      remove: id => active.delete(id),
      clear: () => active.clear(),
      prune,
      frame,
      get size() { return active.size; },
      sample,
      normal: { type: 'rings', sample }
    };
  }


  const common = ({ density = 0.2, color = '#99b1c4', near = 0, far, id, tags, mediumKind, optical,lit,step=.2,anisotropy=0,paletteField } = {}) => {
    if((lit!==undefined||paletteField)&&(lit!==undefined&&typeof lit!=='boolean'||!Number.isFinite(step)||!Number.isFinite(anisotropy)||!I.validLight(step,anisotropy)))throw new RangeError('Invalid lit volume settings');
    nonnegative(near, 'Volume near distance');
    if (far !== undefined && (!Number.isFinite(far) || far <= near))
      throw new RangeError('Volume far distance must exceed near');
    return { density: checkedDensity(density), color, near, far, ...(id !== undefined && { id }),
      ...(tags !== undefined && { tags }), ...(mediumKind !== undefined && { mediumKind }),
      ...(optical !== undefined && { optical: opticalMaterials.material(optical) }),...(lit!==undefined&&{lit,step,anisotropy}),
      ...(paletteField !== undefined && { paletteField, step }) };
  };
  function fog(options = {}) {
    const { bottom, top, depthBand } = options;
    if (
      (bottom !== undefined && !Number.isFinite(bottom)) ||
      (top !== undefined && !Number.isFinite(top)) ||
      (bottom !== undefined && top !== undefined && !I.height(bottom,top))
    )
      throw new RangeError('Invalid height-fog range');
    if (depthBand !== undefined && (!depthBand || !Array.isArray(depthBand.axis) || depthBand.axis.length !== 3 ||
      !depthBand.axis.every(Number.isFinite) || !Number.isFinite(depthBand.low) || !Number.isFinite(depthBand.high) ||
      depthBand.high <= depthBand.low || !Number.isFinite(depthBand.step) || depthBand.step <= 0 ||
      depthBand.sample !== undefined && typeof depthBand.sample !== 'function'))
      throw new TypeError('Invalid bound atmosphere depth band');
    return { type: 'fog', ...common(options), bottom, top, ...(depthBand && {depthBand}) };
  }
  function sphere(options) {
    return {
      type: 'sphere',
      ...common(options),
      at: point(options.at, 'Mist centre'),
      radius: positive(options.radius, 'Mist radius')
    };
  }
  function box(options) {
    const min = point(options.min, 'Volume minimum'),
      max = point(options.max, 'Volume maximum');
    if (!I.bounds(p(min),p(max))) throw new RangeError('Volume bounds must have positive extent');
    return { type: 'box', ...common(options), min, max };
  }
  function shaft(options) {
    const from = point(options.from, 'Shaft start'),
      to = point(options.to, 'Shaft end');
    unit(unpack(I.difference(p(to),p(from))), 'Shaft direction');
    return { type: 'shaft', ...common(options), from, to, radius: positive(options.radius, 'Shaft radius') };
  }

  const number = (value, min, max, name) => {
    if (!Number.isFinite(value) || value < min || value > max) throw new RangeError(name + ' is out of range');
    return value;
  };

  function occluder(field, { bias = .025, step = .035, steps = 24, safety = .75 } = {}) {
    if (typeof field !== 'function' || !Number.isFinite(bias) || bias <= 0 || !Number.isFinite(step) || step <= 0 ||
        !Number.isSafeInteger(steps) || steps < 1 || steps > 256 || !Number.isFinite(safety) || safety <= 0 || safety > 1)
      throw new RangeError('Invalid density occluder settings');
    function hitDistance(x, y, z, direction, stop) {
      if(!(bias<stop))return Infinity;
      const origin={x,y,z};
      let state=I.query(origin,p(direction),bias,stop,steps,0,step,safety,0);
      for(let i=1;state.active;i++){
        const d=field(...unpack(state.pos));
        state=I.query(origin,p(direction),state.distance,stop,steps,i,step,safety,+d);
      }
      return state.hit?state.distance:Infinity;
    }
    const hit = (x,y,z,direction,stop) => hitDistance(x,y,z,direction,stop) !== Infinity;
    hit.hitDistance = hitDistance;
    hit.field=field;
    return hit;
  }

  function spotWeight(light, toLight) {
    if (!light.direction) return 1;
    const cosine = -dot(toLight, light.direction);
    if (cosine < light.outerCos) return 0;
    return I.spot(cosine,light.innerCos,light.outerCos)*(light.cookie?light.cookie(toLight,cosine):1);
  }

  function illuminateLocal(light, output, x, y, z, direction, anisotropy, shadow, mediumShadows) {
    if (!light.intensity) return;
    const ray=I.localRay(p(light.at),{x,y,z},light.radius,light.intensity);
    if(!ray.active)return;
    const range=ray.distance,toLight=unpack(ray.direction);
    const weight = spotWeight(light, toLight);
    if (!weight) return;
    if (I.localShadow(!!shadow,light.castsShadow!==false,weight)&&shadow(x,y,z,toLight,range))return;
    const scatter = anisotropy ? I.scatter(anisotropy,dot(direction,toLight)) : 1;
    const medium = mediumShadows && light.mediumTransmission ? light.mediumTransmission(x, y, z) : 1;
    const amount = numberValue(I.power(light.intensity,weight,range,light.radius,scatter,medium));
    const transmission=light.cookie?.rgb?light.cookie.rgb(toLight):[1,1,1];
    const color = light.paletteField?.apply(amount, light.rgb, [0, 0, 0]) ?? light.rgb;
    [output[0],output[1],output[2]]=unpack(I.addLight(p(output),p(color),amount,p(transmission)));
  }

  function addLocal(media, x, y, z, output, direction, anisotropy = 0) {
    const { point, locals, localShadows, localShadow: shadow = media.shadow } = media;
    const localShadow = localShadows === false ? null : shadow;
    if(media.areas?.length){
      const rgb=areas.evaluate(media.areas,[x,y,z],[0,0,0],[0,0,0],{
        volume:true,direction,anisotropy,shadow:localShadow?(o,d,s)=>localShadow(...o,d,s):null
      });
      [output[0],output[1],output[2]]=unpack(I.addLight(p(output),p(rgb),1,{x:1,y:1,z:1}));
    }
    if (point) illuminateLocal(point, output, x, y, z, direction, anisotropy, localShadow, localShadows !== false);
    if (locals) for (const light of locals)
      illuminateLocal(light, output, x, y, z, direction, anisotropy, localShadow, localShadows !== false);
  }

  function history({ weight = .55, depthTolerance = .08, maxGap = .14 } = {}) {
    number(weight, 0, .95, 'Volume history weight');
    number(depthTolerance, 0, 10, 'Volume history depth tolerance');
    number(maxGap, .001, 10, 'Volume history time gap');
    let last;
    return {
      filter(color, depth, time, key, { owners, boundaries, frames, source, lighting, stats } = {}) {
        const ages = frames && new Uint8Array(depth.length).fill(1);
        const same=!!last&&last.key===key&&frames===last.frames&&source===last.source&&lighting===last.lighting&&last.depth.length===depth.length;
        if(same&&I.reuse(same,+time,+last.time,maxGap)){
          const rgba=(data,j)=>({r:data[j],g:data[j+1],b:data[j+2],a:data[j+3]});
          for(let start=0;start<depth.length;start+=512){
            const rows=[];
            for(let i=start;i<Math.min(start+512,depth.length);i++)rows.push({
              z:depth[i],last:last.depth[i],age:last.ages?.[i]??1,
              color:rgba(color,4*i),previous:rgba(last.color,4*i),
              blocked:owners?.[i]!==last.owners?.[i]||!!boundaries?.[i]||!!last.boundaries?.[i]
            });
            const output=I.filterRows(rows,!!ages,+frames||0,depthTolerance,weight);
            if(stats&&output.count){
              stats.historyPixels+=output.count;
              stats.historyFrames=Math.max(stats.historyFrames,output.maxAge);
            }
            output.pixels.forEach(({changed,age,color:c},i)=>{
              if(!changed)return;
              const j=(start+i)*4;
              color[j]=numberValue(c.r);
              color[j+1]=numberValue(c.g);
              color[j+2]=numberValue(c.b);
              if(ages)ages[start+i]=age;
              else color[j+3]=numberValue(c.a);
            });
          }
        }
        last = { time, key, depth: depth.slice(), color: color.slice(), ages, frames, source, lighting,
          owners: owners?.slice(), boundaries: boundaries?.slice() };
        return color;
      },
      clear() { last = undefined; }
    };
  }

  Object.assign(shared,{common,spotWeight});
  return {fog,sphere,box,shaft,ripple:field,ringSampler,volumeHistory:history,occluder,addLocalLight:addLocal};
}
