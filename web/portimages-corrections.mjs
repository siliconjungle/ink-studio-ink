// Correction image contracts from paq-color-corrections. Studio supplies
// authored curve evaluation, color conversion and swatch parsing.
import {numberValue} from './numeric-values.mjs';
export function makeCorrections({I,chunk,requireImage,descriptor,wrap,storage,pack,alphaAt,integerMax,
  convertColor,luminance,ColorSpace,ColorCurves}) {
  const point=v=>({x:v[0],y:v[1],z:v[2]});
  const mix=I.mix,fade=I.fade;
  const finite = Number.isFinite;
  const unit = n => finite(n) && n >= 0 && n <= 1;
  const tuple = (value, length) => Array.isArray(value) && value.length === length && Array.from(value).every(finite);
  const range = value => tuple(value, 2) && value[1] > value[0] && finite(value[1] - value[0]);
  const maxQuantileSamples = 16777216;

  function frame(source, colorOnly = false) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const color = spec.intent === 'color';
    if (!color && (colorOnly || grid.channels !== 1 || !['data', 'mask', 'height'].includes(spec.intent)))
      throw new TypeError('Material correction needs a typed ' + (colorOnly ? 'color image' : 'color image or scalar plane'));
    const divisor = integerMax(spec.precision) || 1;
    return { source, grid, spec, color, components: color ? 3 : 1,
      read(space = spec.colorSpace) {
        const decode = color && convertColor(spec, space);
        return decode ? (i, out) => decode(grid.data, i, out) : (i, out) => {
          out[0] = I.decode(grid.data[i],divisor);
          return 1;
        };
      }
    };
  }

  function apply(input, options, grade, space = input.spec.colorSpace) {
    const { grid, spec, color, components } = input;
    const { precision = spec.precision, outOfRange = 'clamp' } = options;
    if (!['clamp', 'error'].includes(outOfRange)) throw new TypeError('Unknown material correction range policy');
    if (!grade && precision === spec.precision) return input.source;
    const result = descriptor(grid, { ...spec, precision, domain: undefined });
    const { width, height, channels, pivot, data } = grid;
    const output = new storage[precision](data.length);
    const read = input.read(space);
    const destination = result.domain === 'unit' ? { space: spec.colorSpace, outOfRange } : spec.colorSpace;
    const encode = color && ColorSpace.prepare(space, destination);
    const sameSpace = space === spec.colorSpace;
    const encodeNative = sameSpace ? encode : color && ColorSpace.prepare(spec.colorSpace, destination);
    const readNative = sameSpace ? read : input.read();
    const rgb = [0, 0, 0], adjusted = [0, 0, 0];
    const hasAlpha = spec.alpha !== 'none';
    const batch=typeof grade==='object';
    const lanes=batch?new Float64Array(Math.min(width*height,chunk)*components):null;
    for(let start=0;start<data.length;start+=chunk*channels){
      const end=Math.min(data.length,start+chunk*channels);
      let graded;
      if(batch){
        let pos=0;
        for(let i=start;i<end;i+=channels){
          if(!alphaAt(data,i,spec))continue;
          read(i,rgb);
          for(let c=0;c<components;c++)lanes[pos++]=rgb[c];
        }
        graded=I.adjust(lanes.subarray(0,pos),grade);
      }
      let cursor=0;
      for(let i=start;i<end;i+=channels){
        const alpha = alphaAt(data, i, spec);
        if (hasAlpha) output[i + 3] = pack(alpha, result, true, 'error');
        let changed = false;
        if (grade && alpha) {
          if(batch){
            for(let c=0;c<components;c++)adjusted[c]=numberValue(graded[cursor++]);
            changed=true;
          }else{
            read(i,rgb);
            changed=grade(rgb,adjusted)!==false;
          }
        }
        if (!changed && precision === spec.precision) {
          for (let c = 0; c < components; c++) output[i + c] = data[i + c];
          continue;
        }
        if (changed) {
          if (encode) encode(adjusted, adjusted);
        } else {
          readNative(i, adjusted);
          if (encodeNative) encodeNative(adjusted, adjusted);
        }
        const association = spec.alpha === 'premultiplied' ? output[i + 3] ? alpha : 0 : 1;
        for (let c = 0; c < components; c++)
          output[i + c] = pack(association ? I.mul(adjusted[c],association) : 0, result, false, outOfRange);
      }
    }
    return wrap({ width, height, channels, pivot, data: output }, result);
  }

  // Mode numbers follow Adjustment in portimages_core.
  const plan=(mode,args,cdf=[],palette=[])=>({mode,args,cdf,palette});

  function measure(input, channel) {
    if (!['all', 'luminance', 'r', 'g', 'b', 'alpha', 'value'].includes(channel) ||
        (input.color ? channel === 'value' : !['all', 'luminance', 'value'].includes(channel)))
      throw new RangeError('Material correction channel does not match the image');
    const { grid, components, spec } = input;
    const read = input.read(channel === 'luminance' && input.color ? 'srgb-linear' : spec.colorSpace);
    const component = ['r', 'g', 'b'].indexOf(channel);
    const rgb = [0, 0, 0];
    function at(i, alpha) {
      if (channel === 'alpha') return alpha;
      read(i, rgb);
      return channel === 'luminance' && input.color ? luminance(rgb) : rgb[Math.max(0, component)];
    }
    function visit(callback, includeTransparent = false) {
      for (let i = 0; i < grid.data.length; i += grid.channels) {
        const alpha = alphaAt(grid.data, i, spec);
        if (!alpha && !includeTransparent) continue;
        if (channel === 'all') {
          read(i, rgb);
          for (let c = 0; c < components; c++) callback(rgb[c]);
        } else callback(at(i, alpha));
      }
    }
    return { at, visit };
  }

  function statistics(read,includeTransparent,name,bins=0,low=0,high=1){
    let state={count:0,below:0,above:0,min:0,max:0,inMin:0,inMax:0,counts:Array(bins).fill(0)};
    const values=new Float64Array(chunk);
    let used=0;
    read.visit(x=>{
      if(!finite(x))throw new RangeError(name+' needs finite decoded samples');
      values[used++]=x;
      if(used===chunk){
        state=I.statistics(values,state,low,high);
        used=0;
      }
    },includeTransparent);
    return used?I.statistics(values.subarray(0,used),state,low,high):state;
  }

  function histogramStats(input, { channel = 'luminance', bins = 256, range: domain = [0, 1], includeTransparent = false } = {}) {
    if (!Number.isSafeInteger(bins) || bins < 2 || bins > 4096 || !range(domain) || typeof includeTransparent !== 'boolean')
      throw new RangeError('Material histogram needs 2–4096 bins, an increasing finite range and a boolean transparency flag');
    const {counts,count,below,above,min,max,inMin,inMax}=statistics(measure(input,channel),includeTransparent,
      'Material histogram',bins,...domain);
    return { channel, range: domain.slice(), counts, count, below, above, min: count ? min : null, max: count ? max : null,
      inRange: count > below + above ? [inMin, inMax] : null };
  }

  function levelsCurve({ inputRange: input = [0, 1], outputRange: output = [0, 1], gamma = 1 } = {}) {
    const exponent = 1 / gamma;
    if (!range(input) || !tuple(output, 2) || !finite(output[1] - output[0]) || !finite(gamma) || gamma <= 0 || !finite(exponent))
      throw new RangeError('Material levels need finite input and output ranges and positive gamma');
    return plan(0,[...input,...output,exponent]);
  }

  function levels(source, options = {}) {
    return apply(frame(source), options, levelsCurve(options));
  }

  function autoLevels(source, options = {}) {
    const input = frame(source), { channel = 'all', percentiles = [.01, .99] } = options;
    if (!range(percentiles) || !percentiles.every(unit)) throw new RangeError('Auto levels needs increasing percentiles from 0 to 1');
    const read = measure(input, channel), endpoints = percentiles[0] === 0 && percentiles[1] === 1;
    const {count,min,max}=statistics(read,false,'Auto levels');
    let bounds = count ? [min, max] : null;
    if (bounds && !endpoints && min !== max) {
      if (count > maxQuantileSamples) throw new RangeError('Exact auto levels exceeds its percentile sample budget. Use [0, 1] percentiles.');
      const values = new Float64Array(count);
      let index = 0;
      read.visit(value => { values[index++] = value; });
      values.sort();
      bounds = percentiles.map(p => {
        const position = I.mul(p,count-1), low = Math.floor(position), high = Math.ceil(position);
        return mix(values[low], values[high], position - low);
      });
    }
    const flat = bounds === null || bounds[0] === bounds[1];
    const grade = levelsCurve({ ...options, inputRange: flat ? [0, 1] : bounds });
    const value = flat ? apply(input, options) : apply(input, options, grade);
    return { value, report: { channel, percentiles: percentiles.slice(), bounds, count, flat } };
  }

  function histogramAdjust(source, options = {}) {
    const input = frame(source);
    const { mode = 'equalize', range: domain = [0, 1], bins = 256, position = .5, span = .5, softness = 0, offset = 0 } = options;
    if (!range(domain) || !finite(position) || !finite(span) || span <= 0 || !finite(offset) || !finite(softness) || softness < 0)
      throw new RangeError('Invalid material histogram adjustment range or controls');
    const [low, high] = domain;
    const start = position - span / 2, end = position + span / 2;
    switch (mode) {
      case 'range': return apply(input, options, levelsCurve({ inputRange: domain, outputRange: [start, end] }));
      case 'shift': return apply(input, options, plan(1,[low,high,offset]));
      case 'scan': return apply(input, options, plan(2,[position,softness]));
      case 'select': return apply(input, options, plan(3,[start,end,softness]));
      case 'equalize': {
        const {counts,inRange}=histogramStats(input,{channel:'all',range:domain,bins});
        const cdf=I.distribution(counts);
        if(!cdf.length)return apply(input,options);
        return apply(input,options,plan(4,[low,high,...inRange],cdf));
      }
      default: throw new RangeError('Unknown material histogram adjustment ' + mode);
    }
  }

  function mask(input, options, select) {
    const { spec, grid: { width, height, data, channels, pivot } } = input;
    const { precision = 'float64', useAlpha = true, invert = false } = options;
    if (typeof useAlpha !== 'boolean' || typeof invert !== 'boolean') throw new TypeError('Invalid material mask controls');
    const target = descriptor({ width, height, channels: 1, data }, { ...spec, intent: 'mask', layout: 'r',
      precision, units: 'unitless', colorSpace: 'none', alpha: 'none', domain: undefined });
    const output = new storage[precision](width * height);
    for (let p = 0, i = 0; p < output.length; p++, i += channels) {
      const alpha = alphaAt(data, i, spec), gate = useAlpha ? alpha : 1;
      if (!gate) continue;
      const weight = select(i, alpha);
      output[p] = pack(I.mask(gate,weight,invert), target, false, 'clamp');
    }
    return wrap({ width, height, channels: 1, pivot, data: output }, target);
  }

  function threshold(source, options = {}) {
    const input = frame(source);
    const { level = .5, softness = 0, channel = 'luminance' } = options;
    if (!finite(level) || !finite(softness) || softness < 0 || channel === 'all')
      throw new RangeError('Material threshold needs a finite level, softness and one measurement channel');
    const read = measure(input, channel).at;
    return mask(input, options, (i, alpha) => fade(level - read(i, alpha), softness));
  }

  function hueGrade(source, options, hsl) {
    const input = frame(source, true);
    const { degrees = 0, saturation = 1, lightness = 0, valueFactor = 1, inputRange = 'error' } = options;
    if (!finite(degrees) || !finite(saturation) || saturation < 0 || !finite(lightness) || Math.abs(lightness) > 1 ||
        !finite(valueFactor) || valueFactor < 0 || !['error', 'clamp'].includes(inputRange))
      throw new RangeError('Invalid HSL or HSV adjustment');
    const display = input.spec.colorSpace.replace(/-linear$/, '');
    const shift = I.hueShift(degrees);
    if (!shift && saturation === 1 && (hsl ? lightness === 0 : valueFactor === 1) && inputRange === 'error')
      return apply(input, options);
    const convert = ColorSpace.prepare(display, { space: display, outOfRange: inputRange });
    return apply(input, options, (rgb, out) => {
      convert(rgb, rgb);
      const result=I.grade(rgb[0],rgb[1],rgb[2],hsl,shift,saturation,lightness,valueFactor);
      out[0]=result.x;
      out[1]=result.y;
      out[2]=result.z;
    }, display);
  }

  function exposure(source, options = {}) {
    const input = frame(source), { stops = 0 } = options, gain = I.stops(stops);
    if (!finite(stops) || !finite(gain)) throw new RangeError('Material exposure needs finite stops and gain');
    const native = input.spec.colorSpace, space = input.color && !native.endsWith('-linear') ? native + '-linear' : native;
    return stops === 0 ? apply(input, options) : apply(input, options, plan(5,[gain]), space);
  }

  function contrast(source, options = {}) {
    const { factor = 1, pivot = .5 } = options;
    if (!finite(factor) || factor < 0 || !finite(pivot)) throw new RangeError('Material contrast needs a nonnegative factor and finite pivot');
    const input = frame(source);
    return factor === 1 ? apply(input, options) : apply(input, options, plan(6,[pivot,factor]));
  }

  function invert(source, options = {}) {
    const { pivot = .5 } = options;
    if (!finite(pivot)) throw new RangeError('Material inversion needs a finite pivot');
    return apply(frame(source), options, plan(7,[pivot]));
  }

  function swatch(value, space) {
    return tuple(value, 3) ? value.slice() : ColorSpace.convert(ColorCurves.color(value), 'srgb', space);
  }

  function posterize(source, options = {}) {
    const { steps = 4, range: domain = [0, 1], palette } = options;
    const input = frame(source, palette !== undefined);
    if (palette !== undefined) {
      if (!Array.isArray(palette) || !palette.length || palette.length > 256 ||
          palette.length * input.grid.width * input.grid.height > 64e6)
        throw new RangeError('Material posterize needs a palette within its swatch visit budget');
      const entries = Array.from(palette, color => swatch(color, input.spec.colorSpace));
      return apply(input,options,plan(9,[],[],entries.map(point)));
    }
    if (!Number.isSafeInteger(steps) || steps < 2 || steps > 65536 || !range(domain))
      throw new RangeError('Material posterize needs 2–65536 steps and an increasing finite range');
    const [low, high] = domain;
    return apply(input, options, plan(8,[low,high,steps]));
  }

  function colorMatch(input, from, options) {
    const { metric = 'perceptual', tolerance = .04, softness = 0 } = options;
    if (!['rgb', 'perceptual', 'chroma'].includes(metric) || !finite(tolerance) || tolerance < 0 ||
        !finite(softness) || softness < 0)
      throw new RangeError('Invalid material color selection metric, tolerance or softness');
    const toSrgb = metric !== 'rgb' && ColorSpace.prepare(input.spec.colorSpace, 'srgb');
    const converted = [0, 0, 0];
    const feature = rgb => toSrgb ? ColorSpace.toOKLab(toSrgb(rgb, converted)) : rgb;
    const target = feature(swatch(from, input.spec.colorSpace));
    return rgb => {
      return I.colorWeight(point(feature(rgb)),point(target),metric==='chroma',tolerance,softness);
    };
  }

  function colorSelect(source, color, options = {}) {
    const input = frame(source, true), read = input.read(), select = colorMatch(input, color, options), rgb = [0, 0, 0];
    return mask(input, options, i => { read(i, rgb); return select(rgb); });
  }

  function colorReplace(source, from, to, options = {}) {
    const input = frame(source, true), { amount = 1 } = options;
    if (!unit(amount)) throw new RangeError('Material color replacement amount needs to be in [0, 1]');
    const select = colorMatch(input, from, options), replacement = swatch(to, input.spec.colorSpace);
    return apply(input, options, (rgb, out) => {
      const weight = I.mul(amount,select(rgb));
      if (!weight) return false;
      for (let c = 0; c < 3; c++) out[c] = mix(rgb[c], replacement[c], weight);
    });
  }

  function curve(source, definition, options = {}) {
    const input = frame(source), { channel = 'all' } = options;
    if (!(input.color ? ['all', 'r', 'g', 'b'].includes(channel) : channel === 'all' || channel === 'value'))
      throw new RangeError('Curve channel does not match the typed image');
    const evaluate = ColorCurves.scalar(definition);
    const selected = ['r', 'g', 'b'].indexOf(channel);
    return apply(input, options, (rgb, out) => {
      for (let c = 0; c < input.components; c++)
        out[c] = selected < 0 || c === selected ? evaluate(rgb[c]) : rgb[c];
    });
  }

  return Object.freeze({
    curve, levels, autoLevels, histogram: (source, options) => histogramStats(frame(source), options), histogramAdjust,
    hsl: (source, options = {}) => hueGrade(source, options, true),
    hsv: (source, options = {}) => hueGrade(source, options, false),
    exposure, contrast, threshold, invert, posterize, colorSelect, colorReplace
  });
};
