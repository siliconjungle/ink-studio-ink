// Transfer presets and callback interfaces from paq-color-transfers.
import {numberValue} from './numeric-values.mjs';
export function makeTransfers({I,native,requireImage,descriptor,wrap,storage,pack,alphaAt,
  integerMax,convertColor,luminance,dimensions,fields,ColorSpace,ColorCurves}) {
  const finite = Number.isFinite;
  const unit = n => finite(n) && n >= 0 && n <= 1;
  const point = value => Array.isArray(value) && value.length === 2 && Array.from(value).every(unit);
  const spaces = ['srgb', 'srgb-linear', 'display-p3', 'display-p3-linear'];
  const presets = {
    'linear': { kind: 'curve', label: 'Linear', value: { stops: [
      { id: 'black', at: 0, value: 0 }, { id: 'white', at: 1, value: 1 }
    ] } },
    'soft-contrast': { kind: 'curve', label: 'Soft contrast', value: { interpolation: 'bezier', stops: [
      { id: 'black', at: 0, value: .04, out: [.16, .04] },
      { id: 'middle', at: .48, value: .43, in: [.34, .27], out: [.64, .62] },
      { id: 'white', at: 1, value: .97, in: [.83, .95] }
    ] } },
    'lifted-ink': { kind: 'curve', label: 'Lifted ink', value: { interpolation: 'smooth', stops: [
      { id: 'black', at: 0, value: .14 }, { id: 'middle', at: .38, value: .51 }, { id: 'white', at: 1, value: .91 }
    ] } },
    'copper-tide': { kind: 'ramp', label: 'Copper Tide', value: { interpolation: 'linear', stops: [
      { id: 'shadow', at: 0, value: '#1b2037' }, { id: 'water', at: .32, value: '#3b8187' },
      { id: 'copper', at: .67, value: '#dd8d53' }, { id: 'light', at: 1, value: '#fff0bc' }
    ] } },
    'silver-mist': { kind: 'ramp', label: 'Silver Mist', value: { interpolation: 'smooth', stops: [
      { id: 'shadow', at: 0, value: '#202330' }, { id: 'fog', at: .58, value: '#809baa' },
      { id: 'light', at: 1, value: '#eff5e8' }
    ] } },
    'night-signal': { kind: 'ramp', label: 'Night Signal', value: { interpolation: 'step', stops: [
      { id: 'shadow', at: 0, value: '#201a34' }, { id: 'signal', at: .4, value: '#964966' },
      { id: 'ember', at: .72, value: '#fb9c62' }, { id: 'light', at: 1, value: '#ffe4aa' }
    ] } }
  };

  function preset(name) {
    if (!Object.hasOwn(presets, name)) throw new RangeError('Unknown material transfer preset ' + name);
    return structuredClone(presets[name]);
  }

  function ramp(definition) {
    if (!fields(definition, ['stops', 'interpolation', 'address', 'colorSpace', 'interpolationSpace']))
      throw new TypeError('Invalid material gradient ramp');
    const { colorSpace = 'srgb', interpolationSpace = 'native', ...stops } = definition;
    if (!spaces.includes(colorSpace) || !['native', 'linear'].includes(interpolationSpace))
      throw new RangeError('Material gradient needs a supported color space and native or linear interpolation');
    const display = !colorSpace.endsWith('-linear');
    const linear = display ? colorSpace + '-linear' : colorSpace;
    const tagged = display ? { space: colorSpace, outOfRange: 'clamp' } : colorSpace;
    const working = interpolationSpace === 'linear' ? linear : colorSpace;
    const toWorking = ColorSpace.prepare(colorSpace, working), toTag = ColorSpace.prepare(working, tagged);
    const sample = ColorCurves.rgba(stops, value => {
      const numeric = Array.isArray(value) && [3, 4].includes(value.length) && Array.from(value).every(finite);
      const rgb = numeric ? value.slice(0, 3) : ColorSpace.convert(ColorCurves.color(value), 'srgb', tagged);
      if (display && !rgb.every(unit))
        throw new RangeError('Display-encoded ramp pin RGB must be in [0, 1]');
      return [...toWorking(rgb), numeric ? value[3] ?? 1 : 1];
    });
    const rgb = [0, 0, 0];
    return { colorSpace, sample(value, out = [0, 0, 0, 0]) {
      sample(value, out);
      toTag(out, rgb);
      for (let c = 0; c < 3; c++) out[c] = rgb[c];
      return out;
    } };
  }

  function rasterize(width, height, pivot, metadata, definition, options, coordinate) {
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || !dimensions({ width, height }))
      throw new RangeError('Material gradient extent exceeds the raster budget');
    const { precision = 'float64', outOfRange = 'error' } = options;
    if (!['error', 'clamp'].includes(outOfRange)) throw new RangeError('Invalid material gradient range policy');
    const { colorSpace, sample } = ramp(definition);
    const { sampling, tiling, pixelPitchMm, materialSeed } = metadata;
    const grid = { width, height, channels: 4, pivot };
    const spec = descriptor(grid, { intent: 'color', colorSpace, precision, sampling, tiling, pixelPitchMm, materialSeed });
    const output = new storage[precision](width * height * 4);
    const color=[0,0,0,0];
    for(let y=0,p=0;y<height;y++){
      const {values,coverage}=coordinate(y);
      for(let x=0;x<width;x++,p++){
        sample(numberValue(values[x]),color);
        for(let c=0;c<3;c++)output[p*4+c]=pack(color[c],spec,false,outOfRange);
        output[p*4+3]=pack(I.mul(color[3],coverage?.[x]??1),spec,true,'clamp');
      }
    }
    return wrap({ ...grid, data: output }, spec);
  }

  function gradient(definition, width, height, options = {}) {
    const { from = [0, .5], to = [1, .5] } = options;
    if (!point(from) || !point(to)) throw new TypeError('Gradient endpoints need normalized UV coordinates');
    const line=I.segment(...from,...to,+width,+height);
    if(!numberValue(line.squared))throw new RangeError('Gradient endpoints must be distinct');
    return rasterize(width,height,undefined,{},definition,options,y=>({values:I.gradientLine(line,width,y)}));
  }

  function gradientMap(source, definition, options = {}) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const color = spec.intent === 'color';
    const { channel = color ? 'luminance' : 'value', range = [0, 1] } = options;
    const channels = color ? ['luminance', 'r', 'g', 'b', 'alpha'] : ['value'];
    if (!channels.includes(channel) || !color && (grid.channels !== 1 || !['data', 'mask', 'height'].includes(spec.intent)) ||
        !Array.isArray(range) || range.length !== 2 || !Array.from(range).every(finite) ||
        range[1] <= range[0] || !finite(range[1] - range[0]))
      throw new TypeError('Gradient mapping needs a compatible typed channel and increasing finite range');
    const read = color && convertColor(spec, channel === 'luminance' ? 'srgb-linear' : spec.colorSpace);
    const { width, height, pivot, data } = grid, scale = integerMax(spec.precision) || 1;
    const rgb = [0, 0, 0], component = ['r', 'g', 'b'].indexOf(channel);
    return rasterize(width,height,pivot,spec,definition,options,y=>{
      if(!color)return {values:I.rampValues(data.slice(y*width,(y+1)*width),scale,...range)};
      const coverage=new Float64Array(width),values=new Float64Array(width);
      for(let x=0;x<width;x++){
        const i=(y*width+x)*grid.channels;
        coverage[x]=channel==='alpha'?alphaAt(data,i,spec):read(data,i,rgb);
        values[x]=channel==='alpha'?coverage[x]:channel==='luminance'?luminance(rgb):rgb[component];
      }
      return {values:I.rampValues(values,1,...range),coverage};
    });
  }

  function gradientFromImage(source, options = {}) {
    const { raster: grid, descriptor: spec } = requireImage(source, 'color');
    const { path = [[0, .5], [1, .5]], count = 9, filter = spec.sampling,
      interpolation = 'linear', address = 'clamp', interpolationSpace = 'native' } = options;
    if (!Array.isArray(path) || path.length < 2 || path.length > 32 || !Array.from(path).every(point) ||
        !Number.isSafeInteger(count) || count < 2 || count > 256 || !['nearest', 'linear'].includes(filter))
      throw new RangeError('Image gradient needs 2–32 UV path points, 2–256 samples and a filter');
    const input=native(grid,{...spec,sampling:filter,tiling:{u:'clamp',v:'clamp'}});
    const pins=I.pinPath(grid.data,input,path.map(([x,y])=>({x,y})),path.length,count);
    if(!pins.length)throw new RangeError('Adjacent gradient path points must be distinct');
    const stops=pins.map(({at,red,green,blue,alpha},i)=>({
      id:'sample-'+String(i+1).padStart(3,'0'),at,value:[red,green,blue,alpha].map(numberValue)
    }));
    const definition = { stops, interpolation, address, interpolationSpace, colorSpace: spec.colorSpace };
    ramp(definition);
    return definition;
  }

  return Object.freeze({ preset, ramp, gradient, gradientMap, gradientFromImage });
};
