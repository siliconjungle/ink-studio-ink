// Chart and sculpt callbacks adapted from Studio kit/p02-curve-splats.js.
import {point as pack,xyz} from './geometry-values.mjs';
export function strokes(I,surface){
  const distance=(a,b)=>I.distance(pack(a),pack(b));
  const coordinateLimit = 1e5, segmentLimit = 60000;
  const array = value => Array.isArray(value) || ArrayBuffer.isView(value) && !(value instanceof DataView);
  const finite = (value, min, max) => typeof value==='number'&&I.finite(value,min,max);
  const point = value => array(value) && value.length === 3 && Array.from(value).every(n => finite(n, -coordinateLimit, coordinateLimit));
  const label = value => typeof value === 'string' && value.length > 0 && value.length <= 128;
  function check(condition, message) {
    if (!condition) throw new RangeError('Curve splats: ' + message);
  }
  const mix=I.scalar;
  const sameValue = (a, b) => Array.isArray(a) ? a.every((value, i) => value === b[i]) : a === b;

  function track(value, name, read, isConstant, interpolate, mode = 'linear') {
    if (isConstant(value)) {
      const constant = read(value);
      return { sample: () => constant };
    }
    if (typeof value === 'function') return { sample: at => read(value(at)), varying: true };
    const step = (value?.interpolation ?? mode) === 'step';
    check(step || (value?.interpolation ?? mode) === 'linear', 'invalid ' + name + ' interpolation');
    let rows = Array.isArray(value) ? value : value?.keys;
    if (value?.samples !== undefined) {
      const samples = value.samples;
      check(rows === undefined && Array.isArray(samples) && samples.length >= 2 && samples.length <= 512,
        'expected two to 512 painted ' + name + ' samples');
      rows = Array.from(samples, (v, i) => [i / (samples.length - 1), v]);
    }
    check(Array.isArray(rows) && rows.length > 0 && rows.length <= 512, 'expected up to 512 ' + name + ' keys');
    const keys = Array.from(rows, (row, i) => {
      check(Array.isArray(row) && row.length === 2 && finite(row[0], 0, 1) &&
        (i === 0 || row[0] > rows[i - 1][0]), name + ' keys need increasing positions from zero to one');
      return [row[0], read(row[1])];
    });
    function sample({ u }) {
      if (u <= keys[0][0]) return keys[0][1];
      if (u >= keys.at(-1)[0]) return keys.at(-1)[1];
      let first = 0, last = keys.length - 1;
      while (last - first > 1) {
        const middle = (first + last) >> 1;
        if (keys[middle][0] > u) last = middle;
        else first = middle;
      }
      const [a, x] = keys[first], [b, y] = keys[last];
      return step ? x : interpolate(x, y, I.fraction(u,a,b));
    }
    return { sample, keys, step, varying: keys.some(([, v]) => !sameValue(v, keys[0][1])) };
  }

  function channel(value, name, min, max) {
    return track(value, name, n => {
      check(finite(n, min, max), 'invalid ' + name + ' value');
      return n;
    }, n => typeof n === 'number', mix);
  }

  function profileStops(channels, resolution) {
    if (!channels.some(p => p?.varying)) return [];
    const stops = new Set(channels.some(profile => profile?.varying && !profile.step) ?
      Array.from({ length: resolution - 1 }, (_, i) => (i + 1) / resolution) : []);
    for (const [i, profile] of channels.entries()) {
      if (!profile?.varying || !profile.keys) continue;
      for (const [j, [u, v]] of profile.keys.entries()) {
        if (u > 0 && u < 1) stops.add(u);
        if (!j || profile.step) continue;
        const [from, previous] = profile.keys[j - 1];
        if (sameValue(v, previous)) continue;
        const steps = i === 2 ? Math.ceil(Math.abs(v - previous) / (Math.PI / 12)) : 8;
        for (let k = 1; k < steps; k++) stops.add(from + (u - from) * k / steps);
        check(stops.size <= segmentLimit, 'profile exceeds the segment budget');
      }
    }
    return [...stops].sort((a, b) => a - b);
  }

  function surfaceChart(input, id = 'surface') {
    if (typeof input?.samplePointNormal === 'function' || typeof input?.sample === 'function') return input;
    const { kind, ...settings } = input ?? {};
    check(['plane', 'cylinder', 'mobius', 'kleinBottle', 'helicoid', 'catenoid'].includes(kind),
      'expected a surface chart sampler or native chart definition');
    return surface[kind]({ id, ...settings });
  }

  function surfacePath({ chart: input, points: controls, id, coordinates = 'canonical', closed = false,
    lift = 0, inset = 0, tolerance = .001, profileSamples = 64 } = {}) {
    const chart = surfaceChart(input);
    const stroke = id ?? chart.id ?? 'surface';
    check(label(stroke) && ['canonical', 'lifted'].includes(coordinates) && typeof closed === 'boolean' &&
      finite(tolerance, 1e-6, 100) && Number.isSafeInteger(profileSamples) && profileSamples >= 8 && profileSamples <= 1024 &&
      Array.isArray(controls) && controls.length >= 2 && controls.length <= segmentLimit + 1,
      'invalid surface stroke ID, coordinate mode or sampling settings');
    const topology = chart.topology ?? surface.topology({
      u: chart.periodicU ? 'periodic' : 'open', v: chart.periodicV ? 'periodic' : 'open'
    });
    const canonical = coordinates === 'canonical', route = [];
    for (const uv of controls) {
      check(topology.contains(uv) && (!canonical || uv.every(n => finite(n, 0, 1))),
        'surface stroke points must be finite UVs within the open chart axes');
      const previous = route.at(-1);
      const at = canonical && previous ? topology.liftNear(uv, previous) : uv.slice();
      if (!previous || at.some((value, i) => value !== previous[i])) route.push(at);
    }
    if (closed && route.length > 1) {
      const end = topology.liftNear(topology.canonical(route[0]).uv, route.at(-1));
      if (end.some((value, i) => value !== route.at(-1)[i])) route.push(end);
    }
    check(route.length >= 2, 'surface stroke must travel along the chart');

    const read = chart.samplePointNormal ?? chart.sample;
    let queries = 0;
    function station(uv) {
      check(++queries <= segmentLimit * 4, 'surface stroke exceeds the sampling budget');
      const { p, n } = read.call(chart, uv) ?? {};
      check(point(p) && point(n) && I.nonzero(pack(n)), 'surface chart must return a finite point and nonzero normal');
      return { uv, p: Array.from(p), n: xyz(I.unit(pack(n),pack([0,1,0]))) };
    }
    const stations = [station(route[0])];
    const between = (a, b, fraction) => station(a.uv.map((value, i) => mix(value, b.uv[i], fraction)));
    function follow(a, b, depth) {
      const m = between(a, b, .5);
      // The UV bound also prevents several laps from aliasing to a short XYZ chord.
      if(I.refine(a.uv[0]-b.uv[0],a.uv[1]-b.uv[1],pack(a.p),pack(b.p),pack(m.p),pack(a.n),pack(b.n),tolerance)){
        check(depth < 24, 'surface chart cannot resolve the stroke continuously');
        follow(a, m, depth + 1);
        follow(m, b, depth + 1);
        return;
      }
      check(stations.length <= segmentLimit, 'surface stroke exceeds the station budget');
      stations.push(b);
    }
    for (const uv of route.slice(1)) follow(stations.at(-1), station(uv), 0);

    const metric = [0];
    for (let i = 1; i < stations.length; i++) metric.push(metric.at(-1) + distance(stations[i - 1].p, stations[i].p));
    const total = metric.at(-1);
    check(total > 1e-7, 'surface stroke must have nonzero arc length');
    const rise = channel(lift, 'surface lift', 0, 100), recess = channel(inset, 'surface inset', 0, 100);
    const cuts = profileStops([rise, recess], profileSamples);
    const result = { id: stroke, points: [], uvs: [], normals: [], offsets: [], closed };
    function append({ uv, p, n }, distance) {
      check(result.points.length <= segmentLimit, 'surface stroke exceeds the station budget');
      const sample = { id: stroke, point: p.slice(), normal: n.slice(), uv: uv.slice(), distance, u: distance / total };
      const offset = rise.sample(sample) - recess.sample(sample);
      const shifted = xyz(I.offset(pack(p),pack(n),offset));
      check(point(shifted), 'surface stroke exceeds the world coordinate budget');
      result.points.push(shifted);
      result.uvs.push(uv);
      result.normals.push(n);
      result.offsets.push(offset);
    }
    append(stations[0], 0);
    for (let i = 1, k = 0; i < stations.length; i++) {
      const from = metric[i - 1] / total, to = metric[i] / total;
      while (cuts[k] <= from + 1e-12) k++;
      while (cuts[k] < to - 1e-12) {
        const u = cuts[k++];
        append(between(stations[i - 1], stations[i], I.fraction(u,from,to)), u * total);
      }
      append(stations[i], metric[i]);
    }
    if (closed) {
      check(distance(result.points[0], result.points.at(-1)) <= 1e-6,
        'closed surface stroke must meet at the same offset and side of its chart');
      result.points[result.points.length - 1] = result.points[0].slice();
    }
    return result;
  }

  function carve(sculpt, host, grooves, options = {}) {
    check(typeof sculpt?.tube === 'function' && typeof sculpt?.join === 'function' && typeof host?.sd === 'function' &&
      Array.isArray(grooves) && grooves.length && grooves.length <= 1024,
      'grooves need a sculpt, a held host solid and a bounded list of strokes');
    let segments = 0;
    const plans = grooves.map(({ source, radius = .05 }) => {
      check(finite(radius, 1e-5, 100), 'invalid groove radius');
      const { points } = surfacePath(source);
      segments += points.length - 1;
      check(segments <= segmentLimit, 'grooves exceed the segment budget');
      return { points, radius };
    });
    const cutters = plans.map(({ points, radius }) => sculpt.tube(points, radius, radius, host.mat, { hold: true }));
    return sculpt.join('cut', host, cutters, {
      res: host.res, tag: host.tag, objectId: host.renderOwner, target: host.renderTarget, mask: true, r: 0, ...options
    });
  }

  return {surfacePath,carve,surfaceChart,track,channel,profileStops,sameValue};
}
