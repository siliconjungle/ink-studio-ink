import {point as vec,xyz,pose as asPose} from './geometry-values.mjs';
import {polygon} from './portscene-polygon.mjs';

export function paperNodes(I,{KIT,load},{A,types},value){
  const P=KIT.procedural,triangulate=polygon(I);
  const fail = s => {
    throw new RangeError('Paper relief: ' + s);
  };
  const num = (x, a, b, k) => {
    if (!Number.isFinite(x) || x < a || x > b) fail('invalid ' + k);
    return x;
  };
  const integer = (x, a, b, k) => {
    num(x, a, b, k);
    if (!Number.isSafeInteger(x)) fail('invalid ' + k);
    return x;
  };
  const point = (p, n = 3, limit = 1e5) =>
    Array.isArray(p) && p.length === n && p.every(x => Number.isFinite(x) && Math.abs(x) <= limit);
  const rgb = c => {
    if (typeof c === 'string' && /^#[\da-f]{6}$/i.test(c)) c = [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16));
    if (!point(c) || c.some(x => x < 0 || x > 255)) fail('expected RGB bytes or #RRGGBB');
    return c.slice();
  };

  function limits(raw = {}) {
    return {
      maxLayers: integer(raw.maxLayers ?? 128, 1, 512, 'layer budget'),
      maxVertices: integer(raw.maxVertices ?? 12000, 3, 60000, 'vertex budget'),
      maxTriangles: integer(raw.maxTriangles ?? 60000, 1, 500000, 'triangle budget'),
      maxChecks: integer(raw.maxChecks ?? 16000000, 1, 60000000, 'predicate budget'),
      maxFlips: integer(raw.maxFlips ?? 30000, 1, 200000, 'flip budget')
    };
  }
  function stack(input, raw = {}) {
    const budget = limits(raw),
      gap = num(raw.gap ?? 0.15, 0, 1000, 'layer gap'),
      thickness = num(raw.thickness ?? 0.035, 0, 10, 'thickness');
    if (!Array.isArray(input) || !input.length || input.length > budget.maxLayers)
      fail('expected layers within their budget');
    let vertices = 0,
      triangles = 0,
      checks = 0,
      flips = 0;
    const ids = new Set(),
      layers = [];
    for (const [index, row] of input.entries()) {
      if (!row || typeof row !== 'object') fail('invalid layer');
      const id = row.id ?? 'sheet-' + index;
      if (typeof id !== 'string' || !id.length || id.length > 128 || ids.has(id)) fail('layer IDs must be unique');
      ids.add(id);
      const rings = row.rings ?? (row.profile ? [row.profile] : null);
      if (!Array.isArray(rings) || !rings.length || rings.length > 64) fail('expected boundary rings');
      const copied = rings.map(r => {
        if (!Array.isArray(r) || r.length < 3 || r.length > 2049 || !r.every(p => point(p, 2)))
          fail('invalid planar ring');
        const ring=I.ringData(r.map(([x,y])=>({x,y})),r.length);
        if(!ring.valid)fail('degenerate ring');
        return ring;
      });
      const count = copied.reduce((n, r) => n + r.points.length, 0);
      vertices += count;
      if (count > 2048 || vertices > budget.maxVertices) fail('vertex budget exceeded');
      const reverse=I.reverseRings(copied);
      const canonical=copied.map(({points},i)=>(reverse[i]?points.slice().reverse():points).map(({x,y})=>[x,y]));
      const cap=triangulate(canonical, {
        maxChecks: Math.max(1, budget.maxChecks - checks),
        maxFlips: Math.max(1, budget.maxFlips - flips)
      });
      checks += cap.work.checks;
      flips += cap.work.flips;
      if (checks > budget.maxChecks || flips > budget.maxFlips) fail('triangulation budget exceeded');
      const t = num(row.thickness ?? thickness, 0, 10, 'thickness'),
        depth = num(row.depth ?? I.countFor(index,gap), -1e5, 1e5, 'depth'),
        position = row.position ?? [0, 0, 0],
        rotation = row.rotation ?? [0, 0, 0];
      if (!point(position) || !point(rotation)) fail('invalid layer pose');
      const pose = asPose(types.local({position:[position[0],position[1],I.rebase(position[2],depth)],rotation})),
        color = rgb(row.color ?? '#d1bca0'),
        back = rgb(row.backColor ?? xyz(I.scale(vec(color),.86))),
        edge = rgb(row.edgeColor ?? xyz(I.scale(vec(color),.64)));
      triangles=I.sheetTriangles(triangles,count,cap.triangles.length,!!t);
      if (triangles > budget.maxTriangles) fail('triangle budget exceeded');
      layers.push({
        id,
        rings: canonical,
        points: cap.points,
        triangles: cap.triangles,
        position: position.slice(),
        rotation: rotation.slice(),
        depth,
        thickness: t,
        color,
        backColor: back,
        edgeColor: edge,
        pose
      });
    }
    const plan = P.data.freeze({
      format: 'ink-studio/paper-relief',
      version: 1,
      layers,
      limits: budget,
      stats: { layers: layers.length, vertices, triangles, checks, flips }
    });
    return plan;
  }
  function relief(
    field,
    { bounds, levels, colors = ['#294c65', '#467c87', '#84aba2', '#e8c383'], gap = 0.14, cell = 0.06, ...options } = {}
  ) {
    if (typeof field !== 'function') fail('relief needs a scalar field');
    if (
      !Array.isArray(levels) ||
      !levels.length ||
      levels.length > 64 ||
      !levels.every(Number.isFinite) ||
      levels.some((v, i) => i && v <= levels[i - 1])
    )
      fail('expected increasing relief levels');
    if (!Array.isArray(colors) || !colors.length || colors.length > 256) fail('invalid relief palette');
    num(cell, 0.00001, 1000, 'relief cell');
    const maxCells = integer(options.maxCells ?? 240000, 1, 1000000, 'relief cell budget');
    if (!point(bounds?.min, 2) || !point(bounds?.max, 2) || bounds.min.some((v, i) => v >= bounds.max[i]))
      fail('invalid relief bounds');
    const cells = bounds.max.reduce((n, v, i) => n * I.reliefCount(bounds.min[i],v,cell), 1);
    if (cells * levels.length > maxCells) fail('relief cell budget exceeded');
    const palette = colors.map(rgb),
      layers = [];
    for (const [i, level] of levels.entries()) {
      const rings = load('KIT.paper.cut')((x, y) => I.reliefLevel(level,field(x,y)), { bounds, cell, maxCells: Math.min(500000, maxCells) });
      if (rings.length) layers.push({ id: 'level-' + i, rings, depth: I.countFor(i,gap), color: palette[i % palette.length] });
    }
    if (!layers.length) fail('relief contains no paper');
    return stack(layers, { ...options, gap });
  }

  function world(plan, { background = '#0b1724', camera, draw: settings = {}, ...options } = {}) {
    const bg = rgb(background),
      B = load('makeBuilder')(1,[I.paperBackground(vec(bg)),0xe9d6aa]);
    const batch = load('KIT.paper.draw')(B,plan,settings);
    return B.finish({
      radius: 100,
      dither: 0,
      fog: { c: 0, start: 1, max: 0 },
      look: { pixelSize: 1, clean: 1, splatCoverage: 'continuous' },
      cam: { target: [0, 0, 0.3], dist: 8, yaw: 0.12, pitch: 0.08, ...camera },
      ...(batch.spriteSurfaces && { spriteSurfaces: batch.spriteSurfaces }),
      ...options
    });
  }

  value('paper.stack',({layers,options})=>stack(layers,options));
  value('paper.relief',({source,options},ctx)=>{
    const {levels=[.1,.3,.5],bounds,slice=0,...rest}=options;
    if(!Number.isFinite(slice))throw new RangeError('Paper relief slice must be finite');
    const box=A.sdfExtent(source),sample=A.sdfSampler(source,options.time??ctx.time);
    return relief((x,y)=>sample(x,y,slice),{...rest,levels,bounds:bounds??{min:box.min.slice(0,2),max:box.max.slice(0,2)}});
  });
  value('paper.world',({source,options})=>world(source,options));
}
