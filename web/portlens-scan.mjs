import {matchRows} from './portlens-selectors.mjs';
import {numberValue as num} from './numeric-values.mjs';
export function scan(I,T){
  const tuple=(value,len)=>Array.isArray(value)&&value.length===len&&Array.from(value).every(Number.isFinite);
  const plain = v => v && Object.getPrototypeOf(v) === Object.prototype;
  function record(v, keys, name) {
    if (!plain(v) || Object.keys(v).some(k => !keys.includes(k))) throw new TypeError('Invalid ' + name);
  }
  function number(v, lo, hi, name) {
    if (typeof v!=='number' || !I.inRange(v,lo,hi)) throw new RangeError(name + ' outside [' + lo + ', ' + hi + ']');
    return v;
  }
  function pair(v, lo, hi, name) {
    if (!Array.isArray(v) || v.length !== 2) throw new TypeError('Expected XY ' + name);
    return Array.from(v, n => number(n, lo, hi, name));
  }
  function flag(v, name) {
    if (typeof v !== 'boolean') throw new TypeError(name + ' must be boolean');
    return v;
  }
  function rgb(v) {
    if (!Array.isArray(v) || v.length !== 3) throw new TypeError('Expected RGB bytes');
    return Array.from(v, n => number(n, 0, 255, 'RGB'));
  }
  function depth(value) {
    if (value === undefined) return;
    record(value, ['near', 'far', 'feather', 'invert', 'background'], 'effect depth mask');
    const near = number(value.near ?? 0, 0, 1e9, 'near'),
      far = number(value.far ?? 1e9, 0, 1e9, 'far');
    if (!I.interval(near,far)) throw new RangeError('Depth near must precede far');
    return {
      near,
      far,
      feather: number(value.feather ?? 0, 0, 1e9, 'depth feather'),
      invert: flag(value.invert ?? false, 'depth invert'),
      background: flag(value.background ?? false, 'background')
    };
  }
  function budget(value = {}, effect = false) {
    record(value, ['scale', 'maxPixels', 'maxSamples', 'filter'], 'effect budget');
    const scale = number(value.scale ?? 1, 1e-6, 1, 'effect scale');
    const maxPixels = number(value.maxPixels ?? I.pixels(!!effect), 1, 33554432, 'maxPixels');
    const maxSamples = number(value.maxSamples ?? 24, 1, 64, 'maxSamples');
    if (!I.integers(maxPixels,maxSamples))
      throw new RangeError('Pixel and sample budgets must be integers');
    const filter = value.filter ?? 'linear';
    if (typeof filter!=='string' || !I.filter(filter)) throw new TypeError('Invalid budget filter');
    return { scale, maxPixels, maxSamples, filter };
  }
  function settings(pass) {
    const type=pass.type,defaults=I.defaults(typeof type==='string'?type:'');
    const {glow,outline:shape}=defaults;
    const out = {
      effect: true,
      budget: budget(
        {
          maxPixels: defaults.pixels,
          filter: defaults.filter,
          ...pass.budget
        },
        true
      ),
      depth: depth(pass.depth),
      maskMode: pass.maskMode ?? defaults.mode,
      depthThreshold: number(pass.depthThreshold ?? 0.25, 0, 1e9, 'depthThreshold'),
      protectObjects: flag(pass.protectObjects ?? defaults.protect, 'protectObjects')
    };
    if (!['source', 'output', 'both'].includes(out.maskMode)) throw new TypeError('Invalid effect maskMode');
    if (glow)
      Object.assign(out, {
        radius: number(pass.radius ?? defaults.radius, 0.1, 512, 'radius'),
        threshold: number(pass.threshold ?? 0.65, 0, 0.9999, 'threshold'),
        intensity: number(pass.intensity ?? 0.6, 0, 8, 'intensity'),
        tint: rgb(pass.tint ?? [255,defaults.green,defaults.blue]),
        inner: number(pass.inner ?? 0.35, 0, 0.95, 'inner')
      });
    if (shape) {
      const side = pass.side ?? 'inner';
      if (!['inner', 'outer', 'both'].includes(side)) throw new TypeError('Invalid outline side');
      Object.assign(out, {
        width: number(pass.width ?? 1, 0.1, 32, 'outline width'),
        color: rgb(pass.color ?? [18, 28, 39]),
        side,
        relativeDepth: number(pass.relativeDepth ?? 0.01, 0, 1, 'relativeDepth')
      });
    }
    if (type === 'chromatic')
      Object.assign(out, {
        offset: pair(pass.offset ?? [0.7, 0], -8, 8, 'chromatic offset'),
        radial: number(pass.radial ?? 0, -8, 8, 'radial separation'),
        center: pair(pass.center ?? [0.5, 0.5], 0, 1, 'center')
      });
    if (type === 'blocks') {
      const seed = number(pass.seed ?? 1, 0, 4294967295, 'block seed');
      if (!Number.isInteger(seed)) throw new RangeError('Block seed must be an unsigned integer');
      const blockSize = pair(pass.blockSize ?? [48, 16], 1, 4096, 'blockSize');
      Object.assign(out, {
        blockSize,
        offset: pair(pass.offset ?? [16, 0], -512, 512, 'block offset'),
        probability: number(pass.probability ?? 0.08, 0, 1, 'block probability'),
        rate: number(pass.rate ?? 5, 0, 120, 'block rate'),
        seed
      });
    }
    if (type === 'pixelSort') {
      const span = number(pass.span ?? 12, 2, 32, 'sort span'),
        axis = pass.axis ?? 'x',
        threshold = pair(pass.threshold ?? [0.15, 1], 0, 1, 'sort threshold');
      if (!Number.isInteger(span) || !['x', 'y'].includes(axis) || threshold[0] > threshold[1])
        throw new TypeError('Invalid pixel sorting run');
      Object.assign(out, { span, axis, threshold, descending: flag(pass.descending ?? false, 'descending') });
    }
    return out;
  }
  function depthWeight(mask,z){
    if(!mask)return 1;
    return num(I.depthWeight(Number.isFinite(z)?z:NaN,+mask.near,+mask.far,+mask.feather,!!mask.invert,+mask.background));
  }
  function selection(world,select){
    const match=matchRows(T,world,[{select}],true);
    return Uint8Array.from(I.select(Array.from({length:world.count},(_,i)=>match(i))));
  }
  const identityRow = [0, 0, 1, 1, 0, 0, 0, 0];
  function rowValues(row, keys) {
    record(row, keys, 'distortion row');
    const { offset = [0, 0], scale = [1, 1], tint = [0, 0, 0] } = row;
    if (
      !tuple(offset, 2) ||
      !tuple(scale, 2) ||
      !tuple(tint, 3) ||
      [...offset, ...scale].some(n => !Number.isFinite(Math.fround(n))) ||
      tint.some(n => n < -255 || n > 255)
    )
      throw new RangeError('A distortion row needs finite XY offset and scale and RGB tint in [-255, 255]');
    return [...offset, ...scale, ...tint, 0];
  }

  function prepareRowEdits(edits = []) {
    if (!Array.isArray(edits) || edits.length > 4096)
      throw new TypeError('Scanline edits need an array of up to 4096 ranges');
    const coordinate = n => Number.isSafeInteger(n) && n >= 0 && n <= 65536;
    return Array.from(edits, edit => {
      record(edit, ['mode', 'start', 'count', 'source'], 'scanline edit');
      const {mode, start, count = 1, source} = edit;
      if (!['repeat', 'skip', 'blank'].includes(mode) || !coordinate(start) ||
          !coordinate(count) || count === 0 || source !== undefined && (mode !== 'repeat' || !coordinate(source)))
        throw new RangeError('Scanline edit needs a valid mode, start, count and optional repeat source');
      return {mode, start, count, source: mode === 'repeat' ? source ?? Math.max(0, start - 1) : undefined};
    });
  }

  function scanlineMap(edits, height) {
    const skipped = new Uint8Array(height), addresses = new Int32Array(height).fill(-1);
    for (const {mode, start, count} of edits) {
      if (mode === 'skip') skipped.fill(1, start, start + count);
    }
    addresses.set(I.compact(Array.from(skipped)));
    for (const {mode, start, count, source} of edits) {
      if (mode !== 'skip') addresses.fill(I.source(mode==='repeat',+source,height), start, start + count);
    }
    return addresses;
  }

  function rowTable(rows, width, height, time, rowEdits) {
    const edits = typeof rowEdits === 'function' ? prepareRowEdits(rowEdits({width, height, time})) : rowEdits;
    if (!rows && !edits?.length) return;
    const addresses=edits?.length?scanlineMap(edits,height):Array.from({length:height},(_,i)=>i);
    if(typeof rows!=='function'){
      const keys=rows||[{at:0,values:identityRow}];
      const values=keys.flatMap(({values})=>Array.from({length:7},(_,i)=>+values[i]));
      return Float32Array.from(I.table(keys.map(key=>+key.at),values,keys.length,height,Array.from(addresses)),num);
    }
    const table=new Float32Array(height*8);
    for(let y=0;y<height;y++){
      const row=rows({y,v:I.relative(y,height),width,height,time});
      table.set(row===undefined?identityRow:rowValues(row,['offset','scale','tint']),y*8);
      table[y*8+7]=I.address(y,addresses[y]);
    }
    return table;
  }
  return {selection,rowTable,'effects.depth':depth,'effects.depthWeight':depthWeight,'effects.settings':settings,'effects.budget':budget};
}
