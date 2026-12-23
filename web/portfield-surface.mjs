import {freeze} from './portfield-data.mjs';
import {hash,array,xyz} from './portfield-sample.mjs';
const point3=([x,y,z=0])=>({x,y,z});
/* Internal binary min-heap shared by bounded procedural searches. */
class ProceduralHeap {
  constructor(before) {
    this.items = [];
    this.before = before;
  }

  get size() {
    return this.items.length;
  }

  peek() {
    return this.items[0];
  }

  push(value) {
    const { items, before } = this;
    let i = items.length;
    items.push(value);
    while (i > 0) {
      const parent = (i - 1) >>> 1;
      if (!before(value, items[parent])) break;
      items[i] = items[parent];
      i = parent;
    }
    items[i] = value;
  }

  pop() {
    const { items, before } = this;
    const first = items[0],
      last = items.pop();
    if (!items.length) return first;
    let i = 0;
    for (;;) {
      let child = i * 2 + 1;
      if (child >= items.length) break;
      if (child + 1 < items.length && before(items[child + 1], items[child])) child++;
      if (!before(items[child], last)) break;
      items[i] = items[child];
      i = child;
    }
    items[i] = last;
    return first;
  }
}

export function installSurface({ink,provide}){
  const I=ink('portfield_surface'),S=ink('portfield_sample');
  const binary=fn=>(a,b)=>array(fn(xyz(a),xyz(b)));
  const V={len:a=>S.length3(xyz(a)),dist:(a,b)=>S.dist(xyz(a),xyz(b)),add:binary(I.add),sub:binary(S.sub),
    cross:binary(S.cross),mul:(a,k)=>array(I.mul(xyz(a),k)),norm:binary(I.norm),
    mad:(a,b,k)=>array(I.mad(xyz(a),xyz(b),k)),dot:(a,b)=>I.dot(xyz(a),xyz(b))};
  const tangent=binary(I.tangent),transport=(v,a,b)=>array(I.transport(xyz(v),xyz(a),xyz(b)));
  const buffer = value => Array.isArray(value) || ArrayBuffer.isView(value) && !(value instanceof DataView);
  const inRange = (value, min, max) => Number.isFinite(value) && value >= min && value <= max;
  const integer = (value, min, max) => Number.isSafeInteger(value) && value >= min && value <= max;

  function bakeSurfacePaint(geometry, marks, { maxTraversals = 12000000 } = {}) {
    const { positions, indices } = geometry ?? {};
    const vertices = positions?.length / 3, triangles = indices?.length / 3;
    if (!buffer(positions) || !integer(vertices, 3, 200000) ||
        !buffer(indices) || !integer(triangles, 1, 262144) ||
        !Array.isArray(marks) || marks.length > 4096 || !integer(maxTraversals, 1, 40000000))
      throw new RangeError('Surface paint needs a bounded indexed mesh, marks and traversal budget');
    for (const coordinate of positions) if (!inRange(coordinate, -1e6, 1e6))
      throw new RangeError('Surface paint positions must be finite XYZ triples');
    for (const vertex of indices) if (!integer(vertex, 0, vertices - 1))
      throw new RangeError('Surface paint indices must reference existing vertices');
    const brushes = Array.from(marks, mark => {
      const { triangle, weights, sigma, direction = [1, 0, 0], color, opacity = 1 } = mark ?? {};
      if (!integer(triangle, 0, triangles - 1) || !Array.isArray(weights) || weights.length !== 3 ||
          !Array.from(weights).every(n => inRange(n, 0, 1)) ||
          Math.abs(weights[0] + weights[1] + weights[2] - 1) > 1e-6 ||
          !Array.isArray(sigma) || sigma.length !== 2 || !Array.from(sigma).every(n => inRange(n, 1e-6, 1000)) ||
          !Array.isArray(direction) || direction.length !== 3 ||
          !Array.from(direction).every(n => inRange(n, -1e6, 1e6)) || V.len(direction) < 1e-9 ||
          !integer(color, 0, 0xffffff) || !inRange(opacity, 0, 1))
        throw new RangeError('Surface paint marks need a triangle, barycentric weights, sigma, direction, RGB24 and opacity');
      return { triangle, weights, sigma, direction, color, opacity };
    });

    const cornerTints = new Float32Array(indices.length * 4);
    const work = { marks: brushes.length, paintedVertices: 0, traversals: 0 };
    if (!brushes.some(mark => mark.opacity)) return { cornerTints, tintBlend: 'alpha-blend', work };
    const points = Array.from({ length: vertices }, (_, i) => Array.from(positions.slice(i * 3, i * 3 + 3)));
    const normals = points.map(() => [0, 0, 0]);
    const neighbors = points.map(() => new Set());
    const faceNormal = (a, b, c) => V.cross(V.sub(points[b], points[a]), V.sub(points[c], points[a]));
    for (let i = 0; i < indices.length; i += 3) {
      const a = indices[i], b = indices[i + 1], c = indices[i + 2];
      const area = faceNormal(a, b, c);
      if (V.len(area) < 1e-18) continue;
      normals[a] = V.add(normals[a], area);
      normals[b] = V.add(normals[b], area);
      normals[c] = V.add(normals[c], area);
      neighbors[a].add(b).add(c);
      neighbors[b].add(a).add(c);
      neighbors[c].add(a).add(b);
    }
    for (let i = 0; i < vertices; i++) {
      const length = V.len(normals[i]);
      normals[i] = length > 0 ? V.mul(normals[i], 1 / length) : [0, 1, 0];
    }
    const adjacent = neighbors.map((verts, a) => Array.from(verts, b => {
      const delta = V.sub(points[b], points[a]);
      const distance = V.len(delta);
      const normal = V.norm(V.add(normals[a], normals[b]), normals[a]);
      const alongSurface = V.mad(delta, normal, -V.dot(delta, normal));
      const length = V.len(alongSurface);
      const step = length > 1e-12 ? V.mul(alongSurface, distance / length) : delta;
      return { vertex: b, distance, normal, step };
    }));
    const pigments = new Float32Array(vertices * 4);
    const distances = new Float64Array(vertices), stamps = new Uint32Array(vertices);
    const heap = new ProceduralHeap((a, b) => a.distance < b.distance ||
      a.distance === b.distance && a.vertex < b.vertex);


    for (const [index, brush] of brushes.entries()) {
      const { triangle, weights, sigma, direction, color, opacity } = brush;
      if (!opacity) continue;
      const stamp = index + 1, widest = Math.max(...sigma);
      const [a, b, c] = Array.from(indices.slice(triangle * 3, triangle * 3 + 3));
      const area = faceNormal(a, b, c), length = V.len(area);
      if (length < 1e-18) throw new RangeError('Surface paint cannot anchor to a degenerate triangle');
      const normal = V.mul(area, 1 / length), axis = tangent(direction, normal);
      const lateral = V.cross(normal, axis);
      const origin = V.add(V.add(V.mul(points[a], weights[0]), V.mul(points[b], weights[1])), V.mul(points[c], weights[2]));
      const rgb = [color >> 16, (color >> 8) & 255, color & 255].map(value => value / 255);
      for (const vertex of [a, b, c]) {
        const offset = V.sub(points[vertex], origin), distance = V.len(offset);
        if (distance >= 3 * widest) continue;
        stamps[vertex] = stamp;
        distances[vertex] = distance;
        heap.push({ vertex, distance, u: V.dot(offset, axis), v: V.dot(offset, lateral),
          axis: transport(axis, normal, normals[vertex]) });
      }
      while (heap.size) {
        const current = heap.pop(), from = current.vertex;
        if (current.distance !== distances[from]) continue;
        // Unfold the shortest connected path in the transported brush frame.
        // Geodesic distance also fences paths that curve back towards the mark.
        const radius = I.radius(current.distance,widest,current.u,current.v,...sigma);
        if (radius < 3) {
          const at = from * 4, alpha = I.opacity(radius,opacity);
          if (!pigments[at + 3]) work.paintedVertices++;
          for (let i = 0; i < 3; i++) pigments[at + i] = I.tint(alpha,rgb[i],pigments[at+i]);
          pigments[at + 3] = I.tint(alpha,1,pigments[at+3]);
        }
        for (const link of adjacent[from]) {
          if (++work.traversals > maxTraversals) throw new RangeError('Surface paint exceeds its traversal budget');
          const vertex = link.vertex, distance = current.distance + link.distance;
          if (distance >= 3 * widest || stamps[vertex] === stamp && distances[vertex] <= distance) continue;
          stamps[vertex] = stamp;
          distances[vertex] = distance;
          const axis = transport(current.axis, normals[from], link.normal);
          heap.push({ vertex, distance, u: current.u + V.dot(link.step, axis),
            v: current.v + V.dot(link.step, V.cross(link.normal, axis)),
            axis: transport(axis, link.normal, normals[vertex]) });
        }
      }
    }
    for (let i = 0; i < indices.length; i++) {
      const at = indices[i] * 4;
      cornerTints.set(pigments.subarray(at, at + 4), i * 4);
    }
    return { cornerTints, tintBlend: 'alpha-blend', work };
  }

  const finite = n => Number.isFinite(n) && Math.abs(n) <= 1e6,
    budget = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
  const within = (point, size) => point.every((value, i) => Number.isFinite(value) && value >= 0 && value <= size[i]);

  function poisson(spec = {}) {
    const {
      bounds, radius, minRadius = radius, maxRadius = radius,
      mask, seed = 0, attempts = 30, maxPoints = 10000,
      maxTrials = 1000000, maxChecks = 5000000, seeds = [], reseed = 0
    } = spec;
    const dimensions = bounds?.min?.length,
      unit = spec.axisScale ?? new Array(dimensions === 3 ? 3 : 2).fill(1),
      vector = p => Array.isArray(p) && p.length === dimensions && p.every(finite),
      fixed = typeof radius === 'number';
    if (
      ![2, 3].includes(dimensions) || !vector(bounds.min) || !vector(bounds.max) ||
      bounds.min.some((x, i) => x >= bounds.max[i]) ||
      !vector(unit) || unit.some(scale => scale < 1e-6) ||
      ![minRadius, maxRadius].every(n => finite(n) && n >= 1e-7) || minRadius > maxRadius ||
      (fixed ? radius !== minRadius || radius !== maxRadius : typeof radius !== 'function') ||
      (mask !== undefined && typeof mask !== 'function') ||
      !Number.isSafeInteger(seed) || !budget(maxPoints, 1, 100000) || !budget(attempts, 1, 256) ||
      !budget(maxTrials, 1, 10000000) || !budget(maxChecks, 1, 60000000) ||
      !budget(reseed, 0, 10000) || !Array.isArray(seeds) || seeds.length > maxPoints ||
      !seeds.every(vector)
    ) throw new Error('Invalid Poisson bounds, radii, seed points or work limits');

    const { min, max } = bounds,
      domain = max.map((x, i) => I.scale(x,min[i],unit[i])),
      cellSize = maxRadius,
      scale = point => point.map((value, i) => I.scale(value,min[i],unit[i])),
      unscale = point => point.map((value, i) => I.unscale(value,min[i],unit[i],max[i])),
      cells = new Map(),
      active = [],
      samples = [],
      key=hash(S,'bridson-poisson',seed),dice=()=>S.random(key,cursor++),
      work = { trials: 0, checks: 0, restarts: 0 },
      exhausted = Symbol('Poisson budget');
    if (domain.some(d => !Number.isFinite(d) || d / cellSize > 1e13))
      throw new Error('Poisson lattice exceeds its coordinate budget');

    let cursor=0;
    function insert(position, exact) {
      if (work.trials >= maxTrials) throw exhausted;
      work.trials++;
      if (!within(position, domain)) return false;
      const point = Object.freeze(exact ? exact.slice() : unscale(position));
      if (mask && !mask(point)) return false;
      const r = fixed ? radius : radius(point);
      if (!Number.isFinite(r) || r < minRadius || r > maxRadius) throw new Error('Sample radius is outside its declared bounds');
      const [x, y, z = 0] = position.map(t => Math.floor(t / cellSize)),
        depth = dimensions === 3 ? 1 : 0;
      for (let k = z - depth; k <= z + depth; k++)
        for (let j = y - 1; j <= y + 1; j++)
          for (let i = x - 1; i <= x + 1; i++) {
            const entries = cells.get(i + ':' + j + ':' + k);
            if (!entries) continue;
            for (const other of entries) {
              if (work.checks >= maxChecks) throw exhausted;
              work.checks++;
              if(I.gap(point3(position),point3(other.position),r,other.radius))return false;
            }
          }
      const key = x + ':' + y + ':' + z,
        record = { position, radius: r };
      if (!cells.has(key)) cells.set(key, []);
      cells.get(key).push(record);
      active.push(record);
      samples.push(Object.freeze({ point, radius: r }));
      return true;
    }

    function around(record) {
      const result=I.around(point3(record.position),minRadius,maxRadius,record.radius,dimensions,fixed,key,cursor);
      cursor+=dimensions+Number(!fixed);
      return array(result).slice(0,dimensions);
    }

    let status = 'complete';
    try {
      for (const point of seeds) {
        if (!insert(scale(point), point)) throw new Error('Poisson seed violates its bounds, mask or spacing');
      }
      if (!samples.length)
        for (let i = 0; i < attempts && !samples.length; i++) insert(domain.map(d => d * dice()));
      while (samples.length < maxPoints) {
        if (!active.length) {
          if (work.restarts >= reseed) break;
          work.restarts++;
          insert(domain.map(d => d * dice()));
          continue;
        }
        const index = Math.floor(dice() * active.length),
          record = active[index];
        let inserted = false;
        for (let i = 0; i < attempts && !inserted; i++) inserted = insert(around(record));
        if (!inserted) {
          active[index] = active[active.length - 1];
          active.pop();
        }
      }
      if (samples.length === maxPoints) status = 'point-limit';
    } catch (error) {
      if (error !== exhausted) throw error;
      status = 'budget';
    }
    return Object.freeze({ status, samples: Object.freeze(samples), work: Object.freeze(work) });
  }

  const coord = n => Number.isFinite(n) && Math.abs(n) <= 1e6,
    point = (p, dimension=3) => Array.isArray(p) && p.length === dimension && p.every(coord),
    limit = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max,
    squared = (a, b) => I.distance(point3(a),point3(b));

  function eliminate(input, {
    count, radius, weights, power = 8, progressive = false, maxChecks = 3000000
  } = {}) {
    const dimension = input?.[0]?.length;
    if (
      !Array.isArray(input) || !limit(input.length, 1, 100000) ||
      ![2, 3].includes(dimension) || !input.every(p => point(p, dimension)) ||
      !limit(count, 1, input.length) || (radius !== undefined && (!coord(radius) || radius < 1e-8)) ||
      !Number.isFinite(power) || power < 1 || power > 32 || typeof progressive !== 'boolean' ||
      (weights !== undefined && (!Array.isArray(weights) || weights.length !== input.length ||
        weights.some(w => !Number.isFinite(w) || w < 1e-6 || w > 1e6))) ||
      !limit(maxChecks, 1, 20000000)
    ) throw new Error('Sample elimination needs finite points, a target, optional positive weights and a work budget');
    const points = input.map(p => p.slice()),
      spans = Array.from({ length: dimension }, (_, axis) => {
        let low = Infinity, high = -Infinity;
        for (const p of points) {
          low = Math.min(low, p[axis]);
          high = Math.max(high, p[axis]);
        }
        return high - low;
      }).filter(n => n >= 1e-8),
      actual = Math.max(1, spans.length),
      measure = spans.reduce((product, n) => product * n, 1),
      range = n => I.range(radius??0,count,n,measure,actual),
      offsets = [-1, 0, 1].flatMap(x => [-1, 0, 1].flatMap(y => dimension === 2 ? [[x, y]] : [-1, 0, 1].map(z => [x, y, z]))),
      work = { comparisons: 0, removals: 0 };
    function pick(indices, target) {
      if (indices.length <= target) return indices;
      const r = range(target),
        r2 = r * r,
        grid = new Map(),
        records = [];
      for (const original of indices) {
        const p = points[original],
          cell = p.map(v => Math.floor(v / r)),
          sample = { original, p, neighbors: [], pressure: 0, version: 0, kept: true };
        for (const shift of offsets) {
          const key = cell.map((v, i) => v + shift[i]).join(':');
          for (const other of grid.get(key) ?? []) {
            if (++work.comparisons > maxChecks) throw new Error('Sample elimination exceeds its comparison budget');
            const d2 = squared(p, other.p);
            if (d2 >= r2) continue;
            const cost = I.eliminate(d2,r,power);
            sample.neighbors.push({ other, cost });
            other.neighbors.push({ other: sample, cost });
            sample.pressure += cost;
            other.pressure += cost;
          }
        }
        const key = cell.join(':');
        if (!grid.has(key)) grid.set(key, []);
        grid.get(key).push(sample);
        records.push(sample);
      }
      const queue = new ProceduralHeap((a, b) => a.score > b.score || (a.score === b.score && a.sample.original > b.sample.original));
      function register(sample) {
        queue.push({
          sample,
          score: sample.pressure / (weights?.[sample.original] ?? 1),
          version: sample.version
        });
      }
      for (const sample of records) register(sample);
      for (let live = records.length; live > target;) {
        const { sample, version } = queue.pop();
        if (!sample.kept || version !== sample.version) continue;
        sample.kept = false;
        live--;
        work.removals++;
        for (const { other, cost } of sample.neighbors) {
          if (!other.kept) continue;
          other.pressure = I.subtract(other.pressure,cost);
          other.version++;
          register(other);
        }
      }
      return records.filter(sample => sample.kept).map(sample => sample.original);
    }
    const chosen = pick(points.map((_, i) => i), count),
      levels = [count];
    let indices = chosen;
    if (progressive) {
      const strata = [];
      while (indices.length > 1) {
        const finer = pick(indices, Math.ceil(indices.length / 2)),
          kept = new Set(finer);
        strata.push(indices.filter(i => !kept.has(i)));
        indices = finer;
        levels.push(indices.length);
      }
      indices = indices.concat(...strata.reverse());
    }
    return freeze({ indices, points: indices.map(i => points[i]), levels: levels.reverse(), work });
  }

  function geodesicSpacing(points, links, { distance, candidates, maxTraversals = 3000000 } = {}) {
    const n = points?.length;
    if (
      !Array.isArray(points) || !limit(n, 1, 200000) || !points.every(p=>point(p)) ||
      !Array.isArray(links) || links.length > 1000000 ||
      !Number.isFinite(distance) || distance < 0 || !limit(maxTraversals, 1, 20000000) ||
      (candidates !== undefined && (!Array.isArray(candidates) || candidates.length > n || candidates.some(i => !limit(i, 0, n - 1))))
    ) throw new Error('Geodesic spacing needs points, surface links, separation and a work budget');
    const adjacent = points.map(() => []),
      orders = candidates ?? points.map((_, i) => i);
    for (const link of links) {
      if (!Array.isArray(link) || link.length < 2 || link.length > 3 ||
        !limit(link[0], 0, n - 1) || !limit(link[1], 0, n - 1) || link[0] === link[1])
        throw new Error('Surface links need two distinct point indices');
      const [a, b, length = V.dist(points[link[0]], points[link[1]])] = link;
      if (!Number.isFinite(length) || length < 0) throw new Error('Surface link cost must be finite and nonnegative');
      adjacent[a].push({ cell:b,cost:length });
      adjacent[b].push({ cell:a,cost:length });
    }
    const {indices,traversals}=ink('portfield_graph').geodesic(adjacent,orders,distance,maxTraversals);
    if(traversals>maxTraversals)throw new Error('Geodesic spacing exceeds its traversal budget');
    return freeze({indices,work:{traversals}});
  }
  provide('KIT.procedural.sampling.geodesicSpacing',geodesicSpacing);
  for(const [key,fn] of Object.entries({bakeSurfacePaint,poisson,eliminate}))
    provide('KIT.procedural.sampling.'+key,fn,{partial:true});
}
