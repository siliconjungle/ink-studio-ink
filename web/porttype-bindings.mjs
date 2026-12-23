import {point,xyz} from './geometry-values.mjs';

export function bindings(I,prepare,load){
  const valid=new WeakSet(),maxStyles=16;
  const plainFrames=new WeakSet();
  function bindFrames(world,frames){
    const previous=world.splatFootprints;
    // A fresh all-zero style layout has no provider-specific styles to prepare.
    if(!previous||(plainFrames.has(previous)&&previous.indices.length===world.count&&
        previous.indices.every(value=>value===0))){
      if(!frames.every(v=>Number.isFinite(v)&&I.within(v,-1e6,1e6)))
        throw new RangeError('Splat footprint: frames need six finite world-space axis components per row');
      const layout=Object.freeze({version:1,styles:previous?.styles??Object.freeze([]),
        indices:previous?.indices??new Uint16Array(world.count),frames:frames.slice()});
      plainFrames.add(layout);
      world.splatFootprints=layout;
    }else if(previous.indices.length===world.count)load('SplatFootprints.setFrames')(world,frames);
    else{
      const ids=new Uint16Array(world.count);
      ids.set(previous.indices);
      world.splatFootprints=load('SplatFootprints.layout')(world.count,previous.styles??[],ids,frames);
    }
  }
  function layout(count, settings, indices, anchors, restFrames) {
    if (!Number.isSafeInteger(count)||!Array.isArray(settings)||!(indices instanceof Uint16Array)||
        !(anchors instanceof Float32Array)||!(restFrames instanceof Float32Array)||
        !I.layoutShape(count,settings.length,indices.length,anchors.length,restFrames.length))
      throw new RangeError('Engraving: invalid layout');
    const styles = settings.map(prepare);
    if (
      styles.some(p => !p) ||
      indices.some(i => !I.within(i,0,styles.length)) ||
      ![anchors, restFrames].every(a => a.every(Number.isFinite))
    )
      throw new TypeError('Engraving: invalid binding');
    const result = Object.freeze({
      version: 1,
      styles: Object.freeze(styles),
      indices: indices.slice(),
      anchors: anchors.slice(),
      restFrames: restFrames.slice()
    });
    valid.add(result);
    return result;
  }
  function validate(world) {
    const b = world.engraving;
    if (!b) return null;
    if (b.version !== 1 || !I.compatible(b.version,b.indices.length,+world.count)) throw new TypeError('Engraving: incompatible binding');
    if (!valid.has(b)) {
      layout(world.count, b.styles, b.indices, b.anchors, b.restFrames);
      valid.add(b);
    }
    return b;
  }
  function bindMany(world, assignments) {
    if (
      !Number.isSafeInteger(world?.count) ||
      world.count < 0 ||
      world.count > 0xffffff ||
      !(world.data instanceof Float32Array) ||
      world.data.length < world.count * 16
    )
      throw new TypeError('Engraving: expected a native splat world');
    if (!world.engraving && assignments.every(([, definition]) => !prepare(definition))) return 0;
    const old = validate(world),
      settings = old ? old.styles.slice() : [],
      indices = new Uint16Array(world.count),
      anchors = new Float32Array(world.count * 3),
      restFrames = new Float32Array(world.count * 6),
      frames = new Float32Array(world.count * 6);
    if (old) {
      indices.set(old.indices);
      anchors.set(old.anchors);
      restFrames.set(old.restFrames);
    }
    const authoredFrames = world.splatFootprints?.frames;
    if (authoredFrames) frames.set(authoredFrames);
    const normals = world.renderMetadata?.normals,
      keys = new Map(settings.map((p, i) => [JSON.stringify(p), i + 1]));
    let id = 0;
    for (const [selection, definition, flowFrame] of assignments) {
      const p = prepare(definition),
        rows = selection === 'all' ? Array.from({ length: world.count }, (_, i) => i) : Array.from(selection);
      if (rows.some(i => !Number.isInteger(i) || !I.within(i,0,world.count-1)))
        throw new RangeError('Engraving: invalid selection');
      const key = p && JSON.stringify(p);
      id = p ? (keys.get(key) ?? 0) : 0;
      if (p && !id) {
        if (settings.length >= maxStyles) throw new RangeError('Engraving: exceeds 16 styles');
        id = settings.push(p);
        keys.set(key, id);
      }
      for (const i of rows) {
        if (!p) {
          indices[i] = 0;
          continue;
        }
        const q=I.rowOffset(i,16);
        const action=I.rowAction(world.data[q+3],world.data[q+11],!!p.brushwork);
        if(!action)continue;
        if(action<0){
          indices[i]=0;
          continue;
        }
        let f = frames.subarray(I.rowOffset(i,6), I.rowOffset(i,6) + 6);
        const useFlow = p.brushwork && flowFrame && !authoredFrames?.subarray(I.rowOffset(i,6), I.rowOffset(i,6) + 6).some(Boolean);
        if (useFlow) f.set(flowFrame);
        if (!f.some(Boolean)) {
          let n = normals && Array.from(normals.subarray(I.rowOffset(i,3), I.rowOffset(i,3) + 3));
          if((!n||I.length3(point(n))<1e-8)&&world.curveStations&&
             I.curveRow(world.data[q+15],world.data[q+11],world.data[q+12],world.data[q+13])){
            const start=I.rowOffset(i,7)+4;
            const axis=world.curveStations.subarray(start,start+3);
            if(axis.some(Boolean))n=xyz(I.curveNormal(point(axis)));
          }
          if(!n||I.length3(point(n))<1e-8)continue;
          const frame=I.frameAxes(point(n),!!p.brushwork,point(p.brushwork?.axis??[0,1,0]),p.brushwork?.direction==='contour');
          f.set([...xyz(frame.x),...xyz(frame.y)]);
        }
        if (!indices[i] || useFlow) {
          anchors.set(world.data.subarray(q, q + 3), I.rowOffset(i,3));
          restFrames.set(f, I.rowOffset(i,6));
        }
        indices[i] = id;
      }
    }
    const next=layout(world.count,settings,indices,anchors,restFrames);
    bindFrames(world,frames);
    world.engraving = next;
    return id;
  }
  const bind = (world, selection, definition) => bindMany(world, [[selection, definition]]);
  function update(world, slot, definition) {
    const b = validate(world),
      p = prepare(definition);
    if (!b || !p || !Number.isInteger(slot) || !I.within(slot,1,b.styles.length))
      throw new RangeError('Engraving: invalid style edit');
    const styles = b.styles.slice();
    styles[slot - 1] = p;
    world.engraving = Object.freeze({ ...b, styles: Object.freeze(styles) });
    valid.add(world.engraving);
    return slot;
  }
  function subset(world, selection) {
    const b = validate(world);
    if (!b) return;
    const ids = Array.from(selection);
    if (ids.some(i => !Number.isSafeInteger(i) || !I.within(i,0,world.count-1)))
      throw new RangeError('Engraving: invalid subset row');
    return layout(
      ids.length,
      b.styles,
      Uint16Array.from(ids, i => b.indices[i] ?? 0),
      Float32Array.from(
        ids.flatMap(i => (i < b.indices.length ? Array.from(b.anchors.subarray(I.rowOffset(i,3), I.rowOffset(i,3) + 3)) : [0, 0, 0]))
      ),
      Float32Array.from(
        ids.flatMap(i =>
          i < b.indices.length ? Array.from(b.restFrames.subarray(I.rowOffset(i,6), I.rowOffset(i,6) + 6)) : [0, 0, 0, 0, 0, 0]
        )
      )
    );
  }
  function join(parts) {
    if (!parts.some(w => w.engraving)) return;
    const settings = [],
      keys = new Map(),
      count = parts.reduce((n, p) => I.add(n,p.count), 0),
      indices = new Uint16Array(count),
      anchors = new Float32Array(count * 3),
      restFrames = new Float32Array(count * 6);
    let offset = 0;
    for (const w of parts) {
      const b = validate(w);
      if (b) {
        const remap = b.styles.map(s => {
          const key = JSON.stringify(s);
          if (!keys.has(key)) {
            if (settings.length >= maxStyles) throw new RangeError('Engraving: exceeds 16 joined styles');
            keys.set(key, settings.push(s));
          }
          return keys.get(key);
        });
        b.indices.forEach((id, i) => (indices[offset + i] = id ? remap[id - 1] : 0));
        anchors.set(b.anchors, I.rowOffset(offset,3));
        restFrames.set(b.restFrames, I.rowOffset(offset,6));
      }
      offset = I.add(offset,w.count);
    }
    return layout(count, settings, indices, anchors, restFrames);
  }
  return {layout,validate,bind,bindMany,update,subset,join};
}

export function charts(P,E){
  const objects = new WeakMap(),
    simple = new Map();
  function chart(value) {
    if (value === undefined || value === false) return value;
    const original = value;
    if (value && typeof value === 'object' && objects.has(value)) return objects.get(value);
    if (simple.has(value)) return simple.get(value);
    if (value === true || typeof value === 'string')
      value = typeof value === 'string' ? P.preset(value) : P.prepare(true);
    const { chart = {}, ...recipe } = value;
    if (
      !chart ||
      Object.getPrototypeOf(chart) !== Object.prototype ||
      Object.keys(chart).some(k => !['projection', 'origin', 'along', 'across', 'radius', 'ambient'].includes(k))
    )
      throw new TypeError('Screen print: invalid surface chart');
    const result = E.prepare({ ...chart, screenPrint: P.prepare(recipe), tone: 'luminance' });
    if (original && typeof original === 'object') objects.set(original, result);
    else simple.set(original, result);
    return result;
  }
  function update(world, slot, patch) {
    const binding = E.validate(world),
      old = binding?.styles[slot - 1];
    if (!old?.screenPrint || !patch || Object.getPrototypeOf(patch) !== Object.prototype)
      throw new TypeError('Screen print: invalid plate edit');
    const { chart: geometry, ...paint } = patch;
    if (geometry !== undefined && (!geometry || Object.getPrototypeOf(geometry) !== Object.prototype))
      throw new TypeError('Screen print: invalid surface chart');
    const chartSettings = {
      projection: old.projection,
      origin: old.origin,
      along: old.along,
      across: old.across,
      radius: old.radius,
      ambient: old.ambient,
      ...geometry
    };
    const next = chart({ ...old.screenPrint, ...paint, chart: chartSettings });
    return E.update(world, slot, {
      ...old,
      projection: next.projection,
      origin: next.origin,
      along: next.along,
      across: next.across,
      radius: next.radius,
      ambient: next.ambient,
      screenPrint: next.screenPrint
    });
  }

  return {chart,bind:(world,selection,settings=true)=>E.bind(world,selection,chart(settings)),update};
}
