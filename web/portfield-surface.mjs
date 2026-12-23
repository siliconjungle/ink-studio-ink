import {freeze} from './portfield-data.mjs';
import {hash,array,xyz} from './portfield-sample.mjs';
const point3=([x,y,z=0])=>({x,y,z});
export function installSurface({ink,provide}){
  const S=ink('portfield_sample');
  const V={len:a=>S.length3(xyz(a)),dist:(a,b)=>S.dist(xyz(a),xyz(b))};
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
    const points=Array.from({length:vertices},(_,i)=>xyz(positions.slice(i*3,i*3+3)));
    const packed=brushes.map(({triangle,weights,sigma:[x,y],direction,color,opacity})=>
      ({triangle,weights:xyz(weights),x,y,direction:xyz(direction),color,opacity}));
    const result=ink('portfield_paint').bake(points,Array.from(indices),packed,maxTraversals);
    if(result.error===1)throw new RangeError('Surface paint cannot anchor to a degenerate triangle');
    if(result.error===2)throw new RangeError('Surface paint exceeds its traversal budget');
    cornerTints.set(result.cornerTints);
    return {cornerTints,tintBlend:'alpha-blend',work:{marks:brushes.length,
      paintedVertices:result.paintedVertices,traversals:result.traversals}};
  }

  const finite = n => Number.isFinite(n) && Math.abs(n) <= 1e6,
    budget = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;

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

    const P=ink('portfield_poisson'),zero=point3([0,0]),blank={position:zero,radius:0};
    const c=P.config({low:point3(bounds.min),high:point3(bounds.max),width:zero,scale:point3([...unit,1]),
      min:minRadius,max:maxRadius,fixed,dim:dimensions,key:hash(S,'bridson-poisson',seed),
      maxChecks,maxTrials,maxPoints,attempts,reseed,seeds:seeds.length});
    if(array(c.width).some(d=>!Number.isFinite(d)||d/maxRadius>1e13))
      throw new Error('Poisson lattice exceeds its coordinate budget');
    const unpack=p=>Object.freeze(array(p).slice(0,dimensions));
    function finish({status,trials,checks,restarts},samples){
      if(status===4)throw new Error('Poisson seed violates its bounds, mask or spacing');
      return Object.freeze({status:['','complete','point-limit','budget'][status],samples:Object.freeze(samples),
        work:Object.freeze({trials,checks,restarts})});
    }
    if(fixed&&!mask){
      const {state,samples}=P.fixed(c,seeds.map(point3));
      return finish(state,samples.map(({point,radius})=>Object.freeze({point:unpack(point),radius})));
    }
    // Callback bridge. Preserve the frozen point object passed to both callbacks
    // and returned to callers. Ink drives trial generation and acceptance.
    const cells=new Map(),active=[],samples=[];
    const id=({x,y,z})=>x+':'+y+':'+z;
    let state=P.start();
    while(!state.status){
      state=P.select(state,c);
      if(state.status)break;
      const trial=P.propose(state,c,seeds[state.count]?point3(seeds[state.count]):zero,active[state.index]??blank);
      if(trial.state.status)return finish(trial.state,samples);
      const point=trial.inside?unpack(trial.point):null;
      let decision;
      if(!point||(mask&&!mask(point)))decision=P.reject(trial.state,c);
      else {
        const r=fixed?radius:radius(point);
        if(!Number.isFinite(r)||r<minRadius||r>maxRadius)throw new Error('Sample radius is outside its declared bounds');
        const record={position:trial.position,radius:r};
        const {cell,keys}=P.neighborhood(record.position,c);
        decision=P.check(trial.state,c,record,keys.flatMap(k=>cells.get(id(k))??[]));
        if(decision.store){
          if(!cells.has(id(cell)))cells.set(id(cell),[]);
          cells.get(id(cell)).push(record);
          active.push(record);
          samples.push(Object.freeze({point,radius:r}));
        }
      }
      if(decision.retire){active[state.index]=active.at(-1);active.pop();}
      state=decision.state;
    }
    return finish(state,samples);
  }

  const coord = n => Number.isFinite(n) && Math.abs(n) <= 1e6,
    point = (p, dimension=3) => Array.isArray(p) && p.length === dimension && p.every(coord),
    limit = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;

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
    const {indices,levels,comparisons,removals}=ink('portfield_eliminate').eliminate(input.map(point3),weights??[],
      {count,radius:radius??0,power,progressive,maxChecks,three:dimension===3});
    if(comparisons>maxChecks)throw new Error('Sample elimination exceeds its comparison budget');
    return freeze({indices,points:indices.map(i=>input[i].slice()),levels,work:{comparisons,removals}});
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
  provide('KIT.procedural.sampling.bakeSurfacePaint',bakeSurfacePaint);
  provide('KIT.procedural.sampling.eliminate',eliminate);
  provide('KIT.procedural.sampling.poisson',poisson);
}
