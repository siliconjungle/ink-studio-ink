import {point as vec,xyz} from './geometry-values.mjs';

export function textileNodes(I,{KIT,load},value){
  const format='ink-studio/textile',data=KIT.procedural.data;
  const MAX_POINTS=60000;
  const number = (v, min, max) => Number.isFinite(v)&&I.within(v,min,max);
  const integer = (v, min, max) => Number.isSafeInteger(v)&&I.within(v,min,max);
  const vector = (v, n, min, max) =>
    Array.isArray(v) && v.length === n && Array.from(v).every(x => number(x, min, max));
  const point = p => vector(p, 3, -1e5, 1e5);
  const check = (ok, reason) => {
    if (!ok) throw new RangeError('Textile: ' + reason);
  };
  const clamp = t => Math.max(0, Math.min(1, t));
  const uv = (u, v) => [clamp(u), clamp(v)];

  function chartSampler(size, chart) {
    if (chart === undefined) return (u, v) => ({ p: xyz(I.station(u,v,...size)), n: [0, 0, 1] });
    function at(u, v) {
      const sample = chart(u, v);
      const result = Array.isArray(sample) ? { p: sample } : sample;
      check(point(result?.p), 'chart must return a finite point or { p, n }');
      return { p: result.p.slice(), n: result.n };
    }
    return (u, v) => {
      const { p, n } = at(u, v);
      const delta = 0.0001;
      const tangent = (a, b) => I.delta(vec(at(...uv(...a)).p),vec(at(...uv(...b)).p));
      const normal =
        n === undefined ? xyz(I.perpendicular(tangent([u + delta, v], [u - delta, v]), tangent([u, v + delta], [u, v - delta]))) : n;
      check(point(normal) && Math.hypot(...normal) > 1e-15, 'chart normal is degenerate');
      return { p, n: xyz(I.normalize(vec(normal),Math.hypot(...normal))) };
    };
  }

  function make(
    mode,
    {
      size = [4, 3],
      columns = 12,
      rows = 9,
      radius = 0.04,
      lift = 0,
      samples = 4,
      maxPoints = MAX_POINTS,
      chart,
      direction = [1, 0.25],
      mask,
      length = 0.87,
      arch = 0.85,
      flatness = 0.34,
      pattern,
      clearance = 0
    } = {}
  ) {
    check(
      vector(size, 2, 0.01, 1e4) &&
        integer(columns, 1, 128) &&
        integer(rows, 1, 128) &&
        number(radius, 0.0001, 100) &&
        number(lift, -100, 100) &&
        integer(samples, 2, 12) &&
        integer(maxPoints, 2, MAX_POINTS) &&
        (chart === undefined || typeof chart === 'function'),
      'invalid chart size, counts or yarn settings'
    );
    const sample = chartSampler(size, chart),
      threads = [];
    let points = 0,
      crossings = [];
    function strand(family, index, knots, { id = family + ':' + index, depth = radius, tapered = false } = {}) {
      check(points + knots.length <= maxPoints, 'point budget exceeded');
      const stations = knots.map(([u, v, h]) => {
        const { p, n } = sample(u, v);
        const center = xyz(I.yarnPoint(vec(p),vec(n),h,lift));
        check(point(center), 'yarn station exceeds chart bounds');
        return { uv: [u, v], p: center, n };
      });
      for (let i = 1; i < stations.length; i++)
        check(Math.hypot(...xyz(I.delta(vec(stations[i-1].p),vec(stations[i].p)))) > 1e-8, 'chart collapses adjacent yarn stations');
      threads.push({ id, family, index, radius, depth, tapered, stations });
      points += stations.length;
    }

    if (mode === 'stitch') {
      check(
        (typeof direction === 'function' || vector(direction, 2, -1e5, 1e5)) &&
          (mask === undefined || typeof mask === 'function') &&
          number(length, 0.05, 8) &&
          number(arch, 0, 8),
        'invalid stitch direction, mask, length or arch'
      );
      for (let row = 0; row < rows; row++)
        for (let col = 0; col < columns; col++) {
          const u = I.textileUV(col,columns),
            v = I.textileUV(row,rows);
          const d = typeof direction === 'function' ? direction(u, v) : direction;
          check(vector(d, 2, -1e5, 1e5) && Math.hypot(...d) > 1e-8, 'direction must be a nonzero chart-grid vector');
          const knots=[];
          for(const {x,y,z} of I.stitchKnots(u,v,...d,columns,rows,length,radius,arch,samples)){
            if (x < 0 || x > 1 || y < 0 || y > 1) break;
            if (mask) {
              const distance = mask(x, y);
              check(Number.isFinite(distance), 'mask must return a finite signed value');
              if (distance > 0) break;
            }
            knots.push([x,y,z]);
          }
          if (knots.length === samples + 1) strand('stitch', row * columns + col, knots, { tapered: true });
        }
    } else if (mode === 'knit') {
      // A single continuous course. The two legs have opposite depth where adjacent rows cross.
      const loop = [
        [0, 0.05, 0],
        [0.4, 0.23, 2.45],
        [0.25, 0.97, -1.65],
        [0.3, 1.18, -1.12],
        [0.5, 1.29, 0],
        [0.7, 1.18, 1.12],
        [0.75, 0.97, 1.65],
        [0.6, 0.23, -2.45]
      ];
      check(rows * (columns * loop.length * samples + 1) <= maxPoints, 'point budget exceeded');
      for (let row = 0; row < rows; row++) {
        const knots=I.knitCourse(row,columns,loop.map(vec)).map(xyz);
        const path=load('KIT.curve.spline')(knots,samples);
        strand('course',row,I.knitPoints(path,columns,rows,radius));
      }
    } else {
      check(number(flatness, 0.08, 1) && number(clearance, 0, 100), 'invalid weave thickness or clearance');
      const spacing = [size[0] / columns, size[1] / rows],
        margin = spacing.map(pitch => pitch / 2);
      const loom = load('KIT.procedural.interlace.weave')({
        warp: columns,
        weft: rows,
        radius,
        clearance,
        pattern,
        spacing,
        margin,
        transitionSamples: samples,
        u: [1, 0, 0],
        v: [0, 1, 0]
      });
      check(loom.strands.reduce((n, s) => n + s.path.points.length, 0) <= maxPoints, 'point budget exceeded');
      for (const { family, index, id, path } of loom.strands) {
        strand(
          family,
          index,
          I.weavePath(path.points.map(vec),...margin,...size,flatness).map(xyz),
          { id, depth: radius * flatness }
        );
      }
      crossings = loom.crossings.map(({ row, column, over, under, gap }) => ({
        uv: [I.textileUV(column,columns), I.textileUV(row,rows)],
        over,
        under,
        depthGap:I.countFor(gap,flatness)
      }));
    }
    const plan = data.freeze({
      format,
      version: 1,
      mode,
      threads,
      crossings,
      stats: { threads: threads.length, points }
    });

    return plan;
  }
  function rgb(value) {
    const c =
      typeof value === 'string' && /^#[\da-f]{6}$/i.test(value)
        ? [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16))
        : value;
    check(vector(c, 3, 0, 255), 'yarn color must be #RRGGBB or RGB bytes');
    return c.slice();
  }
  function world(plan, { appearance, camera, background = '#182232', pal, paletteRoles, ...options } = {}) {
    const c = rgb(background),
      B = load('makeBuilder')(1,pal??[I.packedBytes(vec(c)),0xffffff]);
    load('KIT.textile.draw')(B, plan, appearance?.renderer === 'curve-splats' ?
      { ...appearance, curveProfile: { paletteRoles, ...appearance.curveProfile } } : appearance);
    return B.finish({
      cam: { target: [0, 0, 0], dist: 7, yaw: 0.12, pitch: 0.1, ...camera },
      radius: 100,
      dither: 0,
      fog: { c: 0, start: 1, max: 0 },
      look: { pixelSize: 1, clean: 1, splatCoverage: 'continuous' },
      ...(paletteRoles !== undefined && { paletteRoles }),
      ...options
    });
  }

  value('textile.pattern',({kind,options})=>{
    if(!['stitch','knit','weave'].includes(kind))throw new RangeError('Unknown textile pattern: '+kind);
    return make(kind,options);
  });
  value('textile.world',({source,options})=>world(source,options));
}
