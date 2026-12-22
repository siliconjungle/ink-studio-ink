// The gradient table belongs to the seed, and every sample uses its own
// coordinates. No mutable random stream depends on chunk traversal order.
export function noise(I){
  function options(dimension,seed){
    if(!Number.isSafeInteger(dimension)||dimension<2||dimension>4||
      !Number.isSafeInteger(seed)||Math.abs(seed)>4294967295)
      throw Error('Noise needs two to four dimensions and a 32-bit seed');
    return I.lattice(seed>>>0,dimension);
  }
  function coordinates(point, dimension) {
    if (point.length !== dimension || point.some(n => !Number.isFinite(n) || Math.abs(n) > 1e12))
      throw new Error('Noise needs finite coordinates matching its dimension');
  }
  function api(dimension,compute){
    function sample(...p){coordinates(p,dimension);return compute(p);}
    return Object.freeze({dimension,value:(...p)=>sample(...p).value,sample,gradient:(...p)=>sample(...p).gradient});
  }
  function simplex({dimension=3,seed=0}={}){
    const table=options(dimension,seed);
    return api(dimension,p=>I.simplex(table,p));
  }
  function periodic({ dimension = 3, seed = 0, periods } = {}) {
    const gradient = options(dimension, seed),
      repeat = periods === undefined ? new Array(dimension).fill(null) : periods;
    if (
      !Array.isArray(repeat) || repeat.length !== dimension ||
      repeat.some(n => n !== null && (!Number.isSafeInteger(n) || n < 1 || n > 1000000000))
    ) throw new Error('Periodic lattice needs positive integer periods or null per axis');
    const axisPeriods=repeat.map(p=>p??0);
    return api(dimension,p=>I.periodic(gradient,p,axisPeriods));
  }
  return {simplex,periodic};
}

export function basins(I,{V,procedural:A}) {
  function parameters(raw = {}) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('Basins need configuration');
    const p = Object.assign({ level: -0.18, depth: 0.55, shore: 0.45 }, A.data.clone(raw));
    if (
      !['level', 'depth', 'shore'].every(k => Number.isFinite(p[k])) ||
      Math.abs(p.level) > 24 ||
      p.depth < 0.05 ||
      p.depth > 12 ||
      p.shore < 0.08 ||
      p.shore > 8
    )
      throw new Error('Basins need a finite level, depth .05..12 and shore .08..8');
    return A.data.freeze(p);
  }
  function surface(base, mask, raw) {
    const p = parameters(raw);
    if (
      !base ||
      typeof base.height !== 'function' ||
      typeof base.normal !== 'function' ||
      typeof base.inside !== 'function' ||
      ![base.bounds?.min, base.bounds?.max].every(
        v => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite)
      ) ||
      base.bounds.min.some((v, i) => v > base.bounds.max[i]) ||
      (base.slopeBound !== undefined && (!Number.isFinite(base.slopeBound) || base.slopeBound < 0)) ||
      typeof mask !== 'function'
    )
      throw new Error('Basins need a bounded height carrier and signed mask distance');
    function sample(x, z) {
      if (!Number.isFinite(x) || !Number.isFinite(z)) throw new Error('Basin queries need finite XZ coordinates');
      const d = mask(x, z),
        h = base.height(x, z);
      if ((!Number.isFinite(d) && d !== Infinity) || !Number.isFinite(h))
        throw new Error('Basin masks and heights must be finite (an empty mask may return Infinity)');
      if(d===Infinity)return {height:h,raw:h,distance:d,wet:false,affected:false};
      return I.basin(h,d,p.level,p.shore,p.depth);
    }
    const height = (x, z) => sample(x, z).height,
      normal = (x, z) => {
        const e = 0.002;
        return V.norm([height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e)]);
      },
      bound =
        (base.slopeBound || 0) +
        (1.5 * (Math.max(Math.abs(base.bounds.min[1] - p.level), Math.abs(base.bounds.max[1] - p.level)) + p.depth)) /
          p.shore;
    return {
      base,
      parameters: p,
      height,
      normal,
      sample,
      inside: base.inside,
      slopeBound: bound,
      distanceScale: () => 1 / Math.sqrt(1 + bound * bound),
      minimumDistanceScale: 1 / Math.sqrt(1 + bound * bound),
      bounds: {
        min: [base.bounds.min[0], Math.min(base.bounds.min[1], p.level - p.depth), base.bounds.min[2]],
        max: base.bounds.max.slice()
      }
    };
  }
  return {parameters,surface};
}

export function biomes(I,K){
  const pointIndex=(...args)=>K.procedural.spatial.pointIndex(...args);
  const finite = Number.isFinite;
  const name = value => typeof value === 'string' && value.trim().length > 0;
  const vector = value => Array.isArray(value) && value.length === 3 &&
    finite(value[0]) && finite(value[1]) && finite(value[2]);
  const compareIds = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const zero = Object.freeze([0, 0, 0]);
  const empty = Object.freeze({});
  const dryMedium = (kind, id = null) => Object.freeze({ kind, id, surface: null, depth: 0, current: zero });
  const air = dryMedium('air');
  const rock = dryMedium('solid');

  function compileRows(rows, type, prepare) {
    if (!Array.isArray(rows)) throw new TypeError('Biome ' + type + ' must be an array');
    const ids = new Set();
    return pointIndex(Array.from(rows, raw => {
      const id = raw?.id;
      if (!name(id) || ids.has(id)) throw new TypeError('Biome ' + type + ' need unique nonempty IDs');
      ids.add(id);
      if (!vector(raw.bounds?.min) || !vector(raw.bounds?.max))
        throw new TypeError('Biome ' + type + ' need finite XYZ bounds');
      return { id, bounds: raw.bounds, ...prepare(raw) };
    }));
  }

  const validWeight = weight => finite(weight) && weight >= 0 && weight <= 1;
  const optionalField = field => field === undefined || typeof field === 'function';

  function create({ fallback = 'default', regions = [], media = [], solid, conditions } = {}) {
    if (!name(fallback) || !optionalField(solid) || !optionalField(conditions))
      throw new TypeError('Biomes need a fallback ID and optional solid and conditions samplers');
    const regionIndex = compileRows(regions, 'regions', ({ id, biome = id, weight = 1 }) => {
      if (!name(biome) || !(typeof weight === 'function' || validWeight(weight)))
        throw new TypeError('Biome regions need a biome ID and weight in [0, 1] or a weight sampler');
      return { biome, weight };
    });
    const mediumIndex = compileRows(media, 'media', ({ id, kind, priority = 0, sdf, surface, surfaceAt, current }) => {
      if ((kind !== 'air' && kind !== 'water') || !Number.isSafeInteger(priority) || !optionalField(sdf))
        throw new TypeError('Biome media need an air or water kind, integer priority and optional SDF');
      if (kind === 'air') {
        if (surface !== undefined || surfaceAt !== undefined || current !== undefined)
          throw new TypeError('Only water has a surface and current');
        return { priority, sdf, fixed: dryMedium(kind, id) };
      }
      if (!(surfaceAt === undefined ? typeof surface === 'function' || finite(surface) :
        typeof surfaceAt === 'function' && surface === undefined) ||
          !(optionalField(current) || vector(current)))
        throw new TypeError('Biome water needs a finite surface height and optional XYZ current');
      return { priority, sdf, surface, surfaceAt, current: vector(current) ? Object.freeze(current.slice()) : current ?? zero };
    });

    function pointAt(x, y, z, time) {
      if (!finite(x) || !finite(y) || !finite(z) || !finite(time))
        throw new RangeError('Biome queries need finite XYZ coordinates and time');
      return [x, y, z];
    }

    function inside(sdf, x, y, z, time) {
      const distance = sdf(x, y, z, time);
      if (!finite(distance)) throw new RangeError('Biome SDF samples must be finite');
      return distance < 0;
    }

    function resolveMedium(point, time) {
      const [x, y, z] = point;
      if (solid && inside(solid, x, y, z, time)) return rock;
      let winner, surfaceY;
      mediumIndex(point, row => {
        const { id, priority, sdf, fixed, surface, surfaceAt } = row;
        if (sdf && !inside(sdf, x, y, z, time)) return;
        let height = null;
        if (!fixed) {
          height = surfaceAt ? surfaceAt(x, y, z, time) : typeof surface === 'function' ? surface(x, z, time) : surface;
          if (!finite(height)) throw new RangeError('Biome water surface samples must be finite');
          if (y >= height) return;
        }
        if (winner && (priority < winner.priority || (priority === winner.priority && id > winner.id))) return;
        winner = row;
        surfaceY = height;
      });
      if (!winner) return air;
      if (winner.fixed) return winner.fixed;
      const { id, current } = winner;
      const depth = surfaceY - y;
      if (!finite(depth)) throw new RangeError('Biome water depth must be finite');
      let flow = current;
      if (typeof current === 'function') {
        flow = current(x, y, z, time);
        if (!vector(flow)) throw new RangeError('Biome water current samples must be finite XYZ vectors');
        flow = Object.freeze(flow.slice());
      }
      return Object.freeze({ kind: 'water', id, surface: surfaceY, depth, current: flow });
    }

    function mediumAt(x, y, z, time = 0) {
      return resolveMedium(pointAt(x, y, z, time), time);
    }

    function evaluate(x, y, z, time, trace) {
      const point = pointAt(x, y, z, time);
      const medium = resolveMedium(point, time);
      let local = empty;
      if (conditions) {
        const values = conditions(x, y, z, time, medium);
        if (values != null) {
          if (typeof values !== 'object' || Array.isArray(values))
            throw new TypeError('Biome conditions must be a record of finite scalar samples');
          const snapshot = { ...values };
          if (!Object.values(snapshot).every(finite))
            throw new TypeError('Biome conditions must be a record of finite scalar samples');
          local = Object.freeze(snapshot);
        }
      }

      const byBiome = new Map(), regions = trace ? [] : null;
      regionIndex(point, ({ id, biome, weight }) => {
        const value = typeof weight === 'function' ? weight(x, y, z, time, local, medium) : weight;
        if (!validWeight(value)) throw new RangeError('Biome weight samples must be in [0, 1]');
        if (value > (byBiome.get(biome) ?? 0)) byBiome.set(biome, value);
        if (trace) regions.push({ id, biome, weight: value });
      });
      const entries = [...byBiome].sort(([a], [b]) => compareIds(a, b));
      const index=entries.findIndex(([id])=>id===fallback);
      const q=I.biomes(entries.map(([,weight])=>weight),index<0?entries.length:index);
      const weights=entries.map(([id],i)=>({id,weight:q.weights[i]}));
      if(q.remainder>0)weights.push({id:fallback,weight:q.remainder});
      weights.sort((a,b)=>b.weight-a.weight||compareIds(a.id,b.id));
      const result = { biome: weights[0].id, weights, medium, conditions: local };
      return trace ? { ...result, regions: regions.sort((a, b) => compareIds(a.id, b.id)) } : result;
    }

    return Object.freeze({
      sample: (x, y, z, time = 0) => evaluate(x, y, z, time, false),
      inspect: (x, y, z, time = 0) => evaluate(x, y, z, time, true),
      mediumAt
    });
  }

  return {create};
}
