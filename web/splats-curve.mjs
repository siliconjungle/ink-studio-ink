// Derived from Studio curve-splat.js and curve-subdivision.js. Keep callbacks,
// typed array views and optional result fields at the JavaScript boundary.
import {point as pack,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
export function curve(G,I){
  // Kind zero leaves the motion payload free. Preserve the tag through native row copies.
  const marker = -161291.375, minimum = 1e-5, clipStride = 12, materialStride = 4, lightingStride = 7, timingStride = 8;
  const maxHardGroups = (1 << 20) - 1;
  const betaRadius=Math.sqrt(6);
  // Seven-point Gaussian quadrature across the flat section, with rounded Gaussian edges.
  const flatBlur = .25, flatNormalization = 1 / (Math.sqrt(2 * Math.PI) * flatBlur);
  const ribbonSamples = [
    [-.949107912342759, .129484966168870], [-.741531185599394, .279705391489277],
    [-.405845151377397, .381830050505119], [0, .417959183673469],
    [.405845151377397, .381830050505119], [.741531185599394, .279705391489277],
    [.949107912342759, .129484966168870]
  ];
  const alongX = [1, 0, 0];
  // Keep the axial eigenvalue separate from the transverse values even for very short spans.
  const vec=a=>[a[0],a[1],a[2]];
  const axialUnits=G.curveUnits,dot=(a,b)=>G.curveDot(vec(a),vec(b)),cross=(a,b)=>G.curveCross(vec(a),vec(b));
  const unit = a => {
    const length = Math.hypot(...a);
    return length > 0 ? a.map(v => v / length) : null;
  };
  function tag(section, edge, group) {
    if (edge === 'hard') {
      if (!Number.isSafeInteger(group) || group < 1 || group > maxHardGroups)
        throw new RangeError('Hard curve splat group budget exceeded');
    }
    return I.tag(section,edge==='hard',edge==='beta',edge==='hard'?group:0);
  }
  const hardGroup=value=>G.curveGroup(+value);
  const sectionOf=value=>I.section(+value,hardGroup(value));
  const isRow=(data,at)=>I.isRow(sectionOf(data[at+15]),+data[at+11],+data[at+12],+data[at+13]);

  function carrier(from, to, radius, profile) {
    const delta = to.map((value, axis) => value - from[axis]);
    const half = Math.hypot(...delta) / 2;
    if (!(half > 0)) return null;
    const center = from.map((value, axis) => value + delta[axis] * .5);
    const axis = delta.map(value => value / (2 * half)), variance = radius * radius;
    if (!profile) {
      return {center,half,axis,covariance:I.roundTensor(pack(axis),half,variance)};
    }
    const normal = cross(axis, profile.major), major = cross(normal, axis);
    const along = variance * axialUnits(radius, half), minor = variance * profile.aspect ** 2;
    return {center,half,axis,normal,covariance:I.tensor(pack(axis),pack(major),pack(normal),along,variance,minor)};
  }

  function writeClips(rows, index, center, clips) {
    const start = index * clipStride;
    rows.fill(0, start, start + clipStride);
    for (let i = 0; i < clips.length; i++) if (clips[i]) {
      const { point, normal } = clips[i];
      rows.set(xyz(I.shift(pack(point),pack(center),-1)).concat(normal), start + i * 6);
    }
  }

  function joinGroups(data, first, count, nextGroup) {
    const remap = new Map();
    for (let i = first; i < first + count; i++) {
      const at = i * 16 + 15, value = data[at], old = hardGroup(value);
      if (!old || !isRow(data, at - 15)) continue;
      if (!remap.has(old)) remap.set(old, nextGroup());
      data[at] = tag(sectionOf(value), 'hard', remap.get(old));
    }
  }

  function dimensions(data,at,scale,section){
    const [a,b,c,,d,e,f]=data.slice(at+4,at+11);
    const tensor={x:pack([a,b,c]),y:pack([b,d,e]),z:pack([c,e,f])};
    const radius=data[at+12],half=data[at+13];
    const s=section===0?I.dimensions(tensor,radius,half,scale):
      I.profile(tensor,radius,half,data[at+14],scale,axialUnits(radius,half));
    if(!s.radius)return null;
    return {axis:xyz(s.axis),...(section!==0&&{major:xyz(s.major),minor:xyz(s.minor)}),radius:s.radius,half:s.half};
  }
  const supportFactor=G.curveSupport;

  function spanShape(data, at, scale) {
    if (!isRow(data, at)) return;
    const tag = data[at + 15], section = sectionOf(tag), group = hardGroup(tag);
    const shape = dimensions(data, at, scale, section), beta = !group && marker - tag >= 3;
    return shape && { ...shape, section, group, support:supportFactor(section, group, beta) };
  }

  function roundSpan(data, at, scale, center) {
    if (!isRow(data, at) || sectionOf(data[at + 15]) !== 0) return;
    const shape = dimensions(data, at, scale, 0);
    if (!shape) return;
    const { axis, half, radius } = shape, tag = data[at+15], group = hardGroup(tag);
    return { radius, support:supportFactor(0,group,!group && marker-tag>=3),
      from: center.map((v, i) => v - half * axis[i]), to: center.map((v, i) => v + half * axis[i]) };
  }

  function clipPlanes(rows, index, position, scale, frame) {
    const at = index * clipStride;
    if (!rows || at >= rows.length) return null;
    const matrix = frame?.basis().anchor;
    const planes = [];
    for (const offset of [at, at + 6]) {
      const normal = Array.from(rows.subarray(offset + 3, offset + 6));
      if (!normal.some(Boolean)) continue;
      let delta = Array.from(rows.subarray(offset, offset + 3));
      if (matrix) delta = [0, 3, 6].map(i => matrix[i] * delta[0] + matrix[i + 1] * delta[1] + matrix[i + 2] * delta[2]);
      const direction = unit(frame ? frame.worldCovector(normal) : normal);
      if (direction) planes.push({ point: position.map((v, i) => v + delta[i] * scale), normal: direction });
    }
    return planes.length ? planes : null;
  }

  function timeWindow(rows, at, state, trail, time) {
    const {first,last,u,age}=I.interval(rows[at+1],rows[at+2],state.start,state.end,!!trail,
      trail?rows[at+3]:0,trail?rows[at+4]:0,trail?time:0,trail?trail.lifetime:1);
    let width=state.width,fade=state.opacity;
    if(trail){
      if(first>=last)return null;
      const sample={u,age,time};
      width *= trail.width.sample(sample);
      fade *= trail.fade.sample(sample);
    }
    return first < last && width > 0 && fade > 0 ? { first, last, width, fade,
      direction: rows.subarray(at + 5, at + timingStride) } : null;
  }

  function spanBounds(axis, window) {
    if (!window) return [0, 1];
    return dot(window.direction, axis) < 0 ? [1 - window.last, 1 - window.first] : [window.first, window.last];
  }

  function timedCarrier(data, at, scale, window) {
    const section = sectionOf(data[at + 15]);
    const shape = dimensions(data, at, 1, section);
    if (!shape) return null;
    const { axis, half, radius, major } = shape;
    const [begin, end] = spanBounds(axis, window);
    const endpoint = u => axis.map(value => (2 * u - 1) * half * value);
    const profile = major && { major, aspect: data[at + 14] };
    const trimmed = carrier(endpoint(begin), endpoint(end), radius * window.width, profile);
    if (!trimmed) return null;
    return { offset: trimmed.center.map(value => value * scale), covariance: trimmed.covariance };
  }

  function projectWidth(policy, shape, radius, aspect, flattened, camera, ends) {
    const { view, focal, width, height, ortho, artScale = 1 } = camera;
    const inverse = ends.map(point => ortho ? 1 : -1 / point[2]);
    const [start, end] = ends.map(([x, y], i) => [x * inverse[i], y * inverse[i]]);
    const dx = end[0] - start[0], dy = end[1] - start[1], span = Math.hypot(dx, dy);
    let normal = span * focal > 1e-7 ? [-dy / span, dx / span] : null;
    if (!normal) {
      // A nearly end-on curve has no useful screen tangent. Measure across
      // the projected major axis or across the view ray for a round section.
      const major = shape.major && [0, 1, 2].map(j =>
        shape.major[0] * view[j] + shape.major[1] * view[j + 4] + shape.major[2] * view[j + 8]);
      const tangent = major ? start.map((value, i) => major[i] + (ortho ? 0 : value * major[2])) : start;
      const length = Math.hypot(...tangent);
      normal = length > 1e-12 ? [-tangent[1] / length, tangent[0] / length] : [1, 0];
    }
    const [nx, ny] = normal, skew = ortho ? 0 : nx * start[0] + ny * start[1];
    const across = [0, 4, 8].map(i => nx * view[i] + ny * view[i + 1] + skew * view[i + 2]);
    const major = shape.major ? dot(across, shape.major) : 0;
    const minor = shape.minor ? dot(across, shape.minor) * aspect ** 2 : 0;
    const reach = flattened ? (1 - flatBlur) * Math.abs(major) + Math.hypot(major * flatBlur, minor) :
      shape.major ? Math.hypot(major, minor) : Math.hypot(...across);
    const rate = 2 * radius * reach * focal / artScale;
    const widths = inverse.map(value => rate * value);
    const fade = policy.mode === 'fade';
    const low = policy.weight(Math.min(...widths)), high = policy.weight(Math.max(...widths));
    if (fade && high === 0) return null;
    if (low === 1 && high === 1) return;
    if (low === high) return { fade, bound: fade ? 1 : low, constant: low };
    const sx = width / 2 + start[0] * focal, sy = height / 2 + start[1] * focal;
    const ux = span ? dx / (span * span * focal) : 0, uy = span ? dy / (span * span * focal) : 0;
    return { fade, bound: fade ? 1 : low, weight(x, y) {
      const u = Math.max(0, Math.min(1, (x - sx) * ux + (y - sy) * uy));
      return policy.weight(widths[0] + (widths[1] - widths[0]) * u);
    } };
  }

  function prepare(data, at, position, scale, opacity, camera, clips, window, widthPolicy, pattern, track) {
    const { view, near, focal, width, height, ortho } = camera;
    const packed = data[at + 15], section = sectionOf(packed);
    if (section < 0) return null;
    const shape = dimensions(data, at, scale, section);
    if (!shape) return null;
    const group = hardGroup(packed), beta = !group && marker - packed >= 3, flattened = section === 2;
    const { axis, half } = shape, radius = shape.radius * (window?.width ?? 1);
    const [begin, finish] = spanBounds(axis, window);
    const cameraPoint = p => [0, 1, 2].map(i => p[0] * view[i] + p[1] * view[i + 4] + p[2] * view[i + 8] + view[i + 12]);
    const start = position.map((v, i) => v + (2 * begin - 1) * half * axis[i]);
    const end = position.map((v, i) => v + (2 * finish - 1) * half * axis[i]);
    const a = cameraPoint(start), b = cameraPoint(end);
    if (a[2] > -near && b[2] > -near) return null;
    const clip = (p, q) => (-near - p[2]) / (q[2] - p[2]);
    const first = a[2] > -near ? clip(a, b) : 0;
    const last = b[2] > -near ? 1 - clip(b, a) : 1;
    const length = (last - first) * (finish - begin) * 2 * half;
    if (!(length > 0)) return null;
    const from = start.map((v, i) => v + first * (end[i] - v));
    const bounds = [Infinity, Infinity, -Infinity, -Infinity];
    const ends = [first, last].map(u => a.map((v, i) => v + u * (b[i] - v)));
    const projectedWidth = widthPolicy ? projectWidth(widthPolicy, shape, radius, data[at + 14], flattened, camera, ends) : undefined;
    if (projectedWidth === null) return null;
    const support = radius * (projectedWidth?.bound ?? 1) * supportFactor(section, group, beta);
    for (const [x, y, z] of ends) {
      const depth = Math.max(near, -z), magnification = ortho ? focal : focal / depth;
      const reach = ortho ? focal * support : focal * support / Math.max(near, depth - support);
      const ex = reach * (ortho ? 1 : 1 + Math.abs(x) / depth);
      const ey = reach * (ortho ? 1 : 1 + Math.abs(y) / depth);
      const sx = width / 2 + x * magnification, sy = height / 2 + y * magnification;
      bounds[0] = Math.min(bounds[0], sx - ex);
      bounds[1] = Math.min(bounds[1], sy - ey);
      bounds[2] = Math.max(bounds[2], sx + ex);
      bounds[3] = Math.max(bounds[3], sy + ey);
    }
    const middle = a.map((v, i) => v + (first + last) / 2 * (b[i] - v));
    const fixed = projectedWidth?.constant ?? 1, fixedFade = projectedWidth?.fade ? fixed : 1;
    return { from, axis, radius: projectedWidth?.fade ? radius : radius * fixed, length, bounds, middle,
      ...(track && { track: { start: position.map((v, i) => v - half * axis[i]),
        end: position.map((v, i) => v + half * axis[i]),
        first: begin + (finish - begin) * first, last: begin + (finish - begin) * last } }),
      major: shape.major, minor: shape.minor, flattened, group, beta, opacity: opacity * fixedFade, clips,
      projectedWidth, pattern: pattern?.(axis, position, half, scale),
      tau: I.tau(opacity) * fixedFade };
  }

  // The integral is optical depth per unit strength, with the nearest point on the sampled axis.
  const integral=fn=>(...args)=>{
    const hit=fn(...args);
    return hit.at<0?null:hit;
  };
  const kernel=integral(G.curveGaussian),compactKernel=integral(G.curveBeta);
  function hardEntry(start,ray,along,radius,length,flattened,near){
    return numberValue(I.entry(pack(start),pack(ray),pack(along),radius,length,!!flattened,near));
  }

  function clipInterval(planes, origin, direction, from) {
    let to = Infinity;
    for (const { point, normal } of planes) {
      const offset = dot(normal, origin) - dot(normal, point), slope = dot(normal, direction);
      if (Math.abs(slope) < 1e-10) {
        if (offset < -1e-8) return null;
      } else if (slope > 0) from = Math.max(from, -offset / slope);
      else to = Math.min(to, -offset / slope);
      if (from > to + 1e-9) return null;
    }
    return [from, to];
  }

  function insideProjectedCaps(planes, origin, direction) {
    // Soft kernels use the tangent-plane cut projected perpendicular to the ray.
    // Evaluate the same boundary for every segment, including after subdivision.
    for (const { point, normal } of planes) {
      const facing = dot(normal, direction);
      if (Math.abs(facing) >= 1 - 1e-10) continue;
      const offset = origin.map((v, i) => v - point[i]);
      if (dot(normal, offset) - facing * dot(direction, offset) < -1e-8) return false;
    }
    return true;
  }

  // Approximate isotropic highlights on the strand's nominal section. The
  // separate coverage kernel still determines opacity and fragment depth.
  const defaultLight = unit([-.52, .64, .57]);
  function specular(roughness, normal, viewRay, sun) {
    if (!normal) return 0;
    return I.specular(roughness,pack(normal),pack(viewRay),pack(sun?.direction??defaultLight),sun?.intensity??1);
  }

  const unpackColor = color => [color >> 16, (color >> 8) & 255, color & 255].map(value => value / 255);

  function lightingAt(rows, index, roughness, sun) {
    const at = index * lightingStride;
    if (!rows?.[at]) return;
    const intensity=sun?.intensity??1;
    const values=G.curveLighting(Array.from(rows.slice(at,at+7)),roughness??.5,intensity);
    const {diffuse,sheen,specular,transmission}=values;
    return {light:sun?.direction??defaultLight,intensity,ambient:sun?.ambient??.42,...values,
      highlightColor:unpackColor(rows[at+5]),transmissionColor:unpackColor(rows[at+6]),
      needsNormal:Boolean(diffuse||sheen||specular||transmission)};
  }

  function directional(profile,tangent,normal,viewRay,out,visibility=1){
    const {light,intensity,ambient,diffuse,sheen,specular,transmission,normalPower,tangentPower,sheenPower}=profile;
    const hit=G.curveDirectional({light:vec(light),intensity,ambient,diffuse,sheen,specular,transmission,normalPower,tangentPower,sheenPower},
      vec(tangent),vec(normal??[0,0,0]),vec(viewRay),visibility);
    out[0]=hit.gain;out[1]=hit.highlight;out[2]=hit.scatter;
  }

  function sectionNormal(strand, start, ray, along, entrance, finiteCaps) {
    const { axis, radius, length, major, minor, flattened } = strand;
    const offset = start.map((value, i) => entrance * ray[i] - value);
    const at = dot(offset, along);
    const position = finiteCaps ? Math.max(0, Math.min(length, at)) : at;
    const delta = offset.map((value, i) => value - along[i] * position);
    if (flattened) {
      const wing = radius * (1 - flatBlur) / flatBlur;
      delta[1] -= Math.max(-wing, Math.min(wing, delta[1]));
    }
    const blur = flattened ? flatBlur : 1;
    return unit(major ? axis.map((value, i) => value * delta[0] + major[i] * delta[1] / blur +
      minor[i] * delta[2]) : delta);
  }

  function radialEntry(start,ray,along,radius,near){
    return numberValue(I.radial(pack(start),pack(ray),pack(along),radius,near));
  }

  function softNormal(strand, start, ray, along, near) {
    const { radius, flattened } = strand;
    if (!flattened) {
      const t = radialEntry(start, ray, along, radius, near);
      return Number.isFinite(t) ? sectionNormal(strand, start, ray, along, t, false) : null;
    }
    // Intersect the rounded band in its transverse plane for a flat ribbon.
    const lateral = radius * (1 - flatBlur) / flatBlur;
    const limit = Math.abs(ray[2]) > 1e-12 ? (start[2] - Math.sign(ray[2]) * radius) / ray[2] : Infinity;
    const flat = limit >= near && Math.abs(ray[1] * limit - start[1]) <= lateral ? limit : Infinity;
    const a = radialEntry([start[0], start[1] - lateral, start[2]], ray, along, radius, near);
    const b = radialEntry([start[0], start[1] + lateral, start[2]], ray, along, radius, near);
    const t = Math.min(flat, a, b);
    return Number.isFinite(t) ? sectionNormal(strand, start, ray, along, t, false) : null;
  }

  function emissionAt(materials, index) {
    const at = index * materialStride;
    return materials&&I.emission(materials[at+1]??0,materials[at+2]??0,materials[at+3]??0) ?
      materials.subarray(at + 1, at + 4) : undefined;
  }

  function sample(strand, { origin, direction, axial }, near, wantNormal, wantDensity, wantExit, wantStation) {
    const { from, axis, radius, length, major, minor, flattened, beta, group, clips } = strand;
    if (clips && !group && !insideProjectedCaps(clips, origin, direction)) return null;
    const offsetFromEye = [from[0] - origin[0], from[1] - origin[1], from[2] - origin[2]];
    const axialStart = dot(offsetFromEye, direction), axialSlope = dot(axis, direction);
    let start = offsetFromEye, ray = direction, along = axis, scale = 1;
    if (major) {
      // Whiten the section and integrate the Gaussian along the transformed ray.
      const blur = flattened ? flatBlur : 1;
      start = [dot(axis, offsetFromEye), dot(major, offsetFromEye) / blur, dot(minor, offsetFromEye)];
      ray = [axialSlope, dot(major, direction) / blur, dot(minor, direction)];
      scale = Math.hypot(...ray);
      ray = ray.map(v => v / scale);
      along = alongX;
    }
    if (group) {
      const interval = clips ? clipInterval(clips, origin, direction, near / axial) : [near / axial, Infinity];
      if (!interval) return null;
      const t = hardEntry(start, ray, along, radius, length, flattened, interval[0] * scale);
      if (!Number.isFinite(t) || t > interval[1] * scale + 1e-9 || strand.opacity < minimum) return null;
      const hit = { alpha: strand.opacity, depth: t * axial / scale };
      if (wantStation) hit.station = Math.max(0, Math.min(1, (axialSlope * t / scale - dot(offsetFromEye, axis)) / length));
      if (wantExit) {
        const reverse = ray.map(value => -value);
        const far = -hardEntry(start, reverse, along, radius, length, flattened, -Infinity);
        hit.exitDepth = Math.max(t, Math.min(far, interval[1] * scale)) * axial / scale;
      }
      if (wantNormal) {
        const clipped = clips && interval[0] > near / axial && Math.abs(t / scale - interval[0]) < 1e-8;
        const plane = clipped && clips.find(({ point, normal }) =>
          Math.abs(dot(normal, origin) + t / scale * dot(normal, direction) - dot(normal, point)) < 1e-8);
        hit.normal = plane ? plane.normal.map(value => -value) : sectionNormal(strand, start, ray, along, t, true);
      }
      return hit;
    }
    const tau = strand.tau / scale, integrate = beta ? compactKernel : kernel;
    const rayStart = major ? dot(start, ray) : axialStart, parallel = major ? ray[0] : axialSlope;
    const px = start[0] - rayStart * ray[0], py = start[1] - rayStart * ray[1], pz = start[2] - rayStart * ray[2];
    const dx = along[0] - parallel * ray[0], dy = along[1] - parallel * ray[1], dz = along[2] - parallel * ray[2];
    const transverse = Math.hypot(dx, dy, dz);
    if (!flattened) {
      const hit = integrate(length, radius, transverse, dx, dy, dz, px, py, pz);
      if (!hit) return null;
      const density = tau * hit.amount;
      const coverage = I.alpha(density);
      if (!(coverage >= minimum)) return null;
      const sample = { alpha: coverage, depth: Math.max(near, axial * (axialStart + hit.at * axialSlope)) };
      if (wantStation) sample.station = hit.at / length;
      if (wantNormal) sample.normal = softNormal(strand, start, ray, along, near / axial * scale);
      if (wantDensity) sample.density = density;
      return sample;
    }

    // Integrate parallel strips before turning optical depth into a single fragment.
    let amount = 0, weightedDepth = 0, weightedStation = 0;
    const lateral = dot(major, direction);
    for (const [offset, weight] of ribbonSamples) {
      const shift = offset * radius, whitened = shift / flatBlur, alongRay = whitened * ray[1];
      const hit = integrate(length, radius, transverse, dx, dy, dz,
        px - alongRay * ray[0], py + whitened - alongRay * ray[1], pz - alongRay * ray[2]);
      if (!hit) continue;
      const mass = weight * hit.amount;
      amount += mass;
      weightedDepth += mass * (axialStart + shift * lateral + hit.at * axialSlope);
      if (wantStation) weightedStation += mass * hit.at;
    }
    const normalization = beta ? 35 / (32 * betaRadius * flatBlur) : flatNormalization;
    const density = tau * normalization * amount;
    const coverage = I.alpha(density);
    if (coverage < minimum) return null;
    const hit = { alpha: coverage, depth: Math.max(near, axial * weightedDepth / amount) };
    if (wantStation) hit.station = weightedStation / (amount * length);
    if (wantNormal) hit.normal = softNormal(strand, start, ray, along, near / axial * scale);
    if (wantDensity) hit.density = density;
    return hit;
  }
  function sampleAt(strand, rayAt, x, y, near, wantNormal, wantDensity, wantExit, wantStation) {
    const style = strand.projectedWidth, weight = style?.weight?.(x, y) ?? 1;
    if (weight === 0) return null;
    const section = weight === 1 ? strand : style.fade ?
      { ...strand, opacity: strand.opacity * weight, tau: strand.tau * weight } :
      { ...strand, radius: strand.radius * weight };
    const ray = rayAt(x, y), dash = section.pattern?.dash;
    const hit = sample(section, ray, near, wantNormal, wantDensity || dash && !section.group, wantExit, wantStation);
    if (!hit || !dash) return hit;
    const site = section.pattern.coordinates(ray, hit.depth / ray.axial, x, y);
    const gain = section.pattern.opacity(site);
    if (gain === 0) return null;
    if (gain < 1) {
      if (section.group) hit.alpha *= gain;
      else {
        hit.density *= gain;
        hit.alpha = I.alpha(hit.density);
      }
    }
    return hit.alpha >= minimum ? hit : null;
  }

  return {tag,joinGroups,clipPlanes,emissionAt,lightingAt,isRow,carrier,spanShape,roundSpan,
    writeClips,timeWindow,timedCarrier,prepare,sample,sampleAt,specular,directional};
}

export function subdivision(G,I,kernel){
  const coordinates = [0, 1, 2], covariance = [4, 5, 6, 8, 9, 10];
  const defaults = Object.freeze({ pixels: .25, depthPixels: .25 });
  const dot=(a,b)=>G.curveDot([a[0],a[1],a[2]],[b[0],b[1],b[2]]);
  const distance=(a,b)=>I.distance(pack(a),pack(b));
  const mix=(a,b,t)=>xyz(I.mix(pack(a),pack(b),t));
  function prepare(value) {
    if (value === undefined || value === false) return;
    if (value === true) return defaults;
    if (!value || Object.getPrototypeOf(value) !== Object.prototype ||
        Object.keys(value).some(key => !(key === 'pixels' || key === 'depthPixels')))
      throw new TypeError('Curve subdivision needs a pixel budget, true, or false');
    const { pixels = defaults.pixels, depthPixels = pixels } = value;
    if (![pixels, depthPixels].every(n => typeof n==='number'&&I.budget(n)))
      throw new RangeError('Curve subdivision pixel budgets must be above zero and at most four');
    return { pixels, depthPixels };
  }

  function projector({ view, focal, near, ortho, artScale = 1 }, planes) {
    const artFocal = focal / artScale;
    const point = p => coordinates.map(i => view[i] * p[0] + view[i + 4] * p[1] + view[i + 8] * p[2] + view[i + 12]);
    const scale = z => artFocal / (ortho ? 1 : -z);
    function nearPlane(a, b, reach) {
      if (Math.min(-a[2], -b[2]) <= near + reach) return true;
      return planes.some(plane => {
        const width = reach * Math.hypot(plane[0], plane[1], plane[2]);
        const first = dot(a, plane) + plane[3], last = dot(b, plane) + plane[3];
        return Math.min(first, last) <= width && Math.max(first, last) >= -width;
      });
    }
    function compare(a, b) {
      return [Math.hypot(a[0] * scale(a[2]) - b[0] * scale(b[2]), a[1] * scale(a[2]) - b[1] * scale(b[2])),
        Math.abs(a[2] - b[2]) * Math.max(scale(a[2]), scale(b[2]))];
    }
    function sectionScale(a, b, reach) {
      if (ortho) return artFocal;
      const depth = Math.min(-a[2], -b[2]) - reach;
      const offset = Math.max(Math.hypot(a[0], a[1]), Math.hypot(b[0], b[1])) + reach;
      return artFocal / depth * Math.hypot(1, offset / depth);
    }
    return { point, compare, nearPlane, sectionScale };
  }

  function viewPlane(view, { at, normal, bias = 0 }) {
    const plane = coordinates.map(i => view[i] * normal[0] + view[i+4] * normal[1] + view[i+8] * normal[2]);
    return [...plane, I.viewOffset(pack(at),pack(normal),pack(plane),pack(view.slice(12,15)),bias)];
  }

  function sameValues(rows, stride, first, second) {
    if (!rows) return true;
    for (let k = 0; k < stride; k++)
      if ((rows[first * stride + k] ?? 0) !== (rows[second * stride + k] ?? 0)) return false;
    return true;
  }

  function compatible(world, a, b) {
    return a.strand === b.strand && a.tag === b.tag && a.color === b.color && a.flags === b.flags &&
      a.alpha === b.alpha && a.aspect === b.aspect && a.part === b.part && a.partition === b.partition &&
      Math.abs(a.end - b.begin) <= 1e-6 && distance(a.to, b.from) <= 1e-5 &&
      sameValues(world.curveMaterials, kernel.materialStride, a.index, b.index) &&
      sameValues(world.curveLighting, kernel.lightingStride, a.index, b.index) &&
      (world.curveShadows?.[a.index] ?? 0) === (world.curveShadows?.[b.index] ?? 0) &&
      (world.renderMetadata?.muteEmission?.[a.index] ?? 0) === (world.renderMetadata?.muteEmission?.[b.index] ?? 0);
  }

  function across(major, axis) {
    const along = dot(major, axis), perpendicular = major.map((value, i) => value - along * axis[i]);
    const length = Math.hypot(...perpendicular);
    return length > 1e-8 && perpendicular.map(value => value / length);
  }

  function apparentTilt(a, b) {
    return Math.sqrt(Math.max(0, 1 - Math.min(1, dot(a, b) ** 2)));
  }

  function frame(world, camera, settings, {
    data = world.data, positionAt, alphaAt, scaleAt, keep, partitionAt, planes = []
  } = {}) {
    const stations = world.curveStations;
    if (!settings || !stations?.length) return;
    const patternStride=16; // CurvePattern.stride
    const projection = projector(camera, planes.filter(plane => plane?.some(Boolean)));
    const hidden = new Set(), geometry = new Map();
    const stats = { sourceSpans: 0, retainedSpans: 0, removedSpans: 0,
      splits: { position: 0, depth: 0, profile: 0, length: 0, fold: 0, clip: 0 },
      maxAcceptedPosition: 0, maxAcceptedDepth: 0, maxAcceptedProfile: 0 };
    let run = [];
    const rig = world.anim?.rig;

    function visit(first, last) {
      if (first === last) return;
      const a = run[first], b = run[last], sample = run[(first + last) >> 1];
      const axis = b.to.map((v, i) => v - a.from[i]);
      const length = Math.hypot(...axis);
      const major = sample.major && length > 1e-7 && across(sample.major, axis.map(v => v / length));
      let reason = length <= 1e-7 || sample.major && !major ? 'fold' : undefined;
      let xy = 0, depth = 0, profile = 0, arc = 0, scale = 0, previous = 0;
      const from = a.cameraFrom, to = b.cameraTo, total = b.end - a.begin;
      if (!reason && projection.nearPlane(from, to, sample.reach)) reason = 'clip';
      for (let i = first; !reason && i <= last; i++) {
        const row = run[i];
        arc += 2 * row.half;
        const offset = row.to.map((v, k) => v - a.from[k]);
        const progress = dot(axis, offset) / (length * length);
        if (progress < previous - 1e-6 || progress > 1 + 1e-6) { reason = 'fold'; break; }
        previous = progress;
        const expected = mix(from, to, (row.end - a.begin) / total);
        if (-expected[2] <= camera.near) { reason = 'clip'; break; }
        const [screen, axial] = projection.compare(row.cameraTo, expected);
        xy = Math.max(xy, screen);
        depth = Math.max(depth, axial);
        const magnification = Math.max(projection.sectionScale(row.cameraFrom, row.cameraTo, row.reach),
          projection.sectionScale(expected, expected, sample.reach));
        scale = Math.max(scale, magnification);
        const twist = major ? apparentTilt(major, row.major) * (row.section === 2 ? 1 : 1 - row.aspect) : 0;
        profile = Math.max(profile, magnification * row.support *
          (Math.abs(row.radius - sample.radius) + Math.min(row.radius, sample.radius) * twist));
        if (depth > settings.depthPixels) reason = 'depth';
        else if (profile > settings.pixels) reason = 'profile';
        else if (xy + profile > settings.pixels) reason = 'position';
      }
      // A tight coil could fit inside the tolerance and still contribute much
      // more optical mass than its chord. Keep its authored travel in that case.
      if (!reason && !sample.group && (arc - length) * scale > settings.pixels) reason = 'length';
      if (reason) {
        stats.splits[reason]++;
        const middle = (first + last) >> 1;
        visit(first, middle);
        visit(middle + 1, last);
        return;
      }
      const section = major && { major, aspect:sample.aspect, flattened:sample.section === 2 };
      const carrier = kernel.carrier(a.from, b.to, sample.radius, section);
      const row = data.slice(a.index * 16, a.index * 16 + 16);
      row.set(carrier.center);
      for (const [i, slot] of covariance.entries()) row[slot] = carrier.covariance[i];
      row[12] = sample.radius;
      row[13] = carrier.half;
      geometry.set(a.index, { data:row, center:carrier.center, endIndex:b.index });
      for (let i = first + 1; i <= last; i++) hidden.add(run[i].index);
      stats.maxAcceptedPosition = Math.max(stats.maxAcceptedPosition, xy + profile);
      stats.maxAcceptedDepth = Math.max(stats.maxAcceptedDepth, depth);
      stats.maxAcceptedProfile = Math.max(stats.maxAcceptedProfile, profile);
    }

    function close() {
      if (run.length > 1) visit(0, run.length - 1);
      run = [];
    }
    function read(index) {
      const q = index * 16, at = index * kernel.stationStride, clips = index * kernel.clipStride;
      const strand = stations[at], begin = stations[at + 1], end = stations[at + 2];
      if (!strand || !(end > begin) || world.curveTiming?.[index * kernel.timingStride] ||
          world.curvePattern?.[index * patternStride] || [3,4,5,9,10,11].some(k => world.curveClips?.[clips + k])) return;
      const shape = kernel.spanShape(data, q, scaleAt?.(index) ?? 1);
      if (!shape) return;
      const center = positionAt?.(index) ?? data.subarray(q, q + 3);
      const axis = dot(shape.axis, stations.subarray(at + 4, at + 7)) < 0 ? shape.axis.map(v => -v) : shape.axis;
      const from = axis.map((v, i) => center[i] - shape.half * v), to = axis.map((v, i) => center[i] + shape.half * v);
      const cameraFrom = projection.point(from), cameraTo = projection.point(to);
      const reach = shape.radius * shape.support;
      if (projection.nearPlane(cameraFrom, cameraTo, reach)) return;
      return { ...shape, index, strand, begin, end, from, to, cameraFrom, cameraTo, reach,
        alpha:alphaAt?.(index) ?? data[q + 3], tag:data[q + 15], color:data[q + 7], flags:data[q + 11],
        aspect:shape.major ? data[q + 14] : 1, partition:partitionAt?.(index), part:rig?.free?.[index] ? 0 : rig?.bid?.[index] ?? 0 };
    }

    for (let index = 0; index < world.count; index++) {
      const q = index * 16;
      if (keep && !keep(index) || !kernel.isRow(data, q) || (alphaAt?.(index) ?? data[q + 3]) <= 0) {
        close();
        continue;
      }
      stats.sourceSpans++;
      const row = read(index);
      if (!row || run.length && !compatible(world, run.at(-1), row)) close();
      if (row) run.push(row);
    }
    close();
    stats.removedSpans = hidden.size;
    stats.retainedSpans = stats.sourceSpans - stats.removedSpans;
    return { hidden, geometry, stats };
  }


  return {prepare,frame,viewPlane};
}

export function installCurve({provide,ink,original}){
  const G=ink('splats_curve'),I=ink('splats_strands'),render=curve(G,I);
  const {materialStride,lightingStride,stationStride,clipStride,timingStride}=original('KIT.curveSplats.renderKernel');
  const sub=subdivision(G,I,{materialStride,lightingStride,stationStride,clipStride,timingStride,...render});
  for(const [key,fn] of Object.entries(render))provide('KIT.curveSplats.renderKernel.'+key,fn);
  for(const [key,fn] of Object.entries(sub))provide('KIT.curveSplats.subdivision.'+key,fn);
}
