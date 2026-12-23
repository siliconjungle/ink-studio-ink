// SplatFootprints host objects, mutation and atlas cache identity.
export function tileAPI(I){
  const types = Object.freeze(['circle', 'square', 'wedge', 'star', 'cross', 'chip', 'polygon', 'mask']);
  const resolution=128,maxStyles=64;
  const validLayouts = new WeakSet();
  const prepared = new WeakSet(),
    fields = new WeakMap(),
    plans = new WeakMap(),
    geometryCache = new Map(),
    indexPlans = new WeakMap();
  const uv=([x,y])=>({x,y});
  const pair=({x,y})=>[x,y];
  const chunks=(array,size,run)=>{
    for(let i=0;i<array.length;i+=size)if(!run(Array.from(array.subarray(i,i+size))))return false;
    return true;
  };
  function num(x, a, b, label) {
    if (!Number.isFinite(x) || x < a || x > b) throw new RangeError('Splat footprint: invalid ' + label);
    return x;
  }
  function record(o, keys, label) {
    if (!o || Object.getPrototypeOf(o) !== Object.prototype || Object.keys(o).some(k => !keys.includes(k)))
      throw new TypeError('Splat footprint: invalid ' + label);
  }
  function prepare(spec) {
    if (spec === undefined || spec === false) return null;
    if (prepared.has(spec)) return spec;
    if (typeof spec === 'string') spec = { shape: spec };
    record(
      spec,
      ['shape', 'rotation', 'stretch', 'softness', 'tips', 'innerRadius', 'width', 'seed', 'vertices', 'mask', 'depth'],
      'settings'
    );
    const { shape = 'square', rotation = 0, stretch = [1, 1], softness = 0.08, depth = 'center' } = spec;
    if (!['center', 'plane'].includes(depth)) throw new TypeError('Splat footprint: invalid depth mode');
    if (!types.includes(shape)) throw new TypeError('Splat footprint: unknown shape ' + shape);
    num(rotation, -Math.PI * 2, Math.PI * 2, 'rotation');
    num(softness, 0, 0.5, 'softness');
    if (!Array.isArray(stretch) || stretch.length !== 2)
      throw new TypeError('Splat footprint: stretch needs two numbers');
    const scale = Object.freeze(Array.from(stretch, v => num(v, 0.1, 4, 'stretch')));
    const own =
      { star: ['tips', 'innerRadius'], cross: ['width'], chip: ['seed'], polygon: ['vertices'], mask: ['mask'] }[
        shape
      ] ?? [];
    if (Object.keys(spec).some(k => !['shape', 'rotation', 'stretch', 'softness', 'depth', ...own].includes(k)))
      throw new TypeError('Splat footprint: setting does not belong to ' + shape);
    const p = { shape, rotation, stretch: scale, softness, ...(depth === 'plane' && { depth }) };
    let vertices;
    if (shape === 'circle') vertices = null;
    if (shape === 'square')
      vertices = [
        [-1, -1],
        [1, -1],
        [1, 1],
        [-1, 1]
      ];
    if (shape === 'wedge')
      vertices = [
        [-1, -1],
        [1, 0],
        [-1, 1]
      ];
    if (shape === 'star') {
      const tips = num(spec.tips ?? 5, 3, 12, 'tips'),
        innerRadius = num(spec.innerRadius ?? 0.43, 0.12, 0.85, 'innerRadius');
      if (!Number.isInteger(tips)) throw new RangeError('Splat footprint: tips must be an integer');
      Object.assign(p, { tips, innerRadius });
      vertices=I.star(tips,innerRadius).map(pair);
    }
    if (shape === 'cross') {
      const w = num(spec.width ?? 0.32, 0.1, 0.85, 'width');
      p.width = w;
      vertices = [
        [-w, -1],
        [w, -1],
        [w, -w],
        [1, -w],
        [1, w],
        [w, w],
        [w, 1],
        [-w, 1],
        [-w, w],
        [-1, w],
        [-1, -w],
        [-w, -w]
      ];
    }
    if (shape === 'chip') {
      const seed = num(spec.seed ?? 1, 0, 4294967295, 'seed');
      if (!Number.isInteger(seed)) throw new RangeError('Splat footprint: seed must be an integer');
      p.seed = seed;
      vertices=I.chip(seed).map(pair);
    }
    if (shape === 'polygon') {
      if (!Array.isArray(spec.vertices) || spec.vertices.length < 3 || spec.vertices.length > 64)
        throw new RangeError('Splat footprint: polygon needs 3–64 vertices');
      vertices = Array.from(spec.vertices, v => {
        if (!Array.isArray(v) || v.length !== 2) throw new TypeError('Splat footprint: invalid vertex');
        return Array.from(v, n => num(n, -1, 1, 'vertex'));
      });
      if(I.area(vertices.map(uv))<1e-6)
        throw new RangeError('Splat footprint: polygon has no area');
      p.vertices = vertices;
    }
    if (shape === 'mask') {
      record(spec.mask, ['width', 'height', 'alpha'], 'mask');
      const { width, height, alpha } = spec.mask;
      if (
        !Number.isInteger(width) ||
        !Number.isInteger(height) ||
        width < 2 ||
        height < 2 ||
        width > 128 ||
        height > 128 ||
        !(Array.isArray(alpha) || alpha instanceof Uint8Array || alpha instanceof Uint8ClampedArray) ||
        alpha.length !== width * height
      )
        throw new RangeError('Splat footprint: mask needs 2–128 texels per axis and alpha bytes');
      const values = Array.from(alpha, v => {
        num(v, 0, 255, 'mask alpha');
        if (!Number.isInteger(v)) throw new TypeError('Splat footprint: alpha needs bytes');
        return v;
      });

      p.mask = Object.freeze({ width, height, alpha: Object.freeze(values) });
    }
    if (vertices) {
      vertices = Object.freeze(vertices.map(v => Object.freeze(v)));
      if (shape === 'polygon') p.vertices = vertices;
    }
    const geometryStyle=I.style(rotation,...scale,softness);
    Object.defineProperties(p, {
      outline: { value: vertices },
      matrix: { value: Object.freeze(Array.from(geometryStyle.matrix)) },
      reach: { value: geometryStyle.reach }
    });
    Object.freeze(p);
    prepared.add(p);
    return p;
  }
  function field(definition) {
    const p = prepare(definition);
    if (!p) throw new TypeError('Splat footprint: a field needs a shape');
    if (fields.has(p)) return fields.get(p);
    const { rotation, stretch, softness, ...geometry } = p,
      key = JSON.stringify(geometry);
    if (geometryCache.has(key)) {
      const f = geometryCache.get(key);
      fields.set(p, f);
      return f;
    }
    const result=Float32Array.from(p.shape==='mask'?
      I.mask(p.mask.alpha,p.mask.width,p.mask.height):I.tile((p.outline??[]).map(uv)));
    if (geometryCache.size >= 128) geometryCache.delete(geometryCache.keys().next().value);
    geometryCache.set(key, result);
    fields.set(p, result);
    return result;
  }
  function captureFrames(world, ids) {
    const frames = world?.splatFootprints?.frames;
    if (!frames) return;
    const out=new Float32Array(ids.length*6);
    const selection=Array.from(ids,i=>Number.isInteger(i)&&i>=0&&i*6+6<=frames.length?i:frames.length/6);
    copyRuns(selection,(first,end,dest)=>out.set(frames.subarray(first*6,end*6),dest*6));
    if(out.some(Boolean))return out;
  }
  function setFrames(world, frames) {
    const b = validate(world);
    if (!b) throw new TypeError('Splat footprint: frames need a layout');
    const checked = layout(b.indices.length, b.styles, b.indices, frames);
    world.splatFootprints = Object.freeze({ ...b, frames: checked.frames });
    validLayouts.add(world.splatFootprints);
    return world.splatFootprints;
  }
  function layout(count, styles = [], indices, frames) {
    if (!Number.isSafeInteger(count) || count < 0 || count > 0xffffff)
      throw new RangeError('Splat footprint: invalid count');
    indices ??= new Uint16Array(count);
    if (
      !Number.isSafeInteger(count) ||
      count < 0 ||
      count > 0xffffff ||
      !Array.isArray(styles) ||
      styles.length > maxStyles ||
      !(indices instanceof Uint16Array) ||
      indices.length !== count
    )
      throw new RangeError('Splat footprint: invalid layout dimensions');
    const settings = Array.from(styles, v => {
      const p = prepare(v);
      if (!p) throw new TypeError('Splat footprint: layout style cannot be disabled');
      return p;
    });
    if (!chunks(indices,8192,ids=>I.validIndex(ids,settings.length))) throw new RangeError('Splat footprint: undefined style index');
    if (
      frames !== undefined &&
      (!(frames instanceof Float32Array) ||
        frames.length !== count * 6 ||
        !chunks(frames,8192,I.validFrames))
    )
      throw new RangeError('Splat footprint: frames need six finite world-space axis components per row');
    const result = Object.freeze({
      version: 1,
      styles: Object.freeze(settings),
      indices: indices.slice(),
      ...(frames && { frames: frames.slice() })
    });
    validLayouts.add(result);
    return result;
  }
  function validate(world) {
    const b = world.splatFootprints;
    if (!b) return null;
    if (!Number.isSafeInteger(world.count) || world.count < 0 || world.count > 0xffffff)
      throw new RangeError('Splat footprint: invalid world count');
    if (validLayouts.has(b) && b.indices.length <= world.count) return b;
    if (plans.has(b) && plans.get(b).count === world.count) return b;
    if (b.version !== 1) throw new TypeError('Splat footprint: unsupported layout version');
    if (!(b.indices instanceof Uint16Array) || b.indices.length > world.count)
      throw new RangeError('Splat footprint: layout exceeds the world');
    layout(b.indices.length, b.styles, b.indices, b.frames);
    validLayouts.add(b);
    return b;
  }
  function plan(world) {
    const b = validate(world);
    if (!b) return null;
    if (plans.has(b) && plans.get(b).count === world.count) {
      const cached = plans.get(b);
      indexPlans.set(b.indices, cached);
      return cached;
    }
    const styles = b.styles.map(prepare),
      n = resolution,
      {x:cols,y:rows}=I.dimensions(styles.length);
    const previous = indexPlans.get(b.indices),
      tiles = styles.map(field);
    const shared =
      previous &&
      previous.count === world.count &&
      previous.tiles.length === tiles.length &&
      tiles.every((f, i) => f === previous.tiles[i]);
    const atlas = shared ? previous.atlas : new Float32Array(cols * n * rows * n),
      params = new Float32Array(maxStyles * 2 * 4);
    const indices =
      previous && previous.count === world.count && previous.frames === b.frames
        ? previous.indices
        : new Float32Array(world.count * 8);
    let reach = 3;
    styles.forEach((p, i) => {
      const f = tiles[i],
        x = (i % cols) * n,
        y = Math.floor(i / cols) * n;
      if (!shared) for (let j = 0; j < n; j++) atlas.set(f.subarray(j * n, (j + 1) * n), (y + j) * cols * n + x);
      params.set(p.matrix, i * 4);
      params.set([p.softness, p.reach, p.depth === 'plane' ? 1 : 0, 0], maxStyles * 4 + i * 4);
      reach = Math.max(reach, p.reach);
    });
    if(indices!==previous?.indices)for(let first=0;first<world.count;first+=1024){
      const end=Math.min(first+1024,world.count);
      indices.set(I.renderRows(Array.from(b.indices.subarray(first,end)),
        b.frames?Array.from(b.frames.subarray(first*6,end*6)):[],end-first),first*8);
    }
    const out = {
      count: world.count,
      frames: b.frames,
      styles,
      tiles,
      atlas,
      params,
      indices,
      width: cols * n,
      height: rows * n,
      columns: cols,
      reach
    };
    plans.set(b, out);
    indexPlans.set(b.indices, out);
    return out;
  }

  function recorder() {
    const styles = [],
      keys = new Map(),
      ranges = [];
    function slot(spec) {
      const p = prepare(spec);
      if (!p) return 0;
      const key = JSON.stringify(p);
      if (keys.has(key)) return keys.get(key);
      if (styles.length >= maxStyles) throw new RangeError('Splat footprint: exceeds 64 styles');
      const id = styles.push(p);
      keys.set(key, id);
      return id;
    }
    return {
      record(first, end, spec, frame) {
        if (
          frame !== undefined &&
          (!(Array.isArray(frame) || ArrayBuffer.isView(frame)) ||
            frame.length !== 6 ||
            !Array.from(frame).every(n => Number.isFinite(n) && Math.abs(n) <= 1e6))
        )
          throw new RangeError('Splat footprint: invalid surface frame');
        const id = slot(spec),
          last = ranges.at(-1);
        if (last&&Number.isInteger(first)&&Number.isInteger(last[1])&&I.sameRun(!!frame,!!last[3],last[1],first,id,last[2])) last[1] = end;
        else ranges.push([first, end, id, frame && Array.from(frame)]);
        return id;
      },
      finish(count) {
        if (!Number.isSafeInteger(count) || count < 0 || count > 0xffffff)
          throw new RangeError('Splat footprint: invalid count');
        const ids = new Uint16Array(count),
          frames = ranges.some(r => r[3]) ? new Float32Array(count * 6) : undefined;
        for (const [first, end, id, frame] of ranges) {
          if (!Number.isInteger(first) || !Number.isInteger(end) || first < 0 || end < first || end > count)
            throw new RangeError('Splat footprint: invalid recorded range');
          ids.fill(id, first, end);
          if (frame) for (let i = first; i < end; i++) frames.set(frame, i * 6);
        }
        return layout(count, styles, ids, frames);
      }
    };
  }
  function assign(world, selection, spec) {
    if (!Number.isSafeInteger(world?.count) || world.count < 0 || world.count > 0xffffff)
      throw new RangeError('Splat footprint: invalid world count');
    const old = validate(world),
      styles = old ? old.styles.slice() : [],
      ids = new Uint16Array(world.count),
      p = prepare(spec),
      key = p && JSON.stringify(p);
    if (old) ids.set(old.indices);
    let id = p ? styles.findIndex(v => JSON.stringify(v) === key) + 1 : 0;
    if (p && !id) {
      if (styles.length >= maxStyles)
        throw new RangeError('Splat footprint: exceeds 64 styles; use update for live edits');
      id = styles.push(p);
    }
    const rows = selection === 'all' ? null : Array.from(selection);
    if (rows && rows.some(i => !Number.isInteger(i) || i < 0 || i >= world.count))
      throw new RangeError('Splat footprint: selected row is outside the world');
    if(rows){
      if(ids.length<=8192)ids.set(I.assign(Array.from(ids),rows,id));
      else copyRuns(rows,(first,end)=>ids.fill(id,first,end));
    }
    else ids.fill(id);
    if (!p && !ids.some(Boolean)) {
      delete world.splatFootprints;
      return 0;
    }
    const frames = old?.frames && new Float32Array(world.count * 6);
    if (frames) frames.set(old.frames);
    const next = layout(world.count, styles, ids, frames);
    world.splatFootprints = next;
    return id;
  }
  function update(world, slot, spec) {
    const b = validate(world);
    if (!b || !Number.isInteger(slot) || slot < 1 || slot > b.styles.length)
      throw new RangeError('Splat footprint: invalid style slot');
    const styles = b.styles.slice();
    styles[slot - 1] = prepare(spec);
    if (!styles[slot - 1]) throw new TypeError('Splat footprint: update needs a shape');
    world.splatFootprints = Object.freeze({ ...b, styles: Object.freeze(styles) });
    validLayouts.add(world.splatFootprints);
    return slot;
  }
  function setTransform(world, slot, changes) {
    const b = validate(world);
    if (!b || !Number.isInteger(slot) || slot < 1 || slot > b.styles.length)
      throw new RangeError('Splat footprint: invalid style slot');
    record(changes, ['rotation', 'stretch', 'softness'], 'transform');
    const base = prepare(b.styles[slot - 1]),
      rotation = changes.rotation ?? base.rotation,
      softness = changes.softness ?? base.softness,
      stretch = changes.stretch ?? base.stretch;
    num(rotation, -Math.PI * 2, Math.PI * 2, 'rotation');
    num(softness, 0, 0.5, 'softness');
    if (!Array.isArray(stretch) || stretch.length !== 2)
      throw new TypeError('Splat footprint: stretch needs two numbers');
    const scale = Object.freeze(Array.from(stretch, n => num(n, 0.1, 4, 'stretch')));
    const geometryStyle=I.style(rotation,...scale,softness);
    const p = { ...base, rotation, softness, stretch: scale };
    Object.defineProperties(p, {
      outline: { value: base.outline },
      matrix: { value: Object.freeze(Array.from(geometryStyle.matrix)) },
      reach: { value: geometryStyle.reach }
    });
    Object.freeze(p);
    prepared.add(p);
    fields.set(p, field(base));
    const styles = b.styles.slice();
    styles[slot - 1] = p;
    world.splatFootprints = Object.freeze({ ...b, styles: Object.freeze(styles) });
    validLayouts.add(world.splatFootprints);
    return slot;
  }
  function selectRows(layout,selection){
    const indices=new Uint16Array(selection.length);
    const frames=layout.frames&&new Float32Array(selection.length*6);
    copyRuns(selection,(first,end,dest)=>{
      indices.set(layout.indices.subarray(first,end),dest);
      if(frames)frames.set(layout.frames.subarray(first*6,end*6),dest*6);
    });
    return [indices,frames];
  }
  function copyRuns(selection,copy){
    for(let start=0;start<selection.length;start+=2048)
      for(const {first,end,dest} of I.selection(selection.slice(start,start+2048)))
        copy(first,end,start+dest);
  }
  function subset(world, selection) {
    selection = Array.from(selection);
    if (selection.some(i => !Number.isInteger(i) || i < 0 || i >= world.count))
      throw new RangeError('Splat footprint: invalid subset row');
    const b = validate(world);
    return (
      b &&
      layout(
        selection.length,
        b.styles,
        ...selectRows(b,selection)
      )
    );
  }
  function join(parts) {
    if (!parts.some(p => p.splatFootprints)) return undefined;
    const r = recorder();
    let start = 0;
    for (const part of parts) {
      const b = validate(part);
      if (b) {
        for(let base=0;base<part.count;base+=2048){
          const count=Math.min(2048,part.count-base);
          const runs=I.runs(Array.from(b.indices.subarray(base,base+count)),count,!!b.frames);
          for(const run of runs){
          const first=base+run.first,end=base+run.end,id=run.id;
          r.record(
            start + first,
            start + end,
            id ? b.styles[id - 1] : false,
            b.frames && first * 6 + 6 <= b.frames.length ? b.frames.subarray(first * 6, first * 6 + 6) : undefined
          );
          }
        }
      }
      start += part.count;
    }
    return r.finish(start);
  }

  return {prepare,field,layout,validate,plan,recorder,assign,update,setTransform,subset,join,captureFrames,setFrames};
}
