// Keep Studio's document, contact, population and biome services for host callbacks.
export function installBake({ink,load,provide}){
  const I=ink('portfield_bake');
  const hash=(...args)=>load('KIT.procedural.data.hash')(...args);
  const freeze=v=>load('KIT.procedural.data.freeze')(v);
  const tileFormat = 'ink-studio/terrain-tile';
  const clamp = (x, lo, hi) => Math.max(lo, Math.min(x, hi));
  const blend = (a, b, t) => a + (b - a) * t;
  const key = p => p.join('/');
  const cmp = (a, b) => a < b ? -1 : a > b ? 1 : 0;

  function lattice({ origin, cell, tileCells, size }) {
    const [width, rows] = size.map(n => n * tileCells + 1), count = width * rows;
    const maximum = [origin[0] + (width - 1) * cell, origin[1] + (rows - 1) * cell];
    const bounds = { min: [origin[0], -20000, origin[1]], max: [maximum[0], 20000, maximum[1]] };
    const at = (x, z) => x + width * z;
    const point = i => [origin[0] + i % width * cell, origin[1] + Math.floor(i / width) * cell];
    const contains = (x, z) => x >= origin[0] && z >= origin[1] && x <= maximum[0] && z <= maximum[1];
    const lookup = values => (x, z) => {
      const u = clamp((x - origin[0]) / cell, 0, width - 1), v = clamp((z - origin[1]) / cell, 0, rows - 1);
      const i = Math.min(width - 2, Math.floor(u)), j = Math.min(rows - 2, Math.floor(v));
      const a = at(i, j), b = a + width;
      return blend(blend(values[a], values[a + 1], u - i), blend(values[b], values[b + 1], u - i), v - j);
    };
    function tileSlots([tx, tz]) {
      return I.slots(tx,tz,tileCells,width);
    }
    return { width, rows, count, bounds, at, point, contains, lookup, tileSlots };
  }

  function stitch(doc, L, slots) {
    const { mode = 'average', tolerance = 1e-6 } = doc.stitch;
    const {heights,sharedVertices,mismatchedVertices,maxDelta}=I.stitch(
      doc.tiles.map(tile=>({slots:slots.get(key(tile.at)),heights:tile.heights})),L.count,tolerance);
    if (mode === 'strict' && mismatchedVertices)
      throw new RangeError('Terrain stitch exceeds tolerance at ' + mismatchedVertices + ' shared vertices');
    return { heights, report: { mode, tolerance, sharedVertices, mismatchedVertices, maxDelta } };
  }

  function prepareRoutes(doc, ground) {
    const rows = doc.routes.map(row => {
      const planar = load('KIT.procedural.routes.polyline')(row.points.map(({ at: [x, z] }) => [x, 0, z]));
      const points = [];
      for (const [i, [x, , z]] of planar.points.entries()) {
        let y = ground(x, z);
        if (row.kind === 'river') {
          y -= (row.depth ?? .25) * .25;
          if (i === 0) y = row.waterHeight ?? y;
          else {
            const p = points[i - 1], horizontal = Math.hypot(x - p[0], z - p[2]);
            y = Math.min(y, p[1] - (row.grade ?? .006) * horizontal);
          }
        }
        if (Math.abs(y) > 19990) throw new RangeError('Route elevation exceeds the terrain bounds on ' + row.id);
        points.push([x, y, z]);
      }
      return { row, planar, points, index: load('KIT.procedural.contacts.field')([{ id: row.id, points: planar.points }]) };
    });
    function field(kind) {
      const active = rows.filter(({ row }) => row.kind === kind), maxWidth = Math.max(0, ...active.map(({ row }) => row.width));
      const index = load('KIT.procedural.contacts.field')(active.map(({ row, planar }) => ({ id: row.id, points: planar.points })));
      const lookup = new Map(active.map(item => [item.row.id, item]));
      return (x, z, padding = 0) => {
        const hit = index.nearest([x, 0, z], maxWidth + padding);
        if (!hit) return null;
        const { row, planar, points } = lookup.get(hit.id);
        const [a, b] = planar.points.slice(hit.segment, hit.segment + 2);
        const u = load('KIT.V.dist')(a, hit.point) / load('KIT.V.dist')(a, b), y = blend(points[hit.segment][1], points[hit.segment + 1][1], u);
        return { distance: hit.distance, y, width: row.width, depth: row.depth ?? .25 };
      };
    }
    return { rows, river: field('river'), road: field('road') };
  }

  function selectedMasks(doc, { L, height, moisture, depth, routes, paint }) {
    const byId = new Map(routes.rows.map(item => [item.row.id, item.index]));
    const slope = (x, z) => {
      const h = doc.grid.cell, [x0, , z0] = L.bounds.min, [x1, , z1] = L.bounds.max;
      const a = Math.max(x0, x - h), b = Math.min(x1, x + h), c = Math.max(z0, z - h), d = Math.min(z1, z + h);
      return Math.hypot((height(b, z) - height(a, z)) / (b - a), (height(x, d) - height(x, c)) / (d - c));
    };
    const sources = { height, slope, moisture, incision: L.lookup(depth) };
    const masks = Object.fromEntries(doc.masks.map(row => {
      if (row.source === 'paint') return [row.id, paint[row.id]];
      const [low, high] = row.range, feather = row.feather ?? 0;
      const f = row.source === 'route' ? (x, z) => byId.get(row.route).nearest([x, 0, z], Math.max(0, high + feather))?.distance ?? Infinity
        : sources[row.source];
      return [row.id, (x, z) => {
        const n = f(x, z);
        return Number.isFinite(n)?I.mask(n,low,high,feather):0;
      }];
    }));
    return masks;
  }

  function scatter(doc, { L, height, biome, masks, routes, tileGrid }) {
    const overrides = new Map(doc.replacements.map(row => [row.id, row.prototypeId]));
    const prototypeById = new Map(doc.prototypes.map(row => [row.id, row]));
    const choices = new Map(doc.prototypes.map(row => [row.id, load('KIT.procedural.populations.mix')(row.variants.map(variant => ({
      key: variant.id, weight: variant.weight ?? 1
    })), { seed: hash(row.id, doc.seed) })]));
    const records = new Map(doc.tiles.map(tile => [key(tile.at), []]));
    const used = new Set(), work = [];
    let removed = 0, total = 0;
    function place(id, group, defaultPrototype, point, yaw, scale, seed) {
      const tile = tileGrid.index([point[0], point[2]]).map((n, k) => clamp(n, 0, doc.grid.size[k] - 1));
      if (overrides.has(id)) used.add(id);
      const prototypeId = overrides.has(id) ? overrides.get(id) : defaultPrototype;
      if (prototypeId === null) { removed++; return; }
      if (++total > 24000) throw new RangeError('Terrain set exceeds its instance budget');
      const variant = choices.get(prototypeId)([point[0], point[2]], seed);
      const row = prototypeById.get(prototypeId).variants.find(row => row.id === variant);
      records.get(key(tile)).push({ id, group, point, yaw, scale, prototypeId, variant, lods: row.lods });
    }
    for (const layer of doc.scatter) {
      const clear = layer.clearance ?? 0;
      const plan = load('KIT.procedural.populations.layout')([L.bounds], (x, z) => {
        if (!L.contains(x, z)) return null;
        if (layer.biomes && !layer.biomes.includes(biome(x, z))) return null;
        const local = layer.mask ? masks[layer.mask](x, z) : 1;
        if (!local) return null;
        for (const field of [routes.road, routes.river]) {
          const hit = field(x, z, clear);
          if (hit && hit.distance < hit.width / 2 + clear) return null;
        }
        return { density: layer.density * local };
      }, { seed: hash(layer.id, doc.seed), ...layer.options });
      work.push({ id: layer.id, ...plan.sampling, placed: plan.instances.length });
      for (const item of plan.instances) {
        const [x, z] = item.point;
        place('scatter/' + layer.id + '/' + item.key, layer.id, layer.prototypeId,
          [x, height(x, z), z], item.yaw, item.scale, item.seed);
      }
    }
    for (const { row, planar } of routes.rows) {
      if (row.kind !== 'buildings') continue;
      // Keep stations local to each control-point pair so other spans do not renumber.
      for (let i = 0; i < planar.points.length - 1; i++) {
        const a = planar.points[i], b = planar.points[i + 1], leg = load('KIT.procedural.routes.polyline')([a, b]);
        const count = Math.floor(leg.length / row.spacing);
        if (count > 4096) throw new RangeError('Terrain frontage exceeds its station budget');
        const sides = row.side === 'both' ? [-1, 1] : [row.side === 'left' ? -1 : 1];
        const span = row.points[i].id + ':' + row.points[i + 1].id;
        for (let j = 0; j < count; j++) for (const side of sides) {
          const anchor = leg.sample((j + .5) * row.spacing / leg.length);
          const [x, , z] = load('KIT.V.mad')(anchor.point, load('KIT.V.cross')(anchor.tangent, [0, 1, 0]), side * (row.width / 2 + (row.setback ?? 0)));
          if (!L.contains(x, z)) continue;
          const id = 'frontage/' + row.id + '/' + span + '/' + j + '/' + (side > 0 ? 'right' : 'left'), seed = hash(id, doc.seed);
          place(id, row.id, row.prototypeId, [x, height(x, z), z], Math.atan2(anchor.tangent[0], anchor.tangent[2]), 1, seed);
        }
      }
    }
    for (const list of records.values()) list.sort((a, b) => cmp(a.id, b.id));
    return { records, report: { total, layers: work, replacements: used.size, removed,
      unmatched: [...overrides.keys()].filter(id => !used.has(id)).sort(cmp) } };
  }

  function bake(source) {
    const doc = load('KIT.procedural.terrainSet.create')(source), L = lattice(doc.grid), { cell, origin, tileCells, size } = doc.grid;
    const tileGrid = load('KIT.procedural.chunks.grid')({ dimensions: 2, size: cell * tileCells, origin });
    const slots = new Map(doc.tiles.map(row => [key(row.at), L.tileSlots(row.at)]));
    const input = stitch(doc, L, slots), base = L.lookup(input.heights);
    const brushes = doc.masks.filter(row => row.source === 'paint');
    const brushPoints = brushes.reduce((n, row) => n + row.strokes.reduce((m, s) => m + s.points.length, 0), 0);
    if (brushPoints * L.count > 16000000) throw new RangeError('Terrain set exceeds its painted mask sample budget');
    const paint = Object.fromEntries(brushes.map(row => {
      const mask = load('KIT.procedural.masks.compose')(row.strokes);
      const sample = Float64Array.from({ length: L.count }, (_, i) => mask.weight(L.point(i)));
      return [row.id, L.lookup(sample)];
    }));
    let depth = new Float64Array(L.count), watershed;
    if (doc.erosion || doc.masks.some(row => row.source === 'moisture')) {
      watershed = load('KIT.procedural.hydrology.analyze')(base, { bounds: L.bounds, cell, origin, maxCells: L.count });
      if (doc.erosion) {
        const { protect, ...options } = doc.erosion;
        const protectMask = protect === undefined ? null : paint[protect];
        depth = load('KIT.procedural.hydrology.incise')(watershed, { ...options, ...(protectMask && { allow: (x, z) => protectMask(x, z) < .5 }) }).depth;
      }
    }
    const {soil,...erosion}=I.erode(input.heights,Array.from(depth));
    const routes = prepareRoutes(doc, L.lookup(soil));
    const road = new Float64Array(L.count), river = new Float64Array(L.count), heights = soil.slice();
    const empty={distance:0,width:0,depth:0,y:0};
    for(let i=0;i<L.count;i++){
      const [x,z]=L.point(i);
      const result=I.carve(soil[i],routes.river(x,z)??empty,routes.road(x,z)??empty);
      heights[i]=result.height;
      road[i]=result.road;
      river[i]=result.river;
    }
    const height = L.lookup(heights);
    const moisture = (x, z) => {
      const hit = routes.river(x, z, 3);
      return I.moisture(watershed?.wetness(x,z)??0,hit?.distance??0,hit?.width??0);
    };
    const masks = selectedMasks(doc, { L, height, moisture, depth, routes, paint });
    const biomes = load('KIT.procedural.biomes.create')({ fallback: doc.biomes.fallback, regions: doc.biomes.regions.map(row => ({
      id: row.id, bounds: L.bounds, weight: (x, y, z) => (row.weight ?? 1) * masks[row.mask](x, z)
    })) });
    const biome = (x, z) => biomes.sample(x, height(x, z), z).biome;
    const populations = scatter(doc, { L, height, biome, masks, routes, tileGrid });
    const sampled = Object.fromEntries(Object.entries(masks).map(([name, fn]) => [name,
      Float64Array.from({ length: L.count }, (_, i) => fn(...L.point(i)))]));
    const zones = Array.from({ length: L.count }, (_, i) => biome(...L.point(i)));
    const normals=I.normals(heights,L.width,L.rows,cell);
    const tiles = doc.tiles.map(row => {
      const { at } = row, ids = slots.get(key(at)), cuts = [];
      const min = L.point(ids[0]), max = L.point(ids.at(-1));
      for (const { row, points } of routes.rows) for (let i = 0; i < points.length - 1; i++) {
        const a = points[i], b = points[i + 1], t = I.clip(a, b, min, max);
        if (!t.length) continue;
        const ends = t.map(u => load('KIT.V.lerp')(a, b, u));
        const middle = load('KIT.V.lerp')(...ends, .5);
        const owner = tileGrid.index([middle[0], middle[2]]).map((n, k) => clamp(n, 0, size[k] - 1));
        if (owner.some((n, k) => n !== at[k])) continue;
        if (row.kind !== 'river') for (const p of ends) p[1] = height(p[0], p[2]);
        cuts.push({ id: row.id, span: row.points[i].id + ':' + row.points[i + 1].id, kind: row.kind,
          t, points: ends, width: row.width });
      }
      return { format: tileFormat, version: 1, at, origin: min, gridOrigin: origin, cell, tileCells, heights: ids.map(i => heights[i]),
        normals: ids.flatMap(i => normals[i]), biomes: ids.map(i => zones[i]), masks: Object.fromEntries(Object.entries(sampled)
          .map(([name, values]) => [name, ids.map(i => values[i])])),
        road: ids.map(i => road[i]), river: ids.map(i => river[i]), routes: cuts, instances: populations.records.get(key(at)) };
    });
    return freeze({ id: doc.id, revision: load('KIT.procedural.terrainSet.revision')(doc), grid: doc.grid, tiles,
      report: { shared: input.report, erosion, samples: L.count, populations: populations.report,
        routes: routes.rows.map(({ row, planar, points }) => ({ id: row.id, kind: row.kind, length: planar.length,
          points: row.points.map(({ id }, i) => ({ id, at: row.kind === 'river' ? points[i] :
            [points[i][0], height(points[i][0], points[i][2]), points[i][2]] })) })) } });
  }

  provide('KIT.procedural.terrainSet.bake',bake,{partial:true});
}
