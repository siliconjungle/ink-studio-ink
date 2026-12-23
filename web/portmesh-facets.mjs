import {point,xyz,box,bounds as unpackBounds} from './geometry-values.mjs';
import {freeze} from './portmesh-health.mjs';

export function facets(I,load){
  const EPS=1e-12;
  const fail = s => {
    throw new RangeError('Facets: ' + s);
  };
  const vec = p => Array.isArray(p) && p.length === 3 && p.every(x => Number.isFinite(x) && Math.abs(x) <= 1e6);
  const num = (x, a, b, label) => {
    if (!Number.isFinite(x) || x < a || x > b) fail('invalid ' + label);
    return x;
  };
  const budget = (x, max, label) => {
    num(x, 1, max, label);
    if (!Number.isSafeInteger(x)) fail('invalid ' + label);
    return x;
  };
  const rgb = c => {
    if (typeof c === 'string' && /^#[\da-f]{6}$/i.test(c)) c = [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16));
    if (!vec(c) || c.some(x => x < 0 || x > 255)) fail('expected RGB bytes or #RRGGBB');
    return c.slice();
  };
  function compile(points, faces, { maxFacets = 50000, maxVertices = 100000, stats = {}, ids } = {}) {
    budget(maxFacets, 500000, 'facet budget');
    budget(maxVertices, 1000000, 'vertex budget');
    if (
      !Array.isArray(points) ||
      points.length > maxVertices ||
      !points.every(vec) ||
      !Array.isArray(faces) ||
      faces.length > maxFacets
    )
      fail('invalid geometry or facet/vertex budget exceeded');
    if (
      ids !== undefined &&
      (!Array.isArray(ids) ||
        ids.length !== faces.length ||
        ids.some(id => typeof id !== 'string' || !id.length || id.length > 256) ||
        new Set(ids).size !== ids.length)
    )
      fail('invalid facet IDs');
    const vertices = points.map(p => p.slice()),
      facets = [];
    for (const [id, indices] of faces.entries()) {
      if (
        !Array.isArray(indices) ||
        indices.length !== 3 ||
        !indices.every(i => Number.isSafeInteger(i) && i >= 0 && i < vertices.length)
      )
        fail('invalid triangle index');
    }
    const surface=I.surface(vertices.map(point),faces);
    for(const f of surface.facets)facets.push({id:ids?ids[f.id]:String(f.id),indices:faces[f.id].slice(),
      center:xyz(f.center),normal:xyz(f.normal),area:f.area});
    return freeze({format:'ink-studio/faceted-surface',version:1,vertices,facets,
      bounds:vertices.length?unpackBounds(surface.bounds):null,stats:{...stats,vertices:vertices.length,facets:facets.length}});
  }
  function fromSdf(
    source,
    {
      bounds,
      size = 0.3,
      orientation = [0, 0, 0],
      origin,
      method = 'dualContour',
      iso = 0,
      refine = 2,
      maxCells = 150000,
      maxSamples = 2000000,
      maxFacets = 50000,
      maxVertices = 100000,
      normal
    } = {}
  ) {
    const fn = typeof source === 'function' ? source : source?.sd?.bind(source);
    if (!fn || !vec(bounds?.min) || !vec(bounds?.max) || bounds.min.some((v, i) => v >= bounds.max[i]))
      fail('expected a signed field and ordered bounds');
    const cell = typeof size === 'number' ? [size, size, size] : size;
    if (!vec(cell) || cell.some(v => v < 0.0001 || v > 1e4) || Math.max(...cell) / Math.min(...cell) > 32)
      fail('expected positive facet sizes with aspect ratio at most 32');
    if (!['dualContour', 'surfaceNets'].includes(method) || (normal !== undefined && typeof normal !== 'function'))
      fail('invalid extraction method/normal');
    budget(maxCells, 1000000, 'cell budget');
    budget(maxSamples, 14000000, 'sample budget');
    budget(maxFacets, 500000, 'facet budget');
    budget(maxVertices, 1000000, 'vertex budget');
    num(iso, -1e6, 1e6, 'iso value');
    num(refine, 0, 8, 'refinement');
    if (!Number.isInteger(refine)) fail('invalid refinement');
    if(!vec(orientation))fail('expected XYZ orientation in radians');
    const grid=I.frame(point(orientation),box(bounds),point(cell));
    const at=origin??xyz(grid.origin);
    if(!vec(at))fail('invalid grid origin');
    grid.origin=point(at);
    const world=p=>xyz(I.world(grid,point(p)));
    const domain=I.domain(grid,box(bounds));
    const extracted=load('KIT.procedural.geometry.'+method)((x,y,z)=>fn(...world([x,y,z])),unpackBounds(domain.box),{
      cell:1,iso,refine,maxCells,maxSamples,latticeBounds:unpackBounds(domain.lattice),
      ...(normal&&{normal:(x,y,z)=>{
        const n=normal(...world([x,y,z]));
        if(!vec(n)||I.magnitude(point(n))<EPS)fail('invalid normal');
        return xyz(I.localNormal(grid,point(n)));
      }})
    });
    return compile(extracted.points.map(world), extracted.triangles, {
      maxFacets,
      maxVertices,
      stats: {
        method,
        cells: extracted.work.cells,
        samples: extracted.work.samples,
        activeCells: extracted.work.active,
        size: cell.slice(),
        orientation: orientation.slice()
      }
    });
  }
  function fromMesh(source, options = {}) {
    let points = source?.points ?? source?.vertices,
      faces = source?.faces ?? source?.triangles;
    const packed = source?.pos ?? source?.positions,
      indices = source?.tri;
    const maxV = budget(options.maxVertices ?? 100000, 1000000, 'vertex budget'),
      maxF = budget(options.maxFacets ?? 50000, 500000, 'facet budget');
    if (
      (packed && packed.length > maxV * 3) ||
      (indices && indices.length > maxF * 3) ||
      (faces && faces.length > maxF * (typeof faces[0] === 'number' ? 3 : 1))
    )
      fail('mesh budget exceeded');
    if (packed) {
      if ((!ArrayBuffer.isView(packed) && !Array.isArray(packed)) || packed.length % 3)
        fail('invalid packed positions');
      points = Array.from({ length: packed.length / 3 }, (_, i) => Array.from(packed.slice(i * 3, i * 3 + 3)));
    }
    const flat = indices ?? (ArrayBuffer.isView(faces) || typeof faces?.[0] === 'number' ? faces : null);
    if (flat) {
      if (flat.length % 3) fail('invalid packed triangles');
      faces = Array.from({ length: flat.length / 3 }, (_, i) => Array.from(flat.slice(i * 3, i * 3 + 3)));
    }
    if (!faces && packed && points.length % 3) fail('triangle streams need complete vertex triples');
    if (!faces && packed) faces = Array.from({ length: points.length / 3 }, (_, i) => [i * 3, i * 3 + 1, i * 3 + 2]);
    return compile(points, faces, options);
  }
  function validated(plan) {
    if (
      plan?.format !== 'ink-studio/faceted-surface' ||
      plan.version !== 1 ||
      !Array.isArray(plan.facets) ||
      plan.facets.length > 500000
    )
      fail('expected a faceted surface');
    return compile(
      plan.vertices,
      plan.facets.map(f => f.indices),
      { maxFacets: 500000, maxVertices: 1000000, ids: plan.facets.map(f => f.id) }
    );
  }
  function appearance(
    plan,
    {
      palette = ['#496975', '#779386', '#d5b37a'],
      color,
      grouping = 'normal',
      normalAngle = 0.35,
      groupSize = 0.6,
      seed = 1,
      variation = 0.06,
      light = [-0.5, 0.8, 0.45],
      ambient = 0.3,
      shadeSteps = 6,
      emissive = false
    } = {}
  ) {
    if (!Array.isArray(palette) || !palette.length || palette.length > 256) fail('invalid palette');
    const colors = palette.map(rgb);
    if (color !== undefined && typeof color !== 'function') color = rgb(color);
    if (typeof grouping !== 'function' && !['normal', 'spatial', 'facet'].includes(grouping))
      fail('unknown color grouping');
    num(normalAngle, 0.02, Math.PI / 2, 'normal angle');
    num(groupSize, 0.0001, 1e5, 'group size');
    num(seed, 0, 4294967295, 'seed');
    if (!Number.isInteger(seed)) fail('invalid seed');
    num(variation, 0, 0.5, 'variation');
    num(ambient, 0, 1, 'ambient');
    budget(shadeSteps, 64, 'shade steps');
    if (!vec(light) || I.magnitude(point(light)) < EPS || typeof emissive !== 'boolean') fail('invalid lighting');
    const spatial=grouping==='spatial';
    const quantized=spatial||grouping==='normal'?I.groups(plan.facets.map(f=>point(spatial?f.center:f.normal)),normalAngle,groupSize,spatial):null;
    const slots=new Map(),custom=[],keys=[];
    for(const [i,f] of plan.facets.entries()){
      const group=typeof grouping==='function'?grouping(f):quantized?xyz(quantized[i]).join('/'):f.id;
      if (
        !['string', 'number'].includes(typeof group) ||
        !String(group).length ||
        String(group).length > 256 ||
        (typeof group === 'number' && !Number.isFinite(group))
      )
        fail('invalid group key');
      const key=String(group);
      if(!slots.has(key))slots.set(key,slots.size);
      keys.push(slots.get(key));
      if(color)custom.push(point(typeof color==='function'?rgb(color(Object.freeze({...f,group:key}))):color));
    }
    const names=[...slots.keys()];
    const codes=names.map(key=>Array.from({length:key.length},(_,i)=>key.charCodeAt(i)));
    const tint=I.paint({light:point(light),steps:shadeSteps,seed,ambient,variation,emissive},
      plan.facets.map(f=>point(f.normal)),codes,keys,colors.map(point),custom);
    const rows=tint.map((row,i)=>({facet:plan.facets[i],group:names[row.group],color:xyz(row.tint),albedo:xyz(row.base)}));
    return {rows,groups:names.map((key,index)=>({key,index}))};
  }
  function draw(B, input, options = {}) {
    if (!B?.dab) fail('draw needs a native builder');
    const plan = validated(input),
      paint = appearance(plan, options),
      opacity = num(options.opacity ?? 1, 0.001, 4, 'opacity'),
      first = B.count(),
      ranges = [];
    for (const row of paint.rows) {
      const f = row.facet,
        index = B.count();
      load('KIT.surfacePatches.triangle')(
        B,
        f.indices.map(i => plan.vertices[i]),
        {
          normal: f.normal,
          color: row.color,
          albedo: xyz(I.linearRGB(point(row.albedo))),
          opacity,
          target: { entity: options.object ?? 'facets', surface: f.id },
          animation: { ...options.animation, em: options.emissive === true },
          object: options.object ?? 'facets',
          material: options.material ?? 'faceted-surface',
          finish: options.finish,
          light: options.light
        }
      );
      ranges.push({ id: f.id, group: row.group, first: index, end: B.count() });
    }
    return {
      first,
      end: B.count(),
      ids: I.ids(first,B.count()-first),
      facets: ranges,
      groups: paint.groups
    };
  }
  function toMesh(input, options = {}) {
    const plan = validated(input),
      paint = appearance(plan, { ...options, emissive: true, variation: options.variation ?? 0 }),
      data=I.materials(paint.rows.map(row=>point(row.color)));
    if(data.first.length>65535)fail('material budget exceeded');
    const mats=data.first.map((slot,i)=>({name:paint.rows[slot].group,rgb:xyz(data.colors[i])}));
    return load('KIT.mesh.make')(plan.vertices.flat(),paint.rows.flatMap(row=>row.facet.indices),null,data.slots,
      mats.length?mats:[{name:'empty',rgb:[0,0,0]}]);
  }
  return {fromMesh,fromSdf,appearance:(input,options)=>appearance(validated(input),options),toMesh,draw};
}
