// Adapted Studio stack contracts, baked fallback and palette callbacks.
export function stack(I,curves,luts,spaces) {
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const unit = n => Number.isFinite(n) && I.unit(n);
  const vector = row => Array.isArray(row) && row.length === 3 && Array.from(row).every(Number.isFinite);
  const copy = (from, to) => { for (let i = 0; i < 3; i++) to[i] = from[i]; };
  const fields = {
    exposure: ['stops'], contrast: ['factor', 'pivot'], saturation: ['factor'],
    hue: ['degrees'], channelMix: ['matrix', 'offset'], oklabChroma: ['correction', 'maxShift'],
    swatchReplace: ['replacements'], curves: ['curves'],
    lut: ['lut'], paletteRemap: ['remap']
  };

  function validateStack(definition, depth = 0) {
    if (!record(definition) || Object.keys(definition).some(key => !['name', 'steps', 'amount', 'baked'].includes(key)) ||
        typeof definition.name !== 'string' || !definition.name.trim() ||
        !Array.isArray(definition.steps) || definition.steps.length > 64)
      throw new TypeError('A color stack needs a name and an array of up to 64 steps');
    if (definition.amount !== undefined && !unit(definition.amount))
      throw new RangeError('Color stack amount must be in [0, 1]');
    if (definition.baked !== undefined) {
      const { baked, steps: [step] } = definition;
      if (depth >= 8 || !record(baked) || Object.keys(baked).some(key => !['source', 'palette', 'roles', 'error'].includes(key)) ||
          definition.steps.length !== 1 || !['lut', 'paletteRemap'].includes(step?.type) ||
          step.enabled === false || (step.amount ?? 1) !== 1)
        throw new TypeError('A baked color stack needs one compiled step and an editable source');
      if (step.type === 'paletteRemap' ? !Array.isArray(baked.palette) || !baked.palette.length ||
          baked.palette.length > 48 || !Array.from(baked.palette).every(color => Number.isSafeInteger(color) && color >= 0 && color <= 0xffffff)
        : baked.palette !== undefined || baked.roles !== undefined)
        throw new TypeError('A baked palette needs up to 48 ordered RGB swatches');
      if (baked.roles !== undefined && (!record(baked.roles) || !Object.values(baked.roles).every(indices =>
        Array.isArray(indices) && indices.length && Array.from(indices).every(i =>
          Number.isSafeInteger(i) && i >= 0 && i < baked.palette.length))))
        throw new TypeError('Baked palette roles must reference the ordered swatches');
      if (!record(baked.error) || !['exact', 'sampled'].includes(baked.error.mode) ||
          !['maxChannelError', 'rmse'].every(key => Number.isFinite(baked.error[key]) && baked.error[key] >= 0))
        throw new TypeError('A baked color stack needs finite approximation metrics');
      validateStack(baked.source, depth + 1);
    }
    const ids = new Set();
    for (const step of definition.steps) {
      if (!record(step) || typeof step.type !== 'string' || !Object.hasOwn(fields, step.type))
        throw new TypeError('Unknown color stack operation: ' + step?.type);
      const allowed = fields[step.type];
      if (Object.keys(step).some(key => !allowed.includes(key) && !['type', 'id', 'amount', 'enabled', 'color'].includes(key)))
        throw new TypeError('Unknown property on a ' + step.type + ' color step');
      if (step.id !== undefined) {
        if (typeof step.id !== 'string' || !step.id.trim() || ids.has(step.id))
          throw new TypeError('Color stack step IDs must be distinct nonempty strings');
        ids.add(step.id);
      }
      if ((step.amount !== undefined && !unit(step.amount)) ||
          (step.enabled !== undefined && typeof step.enabled !== 'boolean'))
        throw new TypeError('Color stack steps need an amount in [0, 1] and a boolean enabled');
    }
  }

  function normalize(definition) {
    if (definition === undefined || definition === false) return definition;
    validateStack(definition);
    return { ...definition, steps: definition.steps.map(step =>
      step.type === 'lut' ? { ...step, lut: luts.normalize(step.lut) } : step),
      ...(definition.baked && { baked: { ...definition.baked, source: normalize(definition.baked.source) } }) };
  }

  function hue({ degrees }) {
    if (!Number.isFinite(degrees)) throw new TypeError('Hue rotation needs degrees');
    const shift=I.shift(degrees);
    if(!shift)return copy;
    return (rgb,out)=>copy(I.rotate(rgb[0],rgb[1],rgb[2],shift),out);
  }

  function channelMix({ matrix, offset = [0, 0, 0] }) {
    if (!Array.isArray(matrix) || matrix.length !== 3 || !Array.from(matrix).every(vector) || !vector(offset))
      throw new TypeError('Channel mixing needs a finite 3×3 matrix and optional RGB offset');
    const rows = matrix.map(row => row.slice()), shifts = offset.slice();
    return (rgb, out) => {
      for (let i = 0; i < 3; i++) {
        const [r, g, b] = rows[i];
        out[i] = I.channel(r,g,b,rgb[0],rgb[1],rgb[2],shifts[i]);
      }
    };
  }

  function oklabChroma({ correction, maxShift = .14, color }) {
    if (!Array.isArray(correction) || correction.length !== 2 || !Array.from(correction).every(vector) ||
        !Number.isFinite(maxShift) || maxShift <= 0 || maxShift > .5 || color !== undefined)
      throw new TypeError('OKLab chroma needs two finite correction rows, a shift limit from 0 to .5 and sRGB input');
    const [aRow, bRow] = correction.map(row => row.slice());
    if (![...aRow, ...bRow].some(Boolean)) return copy;
    return (rgb, out) => {
      const [L, a, b] = spaces.toOKLab(rgb);
      if (L <= 0 || L >= 1) { copy(rgb, out); return; }
      copy(I.correct(L,a,b,...aRow,...bRow,maxShift),out);
    };
  }

  function swatchReplace({ replacements, color }) {
    const hex = value => typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value);
    if (!record(replacements) || Object.keys(replacements).length > 48 || color !== undefined ||
        Object.entries(replacements).some(([from, to]) => !hex(from) || !hex(to)))
      throw new TypeError('Swatch replacement needs up to 48 hex pairs in working sRGB');
    const table = new Map();
    for (const [from, to] of Object.entries(replacements)) {
      const key = parseInt(from.slice(1), 16), rgb = I.unpack(parseInt(to.slice(1),16));
      if (table.has(key)) throw new TypeError('Duplicate swatch replacement ' + from);
      table.set(key, rgb);
    }
    if (!table.size) return copy;
    return (rgb, out) => {
      const replacement=rgb.every(x=>I.exact(x))&&table.get(I.pack(rgb[0],rgb[1],rgb[2]));
      copy(replacement || rgb, out);
    };
  }

  function transfer(step, resolveColor) {
    const { type, factor, pivot = .5 } = step;
    switch (type) {
      case 'exposure': {
        if (!Number.isFinite(step.stops)) throw new RangeError('Exposure needs finite stops');
        const gain = I.exposure(step.stops);
        if (!Number.isFinite(gain)) throw new RangeError('Exposure gain must be finite');
        return (rgb, out) => { for (let i = 0; i < 3; i++) out[i] = I.premul(rgb[i],gain); };
      }
      case 'contrast':
      case 'saturation': {
        if (!Number.isFinite(factor) || factor < 0 || (type === 'contrast' && !unit(pivot)))
          throw new RangeError(type + ' needs a nonnegative factor and contrast pivot in [0, 1]');
        if (factor === 1) return copy;
        return (rgb, out) => {
          const center = type === 'contrast' ? pivot : I.luminance(rgb[0],rgb[1],rgb[2]);
          for (let i = 0; i < 3; i++) out[i] = I.blend(center,rgb[i],factor);
        };
      }
      case 'hue': return hue(step);
      case 'channelMix': return channelMix(step);
      case 'oklabChroma': return oklabChroma(step);
      case 'swatchReplace': return swatchReplace(step);
      case 'curves': {
        const plan = curves.prepare(step.curves, resolveColor, step.color);
        if (!plan) throw new TypeError('A curves step needs a color transfer');
        return plan;
      }
      case 'lut': {
        const plan = luts.prepare(step.lut);
        return step.color === undefined ? plan.apply : spaces.wrap(plan.sample, step.color);
      }
    }
  }

  const same = (actual, expected) => actual?.length === expected.length && expected.every((n, i) => actual[i] === n);
  function prepare(definition, options = {}) {
    if (definition === undefined || definition === false) return null;
    validateStack(definition);
    const { paletteRemap, resolveColor, palette, roles } = options;
    const steps = [], locks = [];
    const strength = definition.amount ?? 1;
    const { baked } = definition;
    let sampleFallback, inDomain;
    if (baked) {
      let sourcePlan;
      const source = () => sourcePlan ??= prepare({ ...baked.source, amount: I.premul(baked.source.amount ?? 1,strength) }, options);
      if (baked.palette) {
        if (!same(palette, baked.palette) || !Object.entries(baked.roles ?? {}).every(([key, ramp]) => same(roles?.[key], ramp)))
          return source();
        inDomain = (rgb, index) => {
          const color = baked.palette[index];
          return color!==undefined&&I.unpack(color).every((x,i)=>x===rgb[i]);
        };
      } else {
        const { domainMin, domainMax } = luts.normalize(definition.steps[0].lut);
        inDomain = rgb => rgb[0] >= domainMin[0] && rgb[0] <= domainMax[0] &&
          rgb[1] >= domainMin[1] && rgb[1] <= domainMax[1] && rgb[2] >= domainMin[2] && rgb[2] <= domainMax[2];
      }
      sampleFallback = (rgb, out, index) => source().sample(rgb, out, index);
    }
    let indexed = false;
    for (const step of definition.steps) {
      const amount = step.amount ?? 1, active = strength !== 0 && step.enabled !== false && amount !== 0;
      if (step.type === 'paletteRemap') {
        if (!paletteRemap) throw new TypeError('Palette remap steps require a scene palette');
        const plan = paletteRemap(step.remap, step.color);
        if (!plan) throw new TypeError('A palette remap step needs a remap definition');
        if (active) {
          indexed = true;
          locks.push(plan);
          steps.push({ amount, run(rgb, out, index) { copy(plan.target(index, rgb) ?? rgb, out); } });
        }
      } else {
        const op = transfer(step, resolveColor);
        const run = ['curves', 'lut', 'oklabChroma', 'swatchReplace'].includes(step.type) ? op : spaces.wrap(op, step.color, { normalized: true });
        if (active) steps.push({ amount, run: (rgb, out) => run(rgb, out) });
      }
    }
    const changed = [0, 0, 0];
    const protectedBy = index => locks.find(plan => plan.protects(index));
    return Object.freeze({
      name: definition.name,
      requiresIndex: indexed,
      protects: index => Boolean(protectedBy(index)),
      sample(rgb, out = [0, 0, 0], index) {
        if (!rgb || !Number.isFinite(rgb[0]) || !Number.isFinite(rgb[1]) || !Number.isFinite(rgb[2]))
          throw new TypeError('A color stack needs finite RGB input');
        if (indexed && (!Number.isSafeInteger(index) || index < 0))
          throw new TypeError('This color stack needs a palette index');
        if (inDomain && !inDomain(rgb, index)) return sampleFallback(rgb, out, index);
        const locked = protectedBy(index);
        if (locked) { copy(locked.target(index), out); return out; }
        const r = rgb[0], g = rgb[1], b = rgb[2];
        copy(rgb, out);
        for (const { amount, run } of steps) {
          run(out, changed, index);
          for (let i = 0; i < 3; i++) {
            if (!Number.isFinite(changed[i])) throw new RangeError('A color stack step produced nonfinite RGB');
            out[i] = amount === 1 ? changed[i] : I.mix(out[i],changed[i],amount);
          }
        }
        if (strength !== 1 && steps.length) {
          out[0] = I.mix(r,out[0],strength);
          out[1] = I.mix(g,out[1],strength);
          out[2] = I.mix(b,out[2],strength);
        }
        return out;
      }
    });
  }

  return Object.freeze({ normalize, prepare });
}
