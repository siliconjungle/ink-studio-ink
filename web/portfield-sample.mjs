import {freeze} from './portfield-data.mjs';
import {numberValue} from './numeric-values.mjs';

export const xyz=([x,y,z])=>({x,y,z}),array=({x,y,z})=>[x,y,z].map(numberValue);
export const hash=(I,text,seed)=>I.seed(Array.from(text,c=>c.charCodeAt(0)),seed>>>0);
export function sampling(I){
  const limit=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  const point=(p,d)=>Array.isArray(p)&&p.length===d&&p.every(n=>Number.isFinite(n)&&Math.abs(n)<=1e6);
  const validId=id=>typeof id==='string'&&!['__proto__','constructor','prototype'].includes(id)&&/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(id);
  const interval = value => Array.isArray(value) && value.length === 2 &&
    Number.isFinite(value[0]) && Number.isFinite(value[1]) && value[0] <= value[1];

  function centeredGridRange(domain, count, region = domain) {
    if (!interval(domain) || domain[0] === domain[1] ||
        !Number.isFinite(domain[1] - domain[0]) || !interval(region) ||
        !Number.isSafeInteger(count) || count < 1)
      throw new Error('A centered grid needs finite intervals and a positive sample count');

    return [I.boundary(...domain,count,region[0],false),I.boundary(...domain,count,region[1],true)];
  }
  function samplePatch(spec,emit){
    const {
      u = [0, 1],
      v = [0, 1],
      steps = [1, 1],
      spacing,
      jitter = 0,
      seed = 0,
      curvature = 0,
      sample,
      accept = () => true,
      maxDepth = 24,
      maxSamples = 1000000
    } = spec || {};
    if (
      ![u, v].every(a => Array.isArray(a) && a.length === 2 && a.every(Number.isFinite) && a[0] < a[1]) ||
      !Array.isArray(steps) ||
      steps.length !== 2 ||
      !steps.every(n => Number.isSafeInteger(n) && n > 0 && n <= 4096) ||
      !Number.isFinite(spacing) ||
      spacing <= 0 ||
      !Number.isFinite(jitter) || jitter < 0 || jitter > 1 ||
      !Number.isSafeInteger(seed) ||
      !Number.isFinite(curvature) || curvature < 0 || curvature > 100 ||
      typeof sample !== 'function' ||
      typeof accept !== 'function' ||
      typeof emit !== 'function' ||
      !Number.isSafeInteger(maxDepth) ||
      maxDepth < 1 ||
      maxDepth > 30 ||
      !Number.isSafeInteger(maxSamples) ||
      maxSamples < 1
    )
      throw new Error('Invalid parametric sample patch');
    let count = 0,
      visits = 0;
    const at = (x, y) => {
      const p = sample(x, y);
      if (!Array.isArray(p) || p.length !== 3 || !p.every(Number.isFinite))
        throw new Error('Parametric samples must be finite 3D points');
      return p;
    };
    function patch(x0, x1, y0, y1, a, b, c, d, depth) {
      if (++visits > maxSamples * 8) throw new Error('Parametric sampling work budget exceeded');
      const x = (x0 + x1) / 2,
        y = (y0 + y1) / 2,
        left = at(x0, y),
        right = at(x1, y),
        low = at(x, y0),
        high = at(x, y1),
        mid = at(x, y);
      const split=I.split(...[a,b,c,d,left,right,low,high,mid].map(xyz),spacing,curvature);
      if(split){
        if (depth >= maxDepth || x === x0 || x === x1 || y === y0 || y === y1)
          throw new Error('Parametric sampling cannot meet spacing within its depth budget');
        if(split===1) {
          patch(x0, x, y0, y1, a, low, high, d, depth + 1);
          patch(x, x1, y0, y1, low, b, c, high, depth + 1);
        } else {
          patch(x0, x1, y0, y, a, b, right, left, depth + 1);
          patch(x0, x1, y, y1, left, right, c, d, depth + 1);
        }
        return;
      }
      let u = x, v = y;
      if (jitter) {
        const key=hash(I,JSON.stringify([x0,x1,y0,y1]),seed);
        u=I.jitter(x,x0,x1,jitter,key,0);
        v=I.jitter(y,y0,y1,jitter,key,1);
      }
      if (accept(u, v)) {
        if (count >= maxSamples) throw new Error('Parametric sample budget exceeded');
        emit(jitter ? at(u, v) : mid, u, v);
        count++;
      }
    }
    for (let i = 0; i < steps[0]; i++)
      for (let j = 0; j < steps[1]; j++) {
        const x0 = u[0] + ((u[1] - u[0]) * i) / steps[0],
          x1 = u[0] + ((u[1] - u[0]) * (i + 1)) / steps[0],
          y0 = v[0] + ((v[1] - v[0]) * j) / steps[1],
          y1 = v[0] + ((v[1] - v[0]) * (j + 1)) / steps[1];
        patch(x0, x1, y0, y1, at(x0, y0), at(x1, y0), at(x1, y1), at(x0, y1), 0);
      }
    return count;
  }
  function patch(spec) {
    const out = [];
    samplePatch({ jitter: 1, ...spec }, (p, u, v) => out.push({ point: p.slice(), uv: [u, v] }));
    return freeze(out);
  }

  function grid({bounds, id, origin, step, radius = 0, jitter = 0, seed = 0, accept} = {}) {
    const size = bounds?.min?.length;
    checkGrid([2, 3].includes(size), 'A scatter grid needs 2D or 3D bounds');
    const axis = vector => Array.isArray(vector) && vector.length === size && Array.from(vector).every(Number.isFinite);
    const spacing = typeof step === 'number' ? Array(size).fill(step) : step;
    checkGrid(axis(bounds.min) && axis(bounds.max) &&
      bounds.min.every((n, i) => n < bounds.max[i]) && axis(origin) && axis(spacing) &&
      spacing.every(n => n > 0) && validId(id) && id.length <= 55 && Number.isSafeInteger(seed) &&
      Number.isFinite(jitter) && jitter >= 0 && jitter <= 1 && Number.isFinite(radius) && radius >= 0 &&
      Math.min(...spacing) * (1 - jitter) >= radius && (accept === undefined || typeof accept === 'function'),
    'A scatter grid needs an ID, finite origin and positive step with enough room for its radius and jitter');
    const spans=origin.map((n,i)=>I.span(bounds.min[i],bounds.max[i],n,spacing[i],jitter));
    const first=spans.map(r=>r.lo),last=spans.map(r=>r.hi);
    const counts = first.map((n, i) => Math.max(0, last[i] - n + 1));
    const count = counts.reduce((a, b) => a * b, 1);
    checkGrid([...first, ...last].every(n => limit(n, -1e9, 1e9)) && count <= 100000,
      'Scatter grid exceeds its cell budget or coordinate range');
    const samples = [], report = {mode: 'grid', candidates: count, outside: 0, masked: 0};
    for (let index = 0; index < count; index++) {
      const coordinates=I.cell(index,first,counts);
      const key = id + '.' + coordinates.join('.');
      const point=I.scatter(coordinates,origin,spacing,jitter,hash(I,key,seed));
      if (point.some((n, i) => n < bounds.min[i] || n > bounds.max[i])) report.outside++;
      else if (accept && !accept(point)) report.masked++;
      else samples.push({id: key, point, cell: coordinates});
    }
    return freeze({samples, report: {...report, accepted: samples.length}});
  }

  function checkGrid(condition, message) {
    if (!condition) throw new RangeError(message);
  }

  function triangles(input, { count, seed = 0, accept, maxTriangles = 200000 } = {}) {
    const positions = input?.positions ?? input;
    if (
      !(Array.isArray(positions) || ArrayBuffer.isView(positions)) || !positions.length ||
      positions.length % 9 !== 0 || !limit(maxTriangles, 1, 500000) || positions.length / 9 > maxTriangles ||
      !positions.every(n => Number.isFinite(n) && Math.abs(n) <= 1e6) ||
      !limit(count, 1, 500000) || !Number.isSafeInteger(seed) || (accept !== undefined && typeof accept !== 'function')
    ) throw new Error('Stratified triangles need finite triangle positions, a sample count and a work limit');
    const areas = new Float64Array(positions.length / 9),
      read = i => [positions[i], positions[i + 1], positions[i + 2]],
      key=hash(I,'area-strata',seed);
    let total = 0;
    for (let i = 0; i < areas.length; i++) {
      const a = read(9 * i);
      total += I.area(xyz(a),xyz(read(9*i+3)),xyz(read(9*i+6)));
      areas[i] = total;
    }
    const samples = [];
    if (!total) return Object.freeze(samples);
    let triangle = 0;
    for (let i = 0; i < count; i++) {
      const cumulative = I.stratum(i,count,total,key);
      while (triangle < areas.length - 1 && areas[triangle] <= cumulative) triangle++;
      const hit=I.triangle(...[0,3,6].map(offset=>xyz(read(9*triangle+offset))),key,i);
      const p=array(hit.p),barycentric=array(hit.weights);
      const result = freeze({ key: i, point: p, triangle, barycentric });
      if (!accept || accept(result)) samples.push(result);
    }
    return Object.freeze(samples);
  }

  function lloyd(input, {
    bounds, spacing = 0.1, iterations = 4, amount = 1, mask, density, fixed = [],
    maxCells = 120000, maxChecks = 12000000
  } = {}) {
    if (
      !Array.isArray(input) || !limit(input.length, 1, 12000) || !input.every(p => point(p, 2)) ||
      !point(bounds?.min, 2) || !point(bounds?.max, 2) || bounds.min.some((n, i) => n >= bounds.max[i]) ||
      !Number.isFinite(spacing) || spacing < 1e-6 || !limit(iterations, 1, 128) || !Number.isFinite(amount) || amount < 0 || amount > 1 ||
      [mask, density].some(f => f !== undefined && typeof f !== 'function') ||
      !Array.isArray(fixed) || fixed.length > input.length || fixed.some(i => !limit(i, 0, input.length - 1)) ||
      !limit(maxCells, 1, 250000) || !limit(maxChecks, 1, 60000000)
    ) throw new Error('Lloyd relaxation needs points, a bounded domain, spacing and valid controls');
    const [x0, z0] = bounds.min,
      [x1, z1] = bounds.max,
      columns = I.grid(x0,x1,spacing),
      rows = I.grid(z0,z1,spacing),
      inside = (x, z) => x >= x0 && x <= x1 && z >= z0 && z <= z1 && (!mask || mask(x, z)),
      points = input.map(p => p.slice()),
      pins = new Set(fixed),
      cells = [],
      work = { cells: columns * rows, checks: 0, iterations: 0 };
    if (work.cells > maxCells) throw new Error('Lloyd relaxation exceeds its cell budget');
    if (points.some(p => !inside(...p))) throw new Error('Lloyd sites must be inside the domain');
    for (let z = 0; z < rows; z++)
      for (let x = 0; x < columns; x++) {
        const p = [I.axis(x0,x1,x+.5,columns),I.axis(z0,z1,z+.5,rows)];
        if (!inside(...p)) continue;
        const weight = density ? density(...p) : 1;
        if (!Number.isFinite(weight) || weight < 0 || weight > 1e6) throw new Error('Lloyd density must be finite and nonnegative');
        if (weight > 0) cells.push({x:p[0],y:p[1],z:weight});
      }
    if (cells.length * input.length * iterations > maxChecks)
      throw new Error('Lloyd relaxation exceeds its comparison budget');
    for (let pass = 0; pass < iterations; pass++) {
      const totals=I.centroid(cells,points.map(([x,y])=>({x,y})));
      for (const [i, point] of points.entries()) {
        const total=totals[i].z;
        if (!total || pins.has(i)) continue;
        for (let attempt = 0, step = amount; attempt < 11 && step > 0; attempt++, step *= 0.5) {
          const {x,y}=I.move(...point,totals[i],step),moved=[x,y];
          if (!inside(...moved)) continue;
          points[i] = moved;
          break;
        }
      }
      work.checks += cells.length * points.length;
      work.iterations++;
    }
    return freeze({ points, work });
  }


  return {centeredGridRange,patch,grid,triangles,lloyd,phyllotaxis:phyllotaxis(I)};
}

function phyllotaxis(I){
  const sub=(a,b)=>array(I.sub(xyz(a),xyz(b)));
  const cross=(a,b)=>array(I.cross(xyz(a),xyz(b)));
  const plane=(a,b)=>nonzero(I.plane(xyz(a),xyz(b)));
  const nonzero=p=>p.x||p.y||p.z?array(p):null;
  const fract = n => n - Math.floor(n);
  const clamp = n => Math.max(0, Math.min(1, n));
  const count = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
  const vector = v => (Array.isArray(v) || ArrayBuffer.isView(v)) && v.length === 3 &&
    Array.from(v).every(n => Number.isFinite(n) && Math.abs(n) <= 1e6);
  function check(ok, message) {
    if (!ok) throw new RangeError('Surface phyllotaxis: ' + message);
  }
  const unit=v=>nonzero(I.unit(xyz(v)));
  const segment=(cdf,p)=>{const {x,y}=I.segment(cdf,p);return [x,y];};

  function areaMap(read, [nx, ny], density, exactArea) {
    const grid = exactArea === undefined ? Array.from({ length: ny + 1 }, (_, y) =>
      Array.from({ length: nx + 1 }, (_, x) => read(x / nx, y / ny).point)) : null;
    const rows = [], marginal = [0];
    let area = 0;
    for (let y = 0; y < ny; y++) {
      const cdf = [0], weights = [];
      for (let x = 0; x < nx; x++) {
        let patchArea;
        if (grid) {
          const a = grid[y][x], b = grid[y][x + 1], c = grid[y + 1][x], d = grid[y + 1][x + 1];
          patchArea=I.patchArea(...[a,b,c,d].map(xyz));
        } else patchArea = exactArea / (nx * ny);
        const u = (x + .5) / nx, v = (y + .5) / ny;
        const weight = density ? density({ uv: [u, v], point: read(u, v).point }) : 1;
        check(Number.isFinite(weight) && weight >= 0 && weight <= 1e6, 'density must be in [0, 1000000]');
        cdf.push(cdf.at(-1) + patchArea * weight);
        weights.push(weight);
        area += patchArea;
      }
      rows.push({ cdf, weights });
      marginal.push(marginal.at(-1) + cdf.at(-1));
    }
    const mass = marginal.at(-1);
    check(mass > 0, 'the sampled chart has no positive weighted area');
    return { area: exactArea ?? area, mass, map(u, v) {
      const [y, fy] = segment(marginal, v);
      const { cdf, weights } = rows[y];
      const [x, fx] = segment(cdf, u);
      return { uv: [(x + fx) / nx, (y + fy) / ny], weight: weights[x] };
    } };
  }

  function compile(sample, { capacity, density, resolution = [64, 64], phase = 0, wrapU = false }, exactArea) {
    check(count(capacity, 1, 65536) && Number.isFinite(phase) && typeof wrapU === 'boolean' &&
      (density === undefined || typeof density === 'function') && Array.isArray(resolution) &&
      resolution.length === 2 && Array.from(resolution).every(n => count(n, 1, 256)),
    'expected capacity 1–65536, finite phase, optional density and resolution up to 256×256');
    function read(u, v) {
      const result = sample(u, v), point = result?.point ?? result, { normal, tangent } = result ?? {};
      check(vector(point) && [normal, tangent].every(dir => dir === undefined || vector(dir)),
        'a chart must return finite XYZ samples and directions');
      return { point: Array.from(point), normal: normal === undefined ? null : unit(Array.from(normal)),
        tangent: tangent === undefined ? null : unit(Array.from(tangent)) };
    }
    const carrier = exactArea !== undefined && density === undefined
      ? { area: exactArea, mass: exactArea, map: (u, v) => ({ uv: [u, v], weight: 1 }) }
      : areaMap(read, resolution, density, exactArea);
    const side = wrapU ? fract : clamp, h = 1e-5;
    function at(id) {
      check(count(id, 0, capacity - 1), 'point ID is outside the layout');
      const pos=I.coord(id,phase,capacity),{uv,weight}=carrier.map(pos.x,pos.y);
      const [u, v] = uv, sample = read(u, v);
      const across = sample.tangent ?? sub(read(side(u + h), v).point, read(side(u - h), v).point);
      const along = () => sub(read(u, clamp(v + h)).point, read(u, clamp(v - h)).point);
      const normal = sample.normal ?? unit(cross(across, along()));
      check(normal, 'the sampled surface has no valid normal');
      const inPlane = dir => plane(dir,normal);
      const tangent = inPlane(across) ?? inPlane(along());
      check(tangent, 'the sampled surface has no valid tangent');
      return freeze({ id, uv, point: sample.point, normal, tangent, bitangent: cross(normal, tangent),
        spacing: numberValue(I.spacing(carrier.mass,capacity,weight)) });
    }
    return Object.freeze({ capacity, area: carrier.area, at,
      points(visible = capacity) {
        check(count(visible, 0, capacity), 'visible count is outside the layout');
        return Object.freeze(Array.from({ length: visible }, (_, id) => at(id)));
      }
    });
  }

  function sphere({ center = [0, 0, 0], radius = 1, axis = [0, 1, 0], ...options } = {}) {
    check(vector(center) && vector(axis) && Number.isFinite(radius) && radius >= 1e-6 &&
      Array.from(center).every(n => Math.abs(n) + radius <= 1e6), 'sphere needs a finite center, axis and positive radius');
    const origin = Array.from(center), pole = unit(Array.from(axis));
    check(pole, 'sphere needs a nonzero axis');
    const reference = Math.abs(pole[0]) > .8 ? [0, 0, 1] : [1, 0, 0];
    const right = plane(reference,pole), around = cross(pole, right);
    return compile((u, v) => {
      const row=I.sphere(...[origin,pole,right,around].map(xyz),radius,u,v);
      return {point:array(row.point),normal:array(row.normal),tangent:array(row.tangent)};
    }, { ...options, wrapU: true }, I.sphereArea(radius));
  }

  function surface(chart, options = {}) {
    check(typeof chart === 'function' || typeof chart?.sample === 'function', 'expected a UV sampling function or chart');
    return compile(typeof chart === 'function' ? chart : (u, v) => chart.sample(u, v), options);
  }
  return {sphere,surface};
}
export function installSample({ink,provide}){
  const {phyllotaxis,...api}=sampling(ink('portfield_sample'));
  for(const [key,fn] of Object.entries(api))provide('KIT.procedural.sampling.'+key,fn);
  for(const [key,fn] of Object.entries(phyllotaxis))provide('KIT.procedural.sampling.phyllotaxis.'+key,fn);
}
