// Validated emitter definitions and user callbacks from Studio area-lights.
import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
function write(out,v){out[0]=v.x;out[1]=v.y;out[2]=v.z;}
export function areas(I,P,cookies,colorSpace){
  const linear = colorSpace.prepare('srgb', 'srgb-linear');
  const dot=(a,b)=>I.dot(p(a),p(b));
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const fields = [
    'id',
    'at',
    'normal',
    'up',
    'shape',
    'size',
    'color',
    'intensity',
    'radius',
    'sampleGrid',
    'twoSided',
    'visible',
    'reflection',
    'shadows',
    'shadowSteps',
    'bias',
    'cookie',
    'volumeIntensity'
  ];
  const vector = a => Array.isArray(a) && a.length === 3 && Array.from(a).every(Number.isFinite);
  const cross=(a,b)=>xyz(I.cross(p(a),p(b)));
  const unit = (vector, label) => {
    const length = numberValue(I.magnitude(p(vector)));
    if (!Number.isFinite(length) || length < 1e-8) throw new RangeError(label + ' needs a nonzero direction');
    return xyz(I.unit(p(vector)));
  };
  const between = (n, low, high) => Number.isFinite(n) && n >= low && n <= high;
  function prepare(value, { time = 0 } = {}) {
    if (!Number.isFinite(time)) throw new RangeError('Area light time must be finite');
    if (value === undefined || value === false) return [];
    if (!Array.isArray(value) || value.length > 16)
      throw new TypeError('Area lights need an array of up to 16 emitters');
    const ids = new Set();
    return Array.from(value, light => {
      if (!record(light) || Object.keys(light).some(key => !fields.includes(key)))
        throw new TypeError('Invalid area light fields');
      const atTime = v => (typeof v === 'function' ? v(time) : v);
      const {
        id,
        normal: rawFacing = [0, 0, 1],
        shape = 'rectangle',
        size,
        color: rawColor = '#fff2dd',
        intensity: rawIntensity = 2,
        radius = 6,
        sampleGrid = 4,
        shadowSteps,
        bias = 0.025,
        twoSided = shape === 'line',
        visible = true,
        reflection = true,
        shadows = true
      } = light;
      const at = atTime(light.at),
        facing = atTime(rawFacing),
        intensity = atTime(rawIntensity),
        color = atTime(rawColor),
        up = atTime(light.up),
        volumeIntensity = atTime(light.volumeIntensity ?? intensity);
      if (!between(volumeIntensity, 0, 64)) throw new RangeError('Invalid volume intensity');
      if (typeof id !== 'string' || !id.trim() || ids.has(id)) throw new TypeError('Area lights need unique IDs');
      ids.add(id);
      if (
        !vector(at) ||
        !vector(facing) ||
        (up !== undefined && !vector(up)) ||
        !Array.isArray(size) ||
        size.length !== 2 ||
        !Array.from(size).every(n => between(n, 0.001, 1000)) ||
        !['rectangle', 'disk', 'line'].includes(shape)
      )
        throw new RangeError('Area lights need a position, orientation and positive rectangle or disk size');
      if (
        !between(intensity, 0, 64) ||
        !between(radius, 0.001, 1000) ||
        !between(bias, 0.001, 0.25) ||
        !Number.isInteger(sampleGrid) ||
        !between(sampleGrid, 1, 8) ||
        (shadowSteps !== undefined && (!Number.isInteger(shadowSteps) || !between(shadowSteps, 2, 16))) ||
        [twoSided, visible, reflection, shadows].some(value => typeof value !== 'boolean') ||
        typeof color !== 'string' ||
        !/^#[0-9a-f]{6}$/i.test(color)
      )
        throw new RangeError('Invalid area light intensity, radius, sampling, shadow or color settings');
      if (shape === 'line' && size[0] < size[1])
        throw new RangeError('Line light length must be at least its diameter');
      const normal = unit(facing, 'Area light normal');
      const u = unit(cross(up ?? (Math.abs(normal[1]) > 0.95 ? [0, 0, 1] : [0, 1, 0]), normal), 'Area light up');
      const v = cross(normal, u),
        half = size.map(n => n * 0.5),
        points=I.grid(p(at),p(u),p(v),half[0],half[1],sampleGrid,shape==='line',shape==='disk').map(xyz);
      const rgb = [1, 3, 5].map(i => parseInt(color.slice(i, i + 2), 16) / 255);
      return {
        id,
        at: at.slice(),
        normal,
        u,
        v,
        half,
        shape,
        rgb,
        linearRGB: linear(rgb),
        intensity,
        radius,
        points,
        twoSided,
        visible,
        reflection,
        shadows,
        shadowSteps,
        bias,
        volumeIntensity,
        cookie:
          light.cookie === undefined || light.cookie === false
            ? null
            : cookies.projection(light.cookie, normal, 45, time)
      };
    });
  }
  function transmission(light, point, out = [1, 1, 1]) {
    if (!light.cookie) {
      out.fill(1);
      return out;
    }
    const ray=I.transmit(p(light.at),p(point),p(light.normal));
    return light.cookie.sample(xyz(ray.direction),ray.dist,out);
  }
  function evaluate(
    lights,
    point,
    normal,
    out = [0, 0, 0],
    { shadow, volume = false, direction = [0, 0, 1], anisotropy = 0, biasNormal = normal,
      incidence, visibility:transferVisibility, contribution, specular } = {}
  ) {
    out.fill(0);
    const gloss=specular && 1-specular.roughness;
    const shiny=gloss>0 && specular.strength>0 && dot(normal,specular.view)>0;
    if(specular)specular.out.fill(0);
    const transmissionRGB = [1, 1, 1];
    for (const light of lights) {
      const intensity = (volume ? light.volumeIntensity : light.intensity) * (contribution?.(light,point) ?? 1);
      if (!intensity) continue;
      if (I.outside(p(light.at),p(point),light.radius,...light.half)) continue;
      transmission(light, point, transmissionRGB);
      if (!transmissionRGB.some(Boolean)) continue;
      const biased=volume?null:xyz(I.position(p(point),p(biasNormal),light.bias));
      const origin = volume?point.slice():point.map((_,i)=>biased[i]);
      let total = 0,
        lit = 0, shine=0;
      for (const sample of light.points) {
        const ray=I.ray(p(sample),p(point));
        const distance=ray.dist;
        if(distance<=light.bias || distance>=light.radius)continue;
        const toLight=xyz(ray.direction);
        const cosine=dot(normal,toLight);
        const receive=volume?1:incidence?.(light,cosine)??cosine;
        const phase=volume&&anisotropy?P.phase(anisotropy,dot(direction,toLight)):1;
        const amount=I.amount(p(toLight),p(light.normal),receive,distance,light.radius,light.shape==='line',!!light.twoSided,phase);
        if (!amount) continue;
        total += amount;
        if (light.shadows && shadow) {
          const query=I.ray(p(sample),p(origin));
          if(shadow(origin,xyz(query.direction),query.dist-light.bias,light))continue;
        }
        lit += amount;
        if(shiny)shine+=I.specular(p(toLight),p(specular.view),p(normal),amount,specular.strength,gloss);
      }
      if (!total) continue;
      const measured=I.visibility(lit,total,light.shadowSteps?light.shadowSteps-1:0);
      const visibility=transferVisibility?.(measured)??measured;
      const level=I.level(total,visibility,intensity,light.points.length);
      if(shiny&&lit>0)write(specular.out,I.highlight(p(specular.out),p(light.linearRGB),p(transmissionRGB),shine,level,lit));
      write(out,I.diffuse(p(out),p(volume?light.rgb:light.linearRGB),p(transmissionRGB),level));
    }
    return out;
  }
  function staticSources(world, data = world.data, alpha, derived=[]) {
    const retained=world.brickSnapshot?.assets?.shadow;
    const sources = retained ? [retained,...derived] : derived.slice(),
      boned = new Set(world.anim?.boned ?? []),
      backdrop = new Set(world.back ?? []),
      owned = world.anim?.geometryOwned;
    for (const source of world.renderSdfs ?? []) {
      if (!(source.rows instanceof Map) || !source.rows.size || !source.bounds || typeof source.distance !== 'function')
        continue;
      let current = true;
      for (const ranges of source.rows.values())
        for (const [start, end, points] of ranges) {
          if (end > world.count) current = false;
          for (let i = start; i < end && current; i++) {
            const q = i * 16,
              k = (i - start) * 3;
            current=I.current({x:data[q],y:data[q+1],z:data[q+2]},
              {x:points[k],y:points[k+1],z:points[k+2]},alpha?.[i]??data[q+3],data[q+11],
              !!(owned?.[i]||backdrop.has(i)||boned.has(i)||world.anim?.rig?.bid?.[i]));
          }
        }
      if (current) {
        const casters = source.shadowGeometry === undefined ? source : source.shadowGeometry;
        if (casters) sources.push(casters);
      }
    }
    return sources;
  }
  function occludes(sources, origin, direction, stop) {
    for (const source of sources) {
      const { min, max } = source.bounds;
      const {lo:low,hi:high,hit}=I.intersection(p(origin),p(direction),p(min),p(max),stop);
      if (!hit || high <= low) continue;
      let depth = low;
      for (let i = 0; i < 96 && depth < high; i++) {
        const pos=xyz(I.position(p(origin),p(direction),depth)),
          q=origin.map((_,i)=>pos[i]),
          d = source.distance(...q);
        if (!Number.isFinite(d)) break;
        if (d < 0.0015 && (!source.accepts || source.accepts(...q))) return true;
        depth=I.march(depth,d);
      }
    }
    return false;
  }
  function shadowField(sources, { resolution = 48 } = {}) {
    if (!Number.isSafeInteger(resolution) || resolution < 8 || resolution > 128)
      throw new RangeError('Shadow field resolution must be 8..128');
    if (!sources.length) return null;
    const field=I.field(sources.map(s=>({min:p(s.bounds.min),max:p(s.bounds.max)})),resolution);
    const step=numberValue(field.step);
    if(!(step>0))return null;
    const min=xyz(field.min),size=xyz(field.size),data=new Float32Array(size[0]*size[1]*size[2]);
    for (let z = 0, i = 0; z < size[2]; z++)
      for (let y = 0; y < size[1]; y++)
        for (let x = 0; x < size[0]; x++, i++) {
          const pos=xyz(I.position(field.min,{x,y,z},step));
          let d = 1e3;
          for (const s of sources) {
            const q = s.distance(...pos);
            if (Number.isFinite(q) && (!s.accepts || s.accepts(...pos))) d = Math.min(d, q);
          }
          data[i] = d;
        }
    return { min, size, step, data };
  }
  return {prepare,transmission,evaluate,staticSources,occludes,shadowField};
}
export function emitters(I,A){
  const finish = raw => {
    A.prepare([raw]);
    return raw;
  };
  const rectangle = options => finish({ shape: 'rectangle', ...options });
  const disc = options => finish({ shape: 'disk', ...options });
  function line({ from, to, width = 0.04, normal, ...options }) {
    if (
      !from ||
      !to ||
      from.length !== 3 ||
      to.length !== 3 ||
      ![...from, ...to, width].every(Number.isFinite) ||
      width <= 0
    )
      throw new RangeError('A line light needs finite endpoints and positive width');
    const line=I.line(p(from),p(to));
    const length=line.len;
    if(length<1e-6)throw new RangeError('A line light needs distinct endpoints');
    const facing=normal??xyz(line.normal);
    const up=xyz(I.cross(p(facing),line.axis));
    if(!I.perpendicular(p(facing),line.axis))
      throw new RangeError('Line light normal must be perpendicular to the endpoints');
    return finish({
      ...options,
      shape: 'line',
      at: xyz(line.at),
      normal: facing,
      up,
      size: [length + width, width]
    });
  }
  function follow(graph, node, source) {
    if (typeof graph?.toWorld !== 'function') throw new TypeError('Follow needs a live scene hierarchy');
    const point = v => graph.toWorld(node, v),
      direction = v => xyz(I.sub(p(point(v)),p(point([0,0,0]))));
    return {
      ...source,
      at: t => point(typeof source.at === 'function' ? source.at(t) : (source.at ?? [0, 0, 0])),
      normal: t => {
        const matrix=I.inverse(p(direction([1,0,0])),p(direction([0,1,0])),p(direction([0,0,1])));
        if(Math.abs(matrix.offset.x)<1e-9)throw new RangeError('A followed emitter needs a nonsingular transform');
        const normal=typeof source.normal==='function'?source.normal(t):(source.normal??[0,0,1]);
        return xyz(I.transform(matrix.axes,p(normal)));
      },
      up: t => direction(typeof source.up === 'function' ? source.up(t) : (source.up ?? [0, 1, 0]))
    };
  }
  function report(definition, { time = 0 } = {}) {
    return A.prepare(definition, { time }).map(l => ({
      id: l.id,
      shape: l.shape,
      at: l.at,
      normal: l.normal,
      size: l.half.map(n => n * 2),
      intensity: l.intensity,
      volumeIntensity: l.volumeIntensity,
      samples: l.points.length,
      shadows: l.shadows,
      visible: l.visible,
      reflection: l.reflection,
      cookie: l.cookie
        ? {
            width: l.cookie.image.width,
            height: l.cookie.image.height,
            filter: l.cookie.image.filter,
            u: l.cookie.u,
            v: l.cookie.v,
            offset: l.cookie.offset,
            repeat: l.cookie.repeat
          }
        : null
    }));
  }
  return {rectangle,disc,line,follow,report,prepare:A.prepare};
}
