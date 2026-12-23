import {point} from './geometry-values.mjs';

function previews(I,K,CameraStaging,CameraLens,CameraImpulses){
  const P = K.procedural, V = K.V, { clone, freeze } = P.data;
  const finite = Number.isFinite, positive = n => finite(n) && n > 0;
  const integer = (n, lo, hi) => Number.isSafeInteger(n) && n >= lo && n <= hi;
  const list = value => Array.isArray(value) || ArrayBuffer.isView(value) && Number.isSafeInteger(value.length);
  const vector = (p, size) => list(p) && p.length === size && Array.from(p).every(finite);
  const check = (ok, message) => { if (!ok) throw new RangeError('Scale preview: ' + message); };
  const programs = new WeakSet();
  const idOK = value => typeof value === 'string' && /^[A-Za-z0-9][\w./-]{0,95}$/.test(value);
  const axes = [0, 1, 2];

  function checkedView({ view, width, height, focal, ortho = false, near = .4, far = Infinity } = {}) {
    check(vector(view, 16) && positive(width) && positive(height) && positive(focal) && typeof ortho === 'boolean' &&
      positive(near) && (finite(far) || far === Infinity) && far > near, 'expected camera view, art dimensions and clip range');
    return { view, width, height, focal, ortho, near, far };
  }

  function camera(world, frame = {}) {
    const width = frame.width ?? frame.w, height = frame.height ?? frame.h, pixelSize = frame.pixelSize ?? frame.px ?? 1;
    check(positive(width) && positive(height) && positive(pixelSize), 'expected viewport and art pixel size');
    const [artWidth,artHeight]=I.art(width,height,pixelSize);
    const staging = CameraStaging.prepare(frame.cameraStaging ?? world.look?.cameraStaging);
    const sampled = CameraLens.frame(world, frame, width, height, { orbit: staging?.orbit, impulse: CameraImpulses.frame });
    const view = CameraLens.artView(sampled, artHeight, world.look?.stable, frame.stable);
    const focal = I.focal(artHeight,sampled.tangent,sampled.ortho?sampled.dist:1);
    return {...checkedView({ view, width: artWidth, height: artHeight, focal, ortho: Boolean(sampled.ortho),
      near: sampled.clipNear, far: sampled.clipFar }),setback:sampled.setback};
  }

  function screen(bounds,basis,{view,...settings}){
    const axis=i=>({x:view[i],y:view[i+4],z:view[i+8]});
    const zero=[0,0,0];
    const camera={...settings,view:{x:axis(0),y:axis(1),z:axis(2)},offset:point(view.slice(12,15))};
    return I.project(camera,point(bounds.min),point(bounds.max),!!basis,point(basis?.[0]??zero),point(basis?.[1]??zero));
  }
  function create({ id = 'preview', bounds, basis, levels, minPixels = 2.5, minWorldSize = 0, maxWork = Infinity } = {}) {
    check(idOK(id) && vector(bounds?.min, 3) && vector(bounds?.max, 3) && axes.every(i =>
      Math.abs(bounds.min[i]) <= 1e12 && Math.abs(bounds.max[i]) <= 1e12 && bounds.min[i] <= bounds.max[i]) &&
      axes.filter(i => bounds.max[i] > bounds.min[i]).length >= 2 &&
      Array.isArray(levels) && integer(levels.length, 1, 16) && positive(minPixels) &&
      finite(minWorldSize) && minWorldSize >= 0 && (maxWork === Infinity || integer(maxWork, 1, Number.MAX_SAFE_INTEGER)),
    'expected bounds, detail levels and positive budgets');
    const box = freeze({ min: Array.from(bounds.min), max: Array.from(bounds.max) });
    if (basis !== undefined) {
      check(Array.isArray(basis) && basis.length === 2 && Array.from(basis).every(v =>
        vector(v, 3) && Math.hypot(...v) > 1e-9 && finite(Math.hypot(...v))) && Math.abs(V.dot(V.norm(basis[0]), V.norm(basis[1]))) < 1e-7,
      'chart axes must be nonzero and perpendicular');
      basis = basis.map(v => V.norm(Array.from(v)));
    }
    const ids = new Set();
    const definitions = Array.from(levels, (row, i) => {
      const { id: key = String(i), feature, work, build } = row ?? {};
      check(idOK(key) && !ids.has(key) && positive(feature) && integer(work, 1, Number.MAX_SAFE_INTEGER) &&
        typeof build === 'function' && (!i || feature < levels[i - 1].feature && work >= levels[i - 1].work),
      'levels need distinct IDs, shrinking features, increasing work and a builder');
      ids.add(key);
      return { id: key, index: i, feature, work, build };
    });
    check(definitions[0].feature >= minWorldSize && definitions[0].work <= maxWork, 'world budgets must fit the coarse preview');
    const tiers = freeze(definitions.map(({ build, ...tier }) => tier)), assets = new Map();
    function inspect(view) {
      const projected = screen(box, basis, checkedView(view));
      if (!projected.visible) return freeze({ id, level: null, projected, limitedBy: ['visibility'] });
      const selected=I.inspect(tiers,projected.pixelsPerWorld,minPixels,minWorldSize,maxWork);
      const limitedBy=[];
      if(selected.size)limitedBy.push('world-size');
      if(selected.work)limitedBy.push('work');
      if(selected.pixels)limitedBy.push('art-pixels');
      return freeze({id,level:tiers[selected.index],projected,featurePixels:selected.featurePixels,limitedBy});
    }
    function select(view) {
      const report = inspect(view), level = report.level;
      if (!level) return Object.freeze({ ...report, asset: null });
      if (!assets.has(level.index)) {
        const asset = definitions[level.index].build(level);
        check(asset != null, 'a level builder must return an asset');
        assets.set(level.index, asset);
      }
      return Object.freeze({ ...report, asset: assets.get(level.index) });
    }
    const out = Object.freeze({ id, bounds: box, levels: tiers, inspect, select });
    programs.add(out);
    return out;
  }

  function tiling({ id = 'tiling', bounds, basis, minPixels, minWorldSize, maxWork, build = layout => layout,
    depth = 5, maxPieces = 65536, ...definition } = {}) {
    const impl = P.tiles.quasiperiodic;
    check(typeof build === 'function' && integer(maxPieces, 1, 65536), 'tiling needs a piece budget and build callback');
    const recipe = clone(Object.fromEntries(Object.entries(definition).filter(([, value]) => value !== undefined)));
    const levels = impl.levels({ ...recipe, depth }).filter(row => row.pieces <= maxPieces).map(row => ({
      id: String(row.depth), feature: row.feature, work: row.visited,
      build: level => build(impl({ ...recipe, depth: row.depth, maxPieces }), level)
    }));
    return create({ id, bounds, basis, minPixels, minWorldSize, maxWork, levels });
  }

  function menger({ id = 'menger', minPixels, minWorldSize, maxWork = 250000,
    iterations = 3, build = form => form, pose, bounds, gap = 1 / 3 } = {}) {
    check(integer(iterations, 1, 5) && typeof build === 'function', 'Menger previews need 1–5 iterations and a build callback');
    const recipe = { family: 'menger', pose: pose && clone(pose), bounds: bounds && clone(bounds), gap };
    const first = P.forms.fractal({ ...recipe, iterations: 1 });
    const scale = recipe.pose ? P.transforms.distanceScale(P.transforms.local(recipe.pose)) : 1;
    const levels = Array.from({ length: iterations }, (_, i) => {
      const [n,samples,feature,work]=I.menger(i,gap,scale);
      return { id: String(n), feature,work,
        build: level => build(i === 0 ? first : P.forms.fractal({ ...recipe, iterations: n }),
          { ...level, iterations: n, samplesPerAxis: samples }) };
    });
    return create({ id, bounds: first.bounds, minPixels, minWorldSize, maxWork, levels });
  }

  function surfaces(previews, view, report) {
    check(Array.isArray(previews) && integer(previews.length, 0, 8) && Array.from(previews).every(p => programs.has(p)) &&
      new Set(previews.map(p => p.id)).size === previews.length, 'expected up to eight previews with distinct IDs');
    const selected = previews.map(preview => preview.select(view));
    if (report) report(selected.map(({ asset, ...row }) => row));
    return selected.map(({ asset }) => asset);
  }

  return {create,camera,project:(bounds,view,basis)=>screen(bounds,basis,checkedView(view)),tiling,menger,surfaces};
}
export function installPreview({ink,load,provide}){
  let api;
  for(const name of ['create','camera','project','tiling','menger','surfaces'])
    provide('KIT.procedural.lod.preview.'+name,(...args)=>{
      api??=previews(ink('splats_preview'),load('KIT'),load('KIT.cameraStaging'),load('CameraLens'),load('CameraImpulses'));
      return api[name](...args);
    },{partial:name==='tiling'||name==='menger'});
}
