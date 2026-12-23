// Host contracts and output buffers adapted from Studio color-space.js.
export function colorSpace(I) {
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const triple = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const modes = ['preserve', 'clamp', 'error'];
  const names = ['srgb', 'srgb-linear', 'display-p3', 'display-p3-linear'];
  const working = Object.freeze({ space: 'srgb' });

  function toOKLab(input) {
    const [r,g,b]=input.map(x=>I.linear(+x));
    return I.lab(+r,+g,+b);
  }
  function fromOKLab([l,a,b]) {return I.gamut(+l,+a,+b);}

  function descriptor(input = working) {
    const value = typeof input === 'string' ? { space: input } : input;
    if (!record(value) || Object.keys(value).some(key => !['space', 'range', 'outOfRange'].includes(key)))
      throw new TypeError('Expected a color space, range and outOfRange descriptor');
    const { space = 'srgb', range = [0, 1], outOfRange = 'preserve' } = value;
    if (!names.includes(space)) throw new RangeError('Unknown color space: ' + space);
    if (!modes.includes(outOfRange)) throw new RangeError('Color range policy needs preserve, clamp or error');
    let min, max;
    if (Array.isArray(range) && range.length === 2 && Array.from(range).every(Number.isFinite)) {
      min = [range[0], range[0], range[0]];
      max = [range[1], range[1], range[1]];
    } else if (record(range) && Object.keys(range).every(key => key === 'min' || key === 'max') &&
      triple(range.min) && triple(range.max)) {
      min = range.min.slice();
      max = range.max.slice();
    }
    if (!min || max.some((n, i) => !I.increasing(min[i],n)))
      throw new RangeError('Color ranges need finite, increasing bounds for each channel');
    return Object.freeze({ space, outOfRange,
      range: Object.freeze({ min: Object.freeze(min), max: Object.freeze(max) }) });
  }

  function settings(value) {
    if (value === undefined) return undefined;
    if (!record(value) || Object.keys(value).some(key => key !== 'input' && key !== 'output'))
      throw new TypeError('A color transform contract needs input and output descriptors');
    return Object.freeze({ input: descriptor(value.input), output: descriptor(value.output) });
  }

  function bounded(value, min, max, policy) {
    if (!Number.isFinite(value)) throw new RangeError('Color conversion needs finite RGB components');
    if (policy === 'preserve' || (value >= min && value <= max)) return value;
    if (policy === 'error' && I.outside(value,min,max))
      throw new RangeError('RGB component ' + value + ' is outside [' + min + ', ' + max + ']');
    return I.bound(value,min,max);
  }

  const bounds = channel => channel.range.max.map((max, i) => I.span(channel.range.min[i],max));

  function prepare(from, to) {
    const a = descriptor(from), b = descriptor(to), inputSpan = bounds(a), outputSpan = bounds(b);
    const sourceP3 = a.space.startsWith('display-p3'), targetP3 = b.space.startsWith('display-p3');
    const changeSpace = a.space !== b.space;
    const linearize = changeSpace && !a.space.endsWith('-linear'), compress = changeSpace && !b.space.endsWith('-linear');
    const sameRange = a.range.min.every((min, i) => min === b.range.min[i] && a.range.max[i] === b.range.max[i]);
    const rgb = [0, 0, 0];
    return (input, out = [0, 0, 0]) => {
      if (!changeSpace && sameRange) {
        for (let i = 0; i < 3; i++) {
          const lo = a.range.min[i], hi = a.range.max[i];
          out[i] = bounded(bounded(input[i], lo, hi, a.outOfRange), lo, hi, b.outOfRange);
        }
        return out;
      }
      for (let i = 0; i < 3; i++) {
        const n = bounded(input[i], a.range.min[i], a.range.max[i], a.outOfRange);
        const value = I.fraction(n,a.range.min[i],inputSpan[i]);
        rgb[i] = linearize ? I.linear(value) : value;
      }
      const values=sourceP3===targetP3?rgb:I.transform(...rgb,targetP3);
      for (let i = 0; i < 3; i++) {
        const encoded=I.scale(compress?I.encoded(values[i]):values[i],b.range.min[i],outputSpan[i]);
        out[i] = bounded(encoded, b.range.min[i], b.range.max[i], b.outOfRange);
      }
      return out;
    };
  }

  function wrap(transfer, contract, { normalized = false } = {}) {
    const color = settings(contract);
    if (!color) return transfer;
    const enter = prepare(working, color.input), leave = prepare(color.output, working);
    const inputSpan = bounds(color.input), outputSpan = bounds(color.output);
    const input = [0, 0, 0], result = [0, 0, 0];
    return (rgb, out = [0, 0, 0], argument) => {
      enter(rgb, input);
      if (normalized) for (let i = 0; i < 3; i++) input[i] = I.fraction(input[i],color.input.range.min[i],inputSpan[i]);
      transfer(input, result, argument);
      if (normalized) for (let i = 0; i < 3; i++) result[i] = I.scale(+result[i],color.output.range.min[i],outputSpan[i]);
      return leave(result, out);
    };
  }

  return Object.freeze({ descriptor, settings, prepare, wrap, toOKLab, fromOKLab, convert: (rgb, from, to, out) => prepare(from, to)(rgb, out) });
}
