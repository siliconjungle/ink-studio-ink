// The retained Studio document, callbacks and resource owners stay in the
// host. Sampling and generation share one Ink coordinate and weighting model.
import {point as vec,xyz} from './geometry-values.mjs';

export function dice(I,seed) {
  let i=0;
  const origin=seed>>>0||1;
  return ()=>I.draw(origin,i++>>>0);
}

export function biomeRecipes(I,K) {
  const P = K.procedural, A = K.authoring, { freeze, hash } = P.data;
  const root = 'biome-world';
  const types = { recipe: 'biome-recipe', region: 'biome-region', stroke: 'biome-stroke',
    landmark: 'biome-landmark-pin', route: 'biome-route-pin' };
  const finite = Number.isFinite;
  const unit = n => finite(n) && n >= 0 && n <= 1;
  const seedOK = n => Number.isSafeInteger(n) && Math.abs(n) <= 4294967295;
  const name = v => typeof v === 'string' && v.trim().length > 0 &&
    v.length <= 160 && !['__proto__', 'prototype', 'constructor'].includes(v);
  const record = v => v && typeof v === 'object' && !Array.isArray(v);
  const vector = (v, predicate = finite) => Array.isArray(v) && v.length === 3 && Array.from(v).every(predicate);
  const order = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const key = (type, ...ids) => type + '/' + JSON.stringify(ids);
  const validMedium = new Set(['air', 'water', 'solid']);
  const environments = new WeakMap();
  const byId = (a, b) => order(a.id, b.id);
  const nonnegative = n => finite(n) && n >= 0;

  function named(list, label, limit, prepare) {
    if (!Array.isArray(list) || list.length > limit) throw new Error(label + ' needs an array within its budget');
    const rows = new Map();
    for (const item of list) {
      const id = item?.id;
      if (!name(id) || rows.has(id)) throw new Error(label + ' needs unique IDs');
      rows.set(id, prepare(item));
    }
    return rows;
  }

  function habitat(raw = {}) {
    if (!record(raw) || (raw.media !== undefined &&
        (!Array.isArray(raw.media) || !raw.media.length || !Array.from(raw.media).every(kind => validMedium.has(kind)))) ||
        (raw.ranges !== undefined && !record(raw.ranges)))
      throw new Error('Habitat needs medium kinds and named condition ranges');
    const ranges = Object.entries(raw.ranges ?? {}).sort(([a], [b]) => order(a, b));
    for (const [field, range] of ranges) {
      if (!name(field) || !record(range)) throw new Error('Invalid habitat range ' + field);
      const { min, max, fade = 0 } = range;
      if ((min === undefined && max === undefined) || (min !== undefined && !finite(min)) ||
          (max !== undefined && !finite(max)) || min > max || !nonnegative(fade))
        throw new Error('Invalid habitat range ' + field);
    }
    return { media: raw.media, ranges };
  }

  function suitability(rule, y, conditions, medium, checks) {
    let weight = 1;
    if (rule.media) {
      weight = Number(rule.media.includes(medium.kind));
      if (checks) checks.push({ field: 'medium', value: medium.kind, allowed: rule.media, weight });
    }
    for (const [field, range] of rule.ranges) {
      const { min, max, fade = 0 } = range;
      const value = field === 'depth' ? medium.depth : field === 'elevation' ? y : conditions[field];
      const gain = finite(value) ? I.habitat(value,min??value,max??value,fade) : 0;
      if (checks) checks.push({ field, value: finite(value) ? value : null, range, weight: gain });
      weight *= gain;
    }
    return weight;
  }

  function compileRecipe(definition, seed) {
    const { id, landform = {}, strata = {}, materials, populations = [], landmarks = [],
      routes = [], ambient = [], traversal = [] } = definition;
    if (!record(landform) || !record(strata) || !record(materials) || !Object.keys(materials).length ||
        (landform.kind !== undefined && !name(landform.kind)) ||
        !Array.isArray(traversal) || !Array.from(traversal).every(name))
      throw new Error('A biome recipe needs named material ramps and valid landform, strata and traversal data');
    const ramps = new Map();
    for (const [role, colors] of Object.entries(materials)) {
      if (!name(role) || !Array.isArray(colors) || !colors.length || colors.length > 32)
        throw new Error('Biome materials need named ramps of up to 32 colors');
      ramps.set(role, freeze(colors.map(P.styles.rgb)));
    }
    const fallback = strata.fallback ?? [...ramps.keys()].sort()[0];
    const bands = P.materialBands({ fallback: { material: fallback }, layers: strata.layers ?? [] });
    for (const band of [bands.fallback, ...bands.layers])
      if (!ramps.has(band.material)) throw new Error('Unknown biome stratum material ' + band.material);
    const height = P.fields.compile(landform.height ?? 0, { seed: hash(id, seed) });
    const population = named(populations, 'Biome populations', 64, rule => {
      const { species = rule.id, asset = species, density = 1 } = rule;
      if (!name(species) || !name(asset) || species === '*' || !unit(density))
        throw new Error('Biome populations need a species, asset and density in [0, 1]');
      return { id: rule.id, species, asset, density, habitat: habitat(rule.habitat), salt: hash(key(id, rule.id), seed) };
    });
    const markers = named(landmarks, 'Biome landmarks', 128, marker => {
      const { at, asset = marker.id, jitter = 0, clearance = 0 } = marker;
      if (!vector(at, unit) || !name(asset) || !nonnegative(jitter) || jitter > 1e6 || !nonnegative(clearance))
        throw new Error('Biome landmarks need normalized XYZ coordinates, an asset, jitter and clearance');
      return { id: marker.id, at, asset, jitter, clearance };
    });
    const paths = named(routes, 'Biome routes', 128, path => {
      const { points, clearance = 0 } = path;
      if (!Array.isArray(points) || points.length < 2 || points.length > 4097 ||
          !Array.from(points).every(p => vector(p, unit) || record(p) && markers.has(p.landmark)) ||
          !nonnegative(clearance))
        throw new Error('Biome routes need normalized points or named landmark endpoints');
      return { id: path.id, points, clearance };
    });
    const cues = named(ambient, 'Biome ambient cues', 64, cue => {
      const gain = cue.gain ?? 1;
      if (!unit(gain)) throw new Error('Biome ambient gain must be in [0, 1]');
      return { id: cue.id, gain };
    });
    return { definition, habitat: habitat(definition.habitat), height, bands, ramps,
      population: [...population.values()].sort(byId), markers, paths, cues, traversal };
  }

  function compileStroke(stroke) {
    const { id, channel, target, operation = 'add', strength = 1, height, order: index } = stroke;
    const needsTarget = channel === 'population' || operation === 'add';
    if (!name(id) || !['biome', 'population'].includes(channel) || !['add', 'erase'].includes(operation) ||
        (needsTarget && !name(target)) || !unit(strength) ||
        !Number.isSafeInteger(index) || index < 0 ||
        (height !== undefined && (!Array.isArray(height) || height.length !== 2 ||
          !Array.from(height).every(finite) || height[0] > height[1])))
      throw new Error('Invalid biome paint stroke');
    const brush = P.masks.stroke(stroke);
    const bounds = { min: brush.bounds.min.slice(), max: brush.bounds.max.slice() };
    bounds.min[1] = height?.[0] ?? -Number.MAX_VALUE;
    bounds.max[1] = height?.[1] ?? Number.MAX_VALUE;
    return { id, channel, target, operation, strength, index, brush, bounds };
  }

  const same = (a, b) => a === b || JSON.stringify(a) === JSON.stringify(b);

  function compileView(snapshot, environment, recipeCache) {
    const { media, solid, conditions, project } = environment;
    if (project !== undefined && typeof project !== 'function') throw new TypeError('Biome feature projection needs a sampler');
    const settings = snapshot.entities[root];
    const { seed, fallback, nextStroke } = settings?.parameters ?? {};
    if (settings?.type !== root || settings.parameters.version !== 1 || !seedOK(seed) || !name(fallback) ||
        !Number.isSafeInteger(nextStroke) || nextStroke < 0)
      throw new Error('Snapshot needs a compatible biome world');
    const entities = Object.values(snapshot.entities);
    function list(type) {
      return entities.filter(e => e.type === types[type]).map(e => {
        const data = e.parameters;
        const ids = type === 'landmark' || type === 'route' ? [data.region, data.id] : [data.id];
        if (!ids.every(name) || e.id !== key(type, ...ids) || e.parent !== root)
          throw new Error('Invalid retained biome ' + type + ' identity: ' + e.id);
        return data;
      });
    }
    const recipes = named(list('recipe'), 'Biome recipes', 512, definition => {
      const cached = recipeCache.get(definition);
      if (cached?.seed === seed) return cached.recipe;
      const recipe = compileRecipe(definition, seed);
      recipeCache.set(definition, { seed, recipe });
      return recipe;
    });
    if (!recipes.has(fallback)) throw new Error('Unknown fallback biome recipe ' + fallback);
    const regions = named(list('region'), 'Biome regions', 4096, region => {
      if (!recipes.has(region.biome) || !unit(region.weight ?? 1) ||
          !vector(region.bounds?.min) || !vector(region.bounds?.max) ||
          !region.bounds.min.every((v, i) => finite(region.bounds.max[i] - v)))
        throw new Error('Biome region needs a known recipe, finite bounds and weight in [0, 1]');
      P.spatial.bounds(region.bounds);
      const field = region.field === undefined ? null : P.fields.compile(region.field, { seed: hash(region.id, seed) });
      return { ...region, field };
    });
    function fieldWeight(region, x, y, z, time) {
      const value = region.field ? region.field(x, y, z, time) : 1;
      if (!finite(value)) throw new RangeError('Biome region field must resolve to a finite weight');
      return Math.max(0, Math.min(1, value));
    }
    const base = P.biomes.create({ fallback, media, solid, conditions, regions: [...regions.values()].map(region => ({
      id: region.id, biome: region.biome, bounds: region.bounds,
      weight: (x, y, z, t, local, medium) => (region.weight ?? 1) * fieldWeight(region, x, y, z, t) *
        suitability(recipes.get(region.biome).habitat, y, local, medium)
    })) });
    const brushRows = list('stroke');
    if (brushRows.reduce((sum, stroke) => sum + (stroke?.points?.length ?? 0), 0) > 262144)
      throw new Error('Biome paint exceeds its point budget');
    const strokes = named(brushRows, 'Biome paint', 4096, stroke => {
      if (stroke.channel === 'biome' && stroke.operation !== 'erase' && !recipes.has(stroke.target))
        throw new Error('Unknown paint biome ' + stroke.target);
      if (stroke.order >= nextStroke) throw new Error('Biome stroke order is outside the document sequence');
      return compileStroke(stroke);
    });
    const brushIndex = P.spatial.pointIndex([...strokes.values()]);
    const pinMap = (type, valid) => {
      const pins = new Map();
      for (const pin of list(type)) {
        if (!name(pin.region) || !name(pin.id) || !valid(pin)) throw new Error('Invalid biome ' + type + ' pin');
        const id = key(type, pin.region, pin.id);
        if (pins.has(id)) throw new Error('Duplicate biome pin ' + id);
        pins.set(id, pin);
      }
      return pins;
    };
    const landmarkPins = pinMap('landmark', pin => vector(pin.point));
    const routePins = pinMap('route', pin => Boolean(P.routes.polyline(pin.points)));
    const landmarks = [], routes = [], reservations = [];
    for (const region of [...regions.values()].sort(byId)) {
      const recipe = recipes.get(region.biome), markers = new Map();
      const atWorld = fraction => xyz(I.placement(vec(region.bounds.min),vec(region.bounds.max),vec(fraction)));
      for (const marker of [...recipe.markers.values()].sort(byId)) {
        const id = key('landmark', region.id, marker.id), pin = landmarkPins.get(id);
        const dice = K.grow.dice(hash(id, seed));
        const generated = xyz(I.jitter(vec(atWorld(marker.at)),marker.jitter,vec([dice(),dice(),dice()])));
        const point = pin?.point ?? (project ? project(generated, { kind: 'landmark', id: marker.id, region: region.id }) : generated);
        if (!vector(point)) throw new RangeError('Nonfinite landmark placement');
        const item = freeze({ id: marker.id, region: region.id, asset: marker.asset,
          point, pinned: Boolean(pin), clearance: marker.clearance });
        markers.set(item.id, item);
        landmarks.push(item);
        if (item.clearance) {
          const bounds = P.spatial.expand({ min: point, max: point }, item.clearance);
          reservations.push({ ...item, kind: 'landmark', bounds, distance: q => K.V.dist(point, q) });
        }
      }
      for (const path of [...recipe.paths.values()].sort(byId)) {
        const pin = routePins.get(key('route', region.id, path.id));
        const points = pin?.points ?? path.points.map((p, index) => {
          if (!Array.isArray(p)) return markers.get(p.landmark).point;
          const generated = atWorld(p);
          return project ? project(generated, { kind: 'route', id: path.id, region: region.id, index }) : generated;
        });
        const route = P.routes.polyline(points);
        const item = freeze({ id: path.id, region: region.id, points: route.points,
          pinned: Boolean(pin), clearance: path.clearance });
        routes.push(item);
        if (item.clearance)
          reservations.push({ ...item, kind: 'route', bounds: P.spatial.expand(route.bounds, item.clearance),
            distance: q => route.closest(q).distance });
      }
    }
    const layout = freeze({ landmarks, routes });
    const reserveIndex = P.spatial.pointIndex(reservations);
    function blocked(point) {
      const matches = [];
      reserveIndex(point, item => {
        const distance = item.distance(point);
        if (distance < item.clearance) matches.push({ kind: item.kind, region: item.region, id: item.id, distance });
      });
      return matches.sort((a, b) => order(a.kind, b.kind) || order(a.region, b.region) || byId(a, b));
    }

    function sampleAt(point, time, trace = false) {
      const raw = trace ? base.inspect(...point, time) : base.sample(...point, time);
      const original = new Map(raw.weights.map(row => [row.id, row.weight]));
      const weights = new Map(original), exclusions = new Map(), hits = [], applied = [];
      brushIndex(point, row => hits.push(row));
      hits.sort((a, b) => a.index - b.index || byId(a, b));
      for (const stroke of hits) {
        const coverage = stroke.strength * stroke.brush.weight([point[0], point[2]]);
        if (coverage <= 0) continue;
        const { id, channel, target, operation } = stroke;
        if (trace) applied.push({ id, channel, ...(target === undefined ? {} : { target }), operation, coverage });
        if (channel === 'population') {
          exclusions.set(target, I.paint(exclusions.get(target)??0,operation==='add'?1:0,coverage));
          continue;
        }
        for (const [key, weight] of weights) weights.set(key, I.paint(weight,0,coverage));
        const paint = operation === 'erase' ? original : [[target, 1]];
        for (const [key, weight] of paint) weights.set(key, (weights.get(key) ?? 0) + weight * coverage);
      }
      const resolved = [...weights].filter(([, weight]) => weight > 0).sort(([a, w], [b, v]) => v - w || order(a, b))
        .map(([id, weight]) => ({ id, weight }));
      return { point, time, raw, biome: resolved[0].id, weights: resolved, exclusions, applied };
    }

    function heightOffsetAt(local, point) {
      const values=local.weights.map(({id})=>recipes.get(id).height(...point,local.time));
      if(!values.every(finite)) throw new RangeError('Biome landforms must resolve to a finite height');
      const offset=I.weighted(values,local.weights.map(row=>row.weight));
      if (!finite(offset)) throw new RangeError('Biome landforms must resolve to a finite height');
      return offset;
    }
    function materialAt(local, surfaceY, y) {
      if (!finite(surfaceY)) throw new RangeError('Biome strata need a finite surface height');
      const recipe = recipes.get(local.biome), stratum = recipe.bands.at(y - surfaceY);
      return { stratum, ramp: recipe.ramps.get(stratum.material) };
    }
    function appearance(local, surfaceY, point = local.point) {
      const { weights, biome } = local, y = point[1];
      const chosen = recipes.get(biome), ambient = new Map();
      for (const { id, weight } of weights) {
        const recipe = recipes.get(id);
        for (const cue of recipe.cues.values()) ambient.set(cue.id, (ambient.get(cue.id) ?? 0) + weight * cue.gain);
      }
      return { landform: chosen.definition.landform ?? {}, heightOffset: heightOffsetAt(local, point),
        ...materialAt(local, surfaceY, y), traversal: chosen.traversal,
        ambient: [...ambient].sort(([a], [b]) => order(a, b)).map(([id, gain]) => ({ id, gain })) };
    }

    function populationAt(local, reserved, trace, species) {
      const weights = new Map(local.weights.map(row => [row.id, row.weight]));
      const entries = species ? recipes.keys() : weights.keys();
      const { medium, conditions } = local.raw, rows = [];
      for (const biome of entries) for (const rule of recipes.get(biome).population) {
        if (species && rule.species !== species) continue;
        const checks = trace ? [] : undefined;
        const habitatWeight = suitability(rule.habitat, local.point[1], conditions, medium, checks);
        const biomeWeight = weights.get(biome) ?? 0;
        const {exclusion,density}=I.population(local.exclusions.get('*')??0,local.exclusions.get(rule.species)??0,
          reserved.length>0,biomeWeight,rule.density,habitatWeight);
        if (trace || density > 0) rows.push({ biome, id: rule.id, species: rule.species, asset: rule.asset,
          salt: rule.salt, density, ...(trace ? { biomeWeight, habitatWeight, baseDensity: rule.density, exclusion, checks } : {}) });
      }
      return rows;
    }

    function sample(x, y, z, time = 0) {
      const local = sampleAt([x, y, z], time);
      return { biome: local.biome, weights: local.weights, medium: local.raw.medium, conditions: local.raw.conditions };
    }
    function inspect(x, y, z, { time = 0, surfaceY = y, species, habitatOffset = 0 } = {}) {
      if ((species !== undefined && !name(species)) || !finite(habitatOffset))
        throw new Error('Inspection needs a finite habitat offset and optional species ID');
      const point = [x, y, z], sampleY = y + habitatOffset;
      const local = sampleAt([x, sampleY, z], time, true), reserved = blocked(point), raw = local.raw;
      const candidates = raw.regions.map(region => {
        const checks = [], definition = regions.get(region.id);
        suitability(recipes.get(region.biome).habitat, sampleY, raw.conditions, raw.medium, checks);
        return { ...region, authoredWeight: definition.weight ?? 1,
          fieldWeight: fieldWeight(definition, x, sampleY, z, time), checks };
      });
      return freeze({ biome: local.biome, weights: local.weights, medium: raw.medium, conditions: raw.conditions, sampleY,
        base: { weights: raw.weights, regions: candidates, fallback }, strokes: local.applied, reservations: reserved,
        exclusions: [...local.exclusions].sort(([a], [b]) => order(a, b)).map(([target, weight]) => ({ target, weight })),
        populations: populationAt(local, reserved, true, species).map(({ salt, ...row }) => row),
        ...appearance(local, surfaceY, point) });
    }

    function populate(bounds, { height, layer = 'surface', time = 0, habitatOffset = 0, ...options } = {}) {
      if (typeof height !== 'function' || !name(layer) || !finite(time) || !finite(habitatOffset))
        throw new Error('Population needs a height sampler, layer, finite time and habitat offset');
      const boxes = Array.isArray(bounds) ? bounds.map(P.spatial.bounds) : [P.spatial.bounds(bounds)];
      const plan = P.populations.layout(boxes, (x, z, candidate) => {
        const y = height(x, z);
        if (y == null) return null;
        if (!finite(y)) throw new RangeError('Population height must be finite or null');
        const point = [x, y, z], local = sampleAt([x, y + habitatOffset, z], time);
        const rows = populationAt(local, blocked(point), false);
        let winner, best = Infinity, total = 0;
        for (const row of rows) {
          total += row.density;
          const score = I.score(K.hash(candidate.seed,row.salt,827),row.density);
          if (score < best || (score === best && winner && (order(row.biome, winner.biome) || byId(row, winner)) < 0)) {
            best = score;
            winner = row;
          }
        }
        if (!winner) return null;
        return { density: Math.min(1, total), biome: winner.biome, rule: winner.id,
          species: winner.species, asset: winner.asset, position: point };
      }, { ...options, seed: hash(layer, seed) }, sample => boxes.some(box => P.spatial.contains(box, sample.position)));
      return freeze({ ...plan, instances: plan.instances.map(row => ({ ...row, id: key(layer, row.key) })) });
    }

    function changesFrom(previous) {
      const old = previous.snapshot.entities, next = snapshot.entities;
      if (previous.seed !== seed || old[root]?.parameters.fallback !== fallback ||
          environments.get(previous)?.conditions !== environment.conditions)
        return freeze({ global: true, regions: [] });
      const dirty = [];
      for (const id of new Set([...Object.keys(old), ...Object.keys(next)])) {
        const a = old[id], b = next[id];
        if (a === b || same(a?.parameters, b?.parameters) && a?.type === b?.type) continue;
        for (const row of [a, b]) {
          if (row?.type === types.recipe) return freeze({ global: true, regions: [] });
          if (row?.type === types.region) dirty.push(row.parameters.bounds);
          if (row?.type === types.stroke) dirty.push(compileStroke(row.parameters).bounds);
        }
      }
      function features(type) {
        const map = list => new Map(list.map(item => [key(type, item.region, item.id), item]));
        const a = map(previous.layout[type]), b = map(layout[type]);
        for (const id of new Set([...a.keys(), ...b.keys()])) {
          const left = a.get(id), right = b.get(id);
          if (same(left, right)) continue;
          if (left?.points && right?.points && left.pinned === right.pinned && left.clearance === right.clearance) {
            const segments = Math.max(left.points.length, right.points.length) - 1;
            for (let i = 0; i < segments; i++) {
              const before = left.points.slice(i, i + 2), after = right.points.slice(i, i + 2);
              if (same(before, after)) continue;
              for (const points of [before, after]) if (points.length === 2)
                dirty.push(P.spatial.expand(P.spatial.boxOf(points), left.clearance));
            }
            continue;
          }
          for (const item of [left, right]) {
            if (!item) continue;
            const points = item.points ?? [item.point];
            if (points.length === 1) dirty.push(P.spatial.expand(P.spatial.boxOf(points), item.clearance));
            else for (let i = 1; i < points.length; i++)
              dirty.push(P.spatial.expand(P.spatial.boxOf([points[i - 1], points[i]]), item.clearance));
          }
        }
      }
      features('landmarks');
      features('routes');
      return freeze({ global: dirty.length > 4096, regions: dirty.length > 4096 ? [] : dirty });
    }

    const result = Object.freeze({ snapshot, seed, layout, sample, inspect, populate, changesFrom,
      withEnvironment: overrides => compileView(snapshot, { ...environment, ...overrides }, recipeCache),
      heightOffsetAt: (x, y, z, time = 0) => {
        const point = [x, y, z];
        return heightOffsetAt(sampleAt(point, time), point);
      },
      appearanceAt: (x, y, z, { time = 0, surfaceY = y, probe = [x, y, z] } = {}) => {
        if (!vector(probe)) throw new Error('Biome appearance needs a finite XYZ probe');
        return freeze(appearance(sampleAt(probe, time), surfaceY, [x, y, z]));
      },
      materialAt: (x, y, z, { time = 0, surfaceY = y, probe = [x, y, z] } = {}) => {
        if (!vector(probe)) throw new Error('Biome material needs a finite XYZ probe');
        return freeze(materialAt(sampleAt(probe, time), surfaceY, y));
      },
      mediumAt: base.mediumAt,
      recipe: id => recipes.get(id)?.definition ?? null });
    environments.set(result, environment);
    return result;
  }

  function create({ seed = 1, fallback, recipes = [], regions = [], snapshot, media, solid, conditions, historyLimit } = {}) {
    const cache = new WeakMap(), recipeCache = new WeakMap();
    function compile(state) {
      if (!cache.has(state)) cache.set(state, compileView(state, { media, solid, conditions }, recipeCache));
      return cache.get(state);
    }
    if (!snapshot) {
      if (!name(fallback)) throw new Error('A biome world needs a fallback recipe ID');
      const initial = A.document(undefined, { historyLimit: 0 });
      initial.transact('Create biome world', () => {
        initial.create(root, { id: root, parameters: { version: 1, seed, fallback, nextStroke: 0 } });
        for (const [type, list] of [['recipe', recipes], ['region', regions]])
          for (const [id, parameters] of named(list, type, type === 'recipe' ? 512 : 4096, value => value))
            initial.create(types[type], { id: key(type, id), parent: root, parameters });
      });
      snapshot = initial.snapshot();
    }
    const doc = A.document(snapshot, { historyLimit, prepareSnapshot: state => { compile(state); return state; } });
    doc.beforeCommit(() => compile(doc.snapshot()));
    const edit = (label, apply) => doc.pending() ? apply() : doc.transact(label, apply);
    function store(type, parameters, ids = [parameters?.id]) {
      if (!ids.every(name)) throw new Error('A biome edit needs stable IDs');
      parameters = P.data.clone(parameters);
      const id = key(type, ...ids), existing = doc.get(id);
      if (existing && JSON.stringify(existing.parameters) === JSON.stringify(parameters)) return id;
      if (existing) doc.remove(id);
      return doc.create(types[type], { id, parent: root, parameters });
    }
    const remove = (type, ...ids) => edit('Remove biome ' + type, () => {
      const id = key(type, ...ids);
      return doc.get(id) ? Boolean(doc.remove(id).length) : false;
    });
    function pin(type, region, id, data) {
      const owner = doc.get(key('region', region))?.parameters;
      const recipe = owner && doc.get(key('recipe', owner.biome))?.parameters;
      if (!recipe?.[type === 'route' ? 'routes' : 'landmarks']?.some(item => item.id === id))
        throw new Error('Unknown biome ' + type + ' in region ' + region);
      return edit('Pin biome ' + type, () => store(type, { region, id, ...data }, [region, id]));
    }
    return Object.freeze({
      document: doc,
      view: () => compile(doc.snapshot()),
      setRecipe: recipe => edit('Edit biome recipe', () => store('recipe', recipe)),
      setRegion: region => edit('Edit biome region', () => store('region', region)),
      removeRegion: id => remove('region', id),
      setSeed: seed => edit('Reseed biome world', () => doc.update(root, { parameters: { seed } })),
      paint(stroke) {
        return edit('Paint biome', () => {
          const { nextStroke } = doc.get(root).parameters, existing = doc.get(key('stroke', stroke?.id));
          if (!existing) doc.update(root, { parameters: { nextStroke: nextStroke + 1 } });
          return store('stroke', { ...stroke, order: existing?.parameters.order ?? nextStroke });
        });
      },
      removePaint: id => remove('stroke', id),
      pinLandmark: (region, id, point) => pin('landmark', region, id, { point }),
      pinRoute: (region, id, points) => pin('route', region, id, { points }),
      unpinLandmark: (region, id) => remove('landmark', region, id),
      unpinRoute: (region, id) => remove('route', region, id)
    });
  }
  return {create};
}

// A prepared frame keeps its own terrain cache and frozen material snapshot.
// WeakMaps preserve identity and allow discarded chunks to be collected.
export function biomeWorld(I,K,makeBuilder,SplatProvenance) {
  const P = K.procedural, { freeze, hash, clone } = P.data;
  const V = K.V, finite = Number.isFinite, integer = Number.isSafeInteger;
  const coordinates = (v, length, check = finite) => Array.isArray(v) && v.length === length && Array.from(v).every(check);
  const order = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const named = v => typeof v === 'string' && v.length > 0;
  const positive = v => finite(v) && v > 0;
  const checked = (v, what) => { if (!finite(v)) throw new RangeError(what + ' returned a nonfinite value'); return v; };

  function segmentInBox(a, b, box) {
    const hit=I.segment(vec(a),vec(b),vec(box.min),vec(box.max));
    return hit.valid ? [xyz(hit.a),xyz(hit.b)] : null;
  }

  function latticeField(grid, bounds, cell, values) {
    const cells = grid.max.map((v, i) => v - grid.min[i]), size = freeze(cells.map(v => v + 1));
    const at = (x, y, z) => values[x + size[0] * (y + size[1] * z)];
    function sample(x, y, z) {
      const point = [x, y, z];
      if (!P.spatial.contains(bounds, point)) return null;
      const {base,fraction}=I.grid_sample(vec(point),vec(grid.min),vec(cells),cell);
      const corners=P.geometry.hermite.corners.map(([x,y,z])=>at(base.x+x,base.y+y,base.z+z));
      return I.interpolate(fraction,corners);
    }
    return Object.freeze({ size, cell, origin: bounds.min, sample, values: () => values.slice() });
  }

  function pointLighting({ lights = [], ambient = 1 } = {}) {
    if (!Array.isArray(lights) || lights.length > 256 || !finite(ambient) || ambient < 0 || ambient > 2)
      throw new RangeError('Surface lighting needs bounded lights and ambient intensity');
    const nearby = P.spatial.pointIndex(Array.from(lights, raw => {
      const { point, radius, color = [1, 1, 1], strength = 1, wrap = 0.24 } = raw ?? {};
      if (!coordinates(point, 3) || !positive(radius) ||
          !coordinates(color, 3, v => finite(v) && v >= 0 && v <= 1) ||
          !finite(strength) || strength < 0 || strength > 8 || !finite(wrap) || wrap < 0 || wrap > 1)
        throw new RangeError('A point lamp needs XYZ, a positive radius, RGB, strength and wrap');
      return { light:{point:vec(point),color:vec(color),radius,strength,wrap},
        bounds: { min: point.map(v => v - radius), max: point.map(v => v + radius) } };
    }));
    return (rgb, { point, normal }) => {
      const lamps=[];
      nearby(point,row=>lamps.push(row.light));
      return xyz(I.surface_lighting(vec(rgb),vec(point),vec(normal),ambient,lamps));
    };
  }

  function create({
    height, caves = [], cell = 0.25, chunkCells = 16, verticalCells = [-24, 24], terrainSlope = 1,
    layers = [], project, emit, palette = [0x13232b, 0x435a58, 0x78927a, 0xbdba92, 0xede0b9], materialRamps = {},
    dependencyHalo = 0, maxSplats = 50000, surfaceScatter = 0, shadeSurface, renderMetadata = true
  } = {}) {
    if (typeof height !== 'function' || !positive(cell) || cell < 1e-6 || !integer(chunkCells) || chunkCells < 1 ||
        !coordinates(verticalCells, 2, integer) || verticalCells[0] >= verticalCells[1] ||
        verticalCells[1] - verticalCells[0] > 4096 || verticalCells.some(v => Math.abs(v * cell) >= 1e6) ||
        chunkCells ** 2 * (verticalCells[1] - verticalCells[0]) > 250000 || !finite(terrainSlope) || terrainSlope < 0 ||
        !Array.isArray(caves) || !Array.isArray(layers) || layers.length > 64 ||
        (emit !== undefined && typeof emit !== 'function') || (project !== undefined && typeof project !== 'function') ||
        (shadeSurface !== undefined && typeof shadeSurface !== 'function') || typeof renderMetadata !== 'boolean' ||
        !Array.isArray(palette) || !palette.length || palette.length > 64 ||
        !Array.from(palette).every(v => integer(v) && v >= 0 && v <= 0xffffff) ||
        !finite(dependencyHalo) || dependencyHalo < 0 || !integer(maxSplats) || maxSplats < 1 ||
        !finite(surfaceScatter) || surfaceScatter < 0 || surfaceScatter > 0.35)
      throw new Error('Invalid headless biome world options');
    if (!materialRamps || typeof materialRamps !== 'object' || Array.isArray(materialRamps))
      throw new Error('Brick materials need a map of RGB ramps');
    const ramps = new Map(Object.entries(materialRamps).map(([id, ramp]) => {
      if (!named(id) || !Array.isArray(ramp) || !ramp.length || ramp.length > 64 ||
          !Array.from(ramp).every(v => integer(v) && v >= 0 && v <= 0xffffff))
        throw new Error('Brick material ramps need nonempty IDs and packed RGB colors');
      return [id, ramp.map(v => [v >> 16, (v >> 8) & 255, v & 255])];
    }));
    const pal = Object.freeze(palette.slice()), [bottom, top] = verticalCells, size = cell * chunkCells;
    const caveIndex = P.spatial.pointIndex(Array.from(caves, cave => {
      if (!coordinates(cave?.bounds?.min, 3) || !coordinates(cave?.bounds?.max, 3) || typeof cave.sdf !== 'function')
        throw new Error('A biome cave needs XYZ bounds and a negative-inside field');
      return { bounds: cave.bounds, sdf: cave.sdf };
    }));
    const names = new Set();
    const population = Array.from(layers, layer => {
      if (!named(layer?.id) || names.has(layer.id) || (layer.height !== undefined && typeof layer.height !== 'function') ||
          (layer.habitatOffset !== undefined && !finite(layer.habitatOffset)))
        throw new Error('Population layers need unique IDs and optional height samplers and offsets');
      names.add(layer.id);
      const options = P.populations.parameters(clone(layer.options ?? {}));
      return { id: layer.id, height: layer.height, habitatOffset: layer.habitatOffset, options };
    }).sort((a, b) => order(a.id, b.id));
    const halo = Math.max(dependencyHalo, cell, ...population.map(({ options }) =>
      options.exclusion ? options.exclusion.maxDistance + options.spacing : 0));
    const frames = new WeakMap(), realizations = new WeakMap(), geometry = new WeakMap(),
      emptyWater = P.waterBodies.scene([]);
    const sun = V.norm([-0.43, 0.84, 0.31]), slopeFactor = 1 / Math.hypot(1, terrainSlope);
    const epsilon = cell * 0.027;

    function prepare(source, { water = emptyWater, time = 0, bricks = null, geometryFrom } = {}) {
      if (typeof source?.withEnvironment !== 'function' || typeof water?.changesFrom !== 'function' || !finite(time) ||
          (bricks !== null && !P.sparseBricks.isSnapshot(bricks)))
        throw new Error('A world frame needs a biome recipe view, a water scene, finite time and optional sparse bricks');
      const carrier = frames.get(geometryFrom);
      if (geometryFrom !== undefined && (!carrier || carrier.source !== source || geometryFrom.bricks !== bricks ||
          geometryFrom.time !== time))
        throw new TypeError('Expected prepared geometry from the same authored inputs');
      const terrain = carrier ? null : source.withEnvironment({ media: water.media, solid: undefined, project: undefined });
      const heightAt = geometryFrom?.heightAt ?? ((x, z) => {
        const base = checked(height(x, z), 'Terrain height');
        return checked(base + terrain.heightOffsetAt(x, base, z, time), 'Realized height');
      });
      function field(sampleHeight) {
        function base(x, y, z) {
          const point = [x, y, z];
          let value = I.terrain(y,sampleHeight(x,z),slopeFactor);
          caveIndex(point, ({ sdf }) => {
            value = Math.max(value, -checked(sdf(x, y, z), 'Cave field'));
          });
          return value;
        }
        return bricks?.stats.sculpted ? (x, y, z) => bricks.distance(x, y, z, base) : base;
      }
      const evaluate = field(heightAt);
      // Span and graph builds repeatedly sample several heights at the same XZ.
      function sampledDistance() {
        const columns = new Map();
        let size = 0;
        return field((x, z) => {
          let column = columns.get(x);
          if (column?.has(z)) return column.get(z);
          const y = heightAt(x, z);
          if (size < 65536) {
            if (!column) columns.set(x, column = new Map());
            column.set(z, y);
            size++;
          }
          return y;
        });
      }
      function distance(x, y, z) {
        if (![x, y, z].every(finite)) throw new Error('World collision queries need finite XYZ coordinates');
        return evaluate(x, y, z);
      }
      function normalOf(sample, x, y, z) {
        return xyz(I.surface_normal(sample(x+epsilon,y,z),sample(x-epsilon,y,z),
          sample(x,y+epsilon,z),sample(x,y-epsilon,z),sample(x,y,z+epsilon),sample(x,y,z-epsilon)));
      }
      function supports(x, z, low, high) {
        if (![x, z, low, high].every(finite) || low > high) throw new Error('Supports need a finite ordered height range');
        const start = Math.max(low, bottom * cell), end = Math.min(high, top * cell), result = [];
        if (end < start) return result;
        const count = Math.max(1, Math.ceil((end - start) / (cell * 0.5)));
        let last = start - epsilon, wasIn = distance(x, last, z) < 0;
        for (let i = 0; i <= count; i++) {
          const y = start + (end - start) * i / count, inside = distance(x, y, z) < 0;
          if (wasIn && !inside) {
            let a = last, b = y;
            for (let j = 0; j < 18; j++) {
              const m = (a + b) / 2;
              if (distance(x, m, z) < 0) a = m;
              else b = m;
            }
            const normal = V.norm(normalOf(distance, x, b, z));
            if (b >= start - epsilon && normal[1] > 0) {
              const surface = I.support_kind(heightAt(x,z),b,epsilon) ? 'terrain' : 'cave';
              result.push({ y: b, normal, id: surface });
              if (result.length > 256) throw new RangeError('World support count exceeds the traversal budget');
            }
          }
          last = y;
          wasIn = inside;
        }
        return result;
      }
      const geometry = Object.freeze({ heightAt, distance, supports });
      function onSupport(point, feature) {
        if (project) return project(point, feature, geometry);
        const [x, y, z] = point, all = supports(x, z, bottom * cell, top * cell);
        all.sort((a, b) => Math.abs(a.y - y) - Math.abs(b.y - y));
        return all.length ? [x, all[0].y, z] : point;
      }
      const view = source.withEnvironment({ media: water.media, solid: distance,
        project: onSupport });

      function traceRoute(points, { radius = 0.18, stride = Math.min(cell / 4, radius / 2), maxSamples = 16000 } = {}) {
        const route = P.routes.polyline(points);
        if (!positive(radius) || !positive(stride) || stride > radius || !integer(maxSamples) || maxSamples < 1 ||
            Math.ceil(route.length / stride) + points.length > maxSamples)
          throw new Error('Route needs a positive radius and bounded stride and sample count');
        const media = [];
        let count = 0, clearance = Infinity;
        for (let i = 1; i < route.points.length; i++) {
          const start = route.points[i - 1], end = route.points[i], delta = V.sub(end, start);
          const length = V.len(delta), steps = Math.ceil(length / stride);
          for (let j = i === 1 ? 0 : 1; j <= steps; j++) {
            const point = V.mad(start, delta, j / steps), gap = distance(...point);
            count++;
            clearance = Math.min(clearance, gap);
            if (gap < radius + stride / 2) return freeze({ ok: false, blocked: point, clearance, count, media });
            const { kind, id } = view.mediumAt(...point, time);
            if (media.at(-1)?.kind !== kind || media.at(-1)?.id !== id) media.push({ kind, id, point });
          }
        }
        return freeze({ ok: true, clearance, count, media });
      }
      const frame = Object.freeze({ water, view, time, bricks, ...geometry, traceRoute,
        bakeSpans: options => P.verticalSpans.bake({ ...options, solid: sampledDistance() }),
        bakeSpanTiles: options => P.verticalSpans.bakeTiles({ ...options, solid: sampledDistance() }),
        traversalGraph: options => P.traversalGraph.create({ ...options, clearance: sampledDistance() }),
        traversal: body => P.traversal.create({ ...body, supports, clearance: point => distance(...point) }) });
      frames.set(frame, { field, normalOf, source, carrier: carrier?.carrier ?? geometryFrom ?? null });
      return frame;
    }

    function address(index) {
      if (!coordinates(index, 2, integer) || index.some(v => Math.abs(v * size) > 1e6 - size))
        throw new Error('A biome chunk needs finite, bounded integer XZ indices');
      const [x, z] = index.map(v => v * chunkCells);
      const grid = { min: [x, bottom, z], max: [x + chunkCells, top, z + chunkCells] };
      const bounds = freeze({ min: grid.min.map(v => v * cell), max: grid.max.map(v => v * cell) });
      return { index: index.slice(), key: index.join('/'), grid, bounds };
    }

    function build(frame, index, retained) {
      const internals = frames.get(frame);
      if (!internals) throw new Error('Expected a frame from this biome world');
      const { key, grid, bounds } = address(index), { view, time, bricks } = frame;
      const columns = new Map();
      function heightAt(x, z) {
        const id = x + '/' + z;
        if (!columns.has(id)) columns.set(id, frame.heightAt(x, z));
        return columns.get(id);
      }
      const distance = internals.field(heightAt);
      const sampled = retained ?? captureSurface();
      function captureSurface() {
        const surface = P.geometry.surfaceNets(distance, bounds, {
          cell, latticeBounds: grid, topology: false, refine: 1, captureField: true,
          normal: (x, y, z) => internals.normalOf(distance, x, y, z)
        });
        if (surface.points.length > maxSplats) throw new RangeError('Biome chunk exceeds its splat budget');
        return { vertices: surface.points.map((point, i) => scatter(point, surface.normals[i], surface.active[i].key)),
          field: latticeField(grid, bounds, cell, surface.fieldSamples()), work: surface.work };
      }
      function scatter(point, normal, localKey) {
        const coord = localKey.split('/').map((v, axis) => Number(v) + grid.min[axis]);
        const id = 'surface/' + coord.join('/');
        if (surfaceScatter > 0) {
          const dice = K.grow.dice(hash(id, view.seed));
          const amount=cell*surfaceScatter;
          const candidate=xyz(I.scatter(vec(point),vec(normal),dice(),dice(),amount));
          const slope=I.gradient(distance(...V.mad(candidate,normal,epsilon)),
            distance(...V.mad(candidate,normal,-epsilon)),epsilon);
          if(slope>0.02){
            const hit=I.project(vec(candidate),vec(normal),distance(...candidate),slope,amount);
            if(hit.valid){
              const projected=xyz(hit.a);
              if(Math.abs(distance(...projected))<=epsilon*1.5)point=projected;
            }
          }
        }
        return { id, point, normal, surfaceY: heightAt(point[0], point[2]) };
      }
      const builder = makeBuilder(hash(key, view.seed), pal, {
        renderMetadata, initialCapacity: Math.max(1, sampled.vertices.length)
      }), ids = [];
      const owned = p => P.spatial.contains(bounds, p) && p[0] < bounds.max[0] && p[2] < bounds.max[2];
      const terrainTarget = { surface: 'terrain' };
      for (const { id, point, normal, surfaceY } of sampled.vertices) {
        const paint = bricks && ramps.size ? bricks.attributes(...V.mad(point, normal, -cell * 0.22)).material : null;
        const painted = ramps.get(paint);
        const material = painted ? null : view.materialAt(...point, { surfaceY, time, probe: V.mad(point, normal, cell * 0.22) });
        const ramp = painted ?? material.ramp;
        const swatch = ramp[I.swatch(vec(normal),vec(sun),ramp.length)];
        const color = painted ? swatch : swatch.map(v => Math.round(v * 255));
        const shaded = shadeSurface?.(color.slice(), { point: point.slice(), normal: normal.slice(), frame }) ?? color;
        if (shadeSurface && !coordinates(shaded, 3, v => finite(v) && v >= 0 && v <= 255))
          throw new RangeError('Surface shading needs an RGB color in [0, 255]');
        const first = builder.count();
        builder.disc(...point, normal, cell * (0.52 + surfaceScatter * 0.24), cell * 0.11, shaded, 1);
        builder.describeSplats?.(first, builder.count(), { material: painted ? paint : material.stratum.material, target: terrainTarget });
        ids.push(id);
      }
      const placements = [];
      const ground = (x, z) => {
        const y = heightAt(x, z);
        if (bricks?.affectsColumn(x, z) && !(distance(x, y, z) === 0 &&
            distance(x, y - epsilon, z) < 0 && distance(x, y + epsilon, z) > 0)) {
          const found = frame.supports(x, z, bottom * cell, top * cell);
          return found.reduce((nearest, support) => nearest === null || Math.abs(support.y - y) < Math.abs(nearest - y) ?
            support.y : nearest, null);
        }
        return distance(x, y - epsilon, z) < 0 ? y : null;
      };
      for (const layer of population) {
        const plan = view.populate(bounds, { ...layer.options, layer: layer.id, time, habitatOffset: layer.habitatOffset,
          height: layer.height ? (x, z) => layer.height(x, z, frame) : ground });
        for (const row of plan.instances) if (owned(row.sample.position)) {
          placements.push({ kind: 'population', id: 'population/' + row.id, point: row.sample.position, asset: row.sample.asset,
            species: row.sample.species, biome: row.sample.biome, seed: row.seed, yaw: row.yaw, scale: row.scale });
        }
      }
      for (const marker of view.layout.landmarks) if (owned(marker.point)) {
        const id = 'landmark/' + JSON.stringify([marker.region, marker.id]);
        placements.push({ ...marker, kind: 'landmark', id, seed: hash(id, view.seed) });
      }
      const routes = [];
      for (const route of view.layout.routes) for (let i = 1; i < route.points.length; i++) {
        const points = segmentInBox(route.points[i - 1], route.points[i], bounds);
        if (points) routes.push({ region: route.region, route: route.id, segment: i - 1, points, pinned: route.pinned });
      }
      const scenePlacements = freeze(placements.sort((a, b) => order(a.id, b.id)));
      for (const item of scenePlacements) {
        const first = builder.count();
        if (emit) emit(builder, item, frame);
        else {
          builder.iso(...item.point, cell * 0.22, builder.P.at(-1), 1);
          builder.describeSplats?.(first, builder.count(), { object: item.id });
        }
        for (let i = first; i < builder.count(); i++) ids.push(item.id + '/' + (i - first));
        if (builder.count() > maxSplats) throw new RangeError('Biome chunk exceeds its splat budget');
      }
      if (builder.count() > maxSplats) throw new RangeError('Biome chunk exceeds its splat budget');
      const { data, count, moving, back, renderMetadata: metadata, surfaceData, surfaces, materialAlbedo,
        pix, fine, attr, ramps: pixelRamps, rampOff, pats } = builder.finish();
      const packed = data.byteLength === data.buffer.byteLength ? data : data.slice();
      const chunk = Object.freeze({ key, index: freeze(index.slice()), bounds, placements: scenePlacements, routes: freeze(routes),
        field: sampled.field, work: freeze({ ...sampled.work, heightColumns: columns.size, reusedSurface: Boolean(retained) }),
        splats: Object.freeze({ data: packed, count, moving, back, ids: freeze(ids), renderMetadata: metadata,
          surfaceData, surfaces, materialAlbedo, pix, fine, attr, ramps: pixelRamps, rampOff, pats }) });
      geometry.set(chunk, sampled);
      return chunk;
    }

    function makeWorld(frame, chunks, meta = {}) {
      if (!frames.has(frame) || !Array.isArray(chunks)) throw new Error('Expected a prepared frame and built chunks');
      const sorted = chunks.slice().sort((a, b) => order(a.key, b.key));
      if (sorted.some((chunk, i) => i > 0 && chunk.key === sorted[i - 1].key))
        throw new Error('World chunks need distinct keys');
      return SplatProvenance.join(sorted.map(chunk => chunk.splats), {
        radius: 14, detail: 1 / cell, dither: 1, fog: { c: 0, start: 1, max: 0 },
        ...meta, cam: { target: [0, 0, 0], dist: 12, yaw: 0, pitch: 0, ...meta.cam }, water: frame.water, pal
      });
    }

    let published, queue = Promise.resolve();
    const initial = P.chunks.create({ preview: ({ input }, { previous }) =>
      build(input.frame, input.index, input.reuseGeometry ? geometry.get(previous) : undefined) });
    async function realize(frame, indices, { previous, changes } = {}) {
      if (!frames.has(frame) || !Array.isArray(indices) || indices.length > 4096)
        throw new Error('Expected a prepared frame and a bounded chunk set');
      const old = realizations.get(previous);
      if (previous !== undefined && !old) throw new TypeError('Expected a realization from this biome compiler');
      const requests = indices.map(address);
      const before = previous?.frame;
      let geometryDirty = [], dirty = [], global = false;
      if (before && changes) {
        const relevant = changes.filter(row=>row.field !== 'render/layout');
        geometryDirty = relevant.filter(row=>row.field === 'terrain/solid' && row.bounds).map(row=>row.bounds);
        dirty = relevant.filter(row=>row.bounds).map(row=>row.bounds);
        global = relevant.some(row=>row.bounds === null);
      } else if (before) {
        const intent = frame.view.changesFrom(before.view);
        const changedBricks = frame.bricks?.changesFrom(before.bricks) ?? before.bricks?.changesFrom(null) ?? [];
        geometryDirty = [...intent.regions,...changedBricks];
        dirty = [...geometryDirty,...frame.water.changesFrom(before.water)];
        global = intent.global || before.time !== frame.time;
      }
      const all = global || dirty.length > 4096;
      const shareCarrier = before && (frame.water === before.water || frames.get(frame).carrier && frames.get(before).carrier);
      const horizontal = box => ({ min: [box.min[0], bottom * cell, box.min[2]], max: [box.max[0], top * cell, box.max[2]] });
      const dirtySurfaces = geometryDirty.map(horizontal), cache = (old ?? initial).fork();
      const patch = await cache.update(requests.map(({ index, key, bounds }) => ({
        key, revision: 1, bounds: P.spatial.expand(bounds, halo),
        input: { index, frame, reuseGeometry: Boolean(shareCarrier && !global &&
          !dirtySurfaces.some(box => P.spatial.overlap(P.spatial.expand(bounds, cell), box))) }
      })), {
        changedIds: all ? requests.map(row => row.key) : [],
        regions: all ? [] : dirty.map(horizontal)
      });
      const result = Object.freeze({ sequence: patch.sequence, frame, removed: patch.removed,
        replaced: Object.freeze(patch.replaced.map(row => row.value)),
        chunks: Object.freeze(cache.entries().map(row => row.value)) });
      realizations.set(result, cache);
      return result;
    }
    function update(frame, indices) {
      const pending = queue.then(async () => {
        const result = await realize(frame, indices, { previous: published });
        published = result;
        const { sequence, removed, replaced } = result;
        return Object.freeze({ sequence, frame, removed, replaced });
      });
      queue = pending.catch(() => {});
      return pending;
    }
    const empty = Object.freeze([]);
    return Object.freeze({ prepare, build: (frame, index) => build(frame, index), realize, update, makeWorld,
      frame: () => published?.frame ?? null, chunks: () => published?.chunks ?? empty });
  }

  return {create,pointLighting};
}
