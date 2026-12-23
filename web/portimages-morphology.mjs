// Descriptor and host buffer contracts from paq-distance-images.
// Distance sweeps, seed selection and derivatives are batched in Ink.
export function makeMorphology({I,requireImage,descriptor,wrap,storage,integerMax,fields,alphaAt,
  convertColor,luminance,field}) {
  function measure(source, { channel } = {}, maxCells = 6000000) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const { width, height, channels, data } = grid;
    if (width * height > maxCells) throw new RangeError('Typed image analysis exceeds its grid budget');
    const color = spec.intent === 'color';
    const name = channel ?? (color ? spec.alpha === 'none' ? 'luminance' : 'alpha' : 'value');
    if (color ? !['luminance', 'r', 'g', 'b', 'alpha'].includes(name) :
      channels !== 1 || spec.intent === 'normal' || name !== 'value')
      throw new TypeError('Typed image analysis needs a color channel or a single-plane numeric image');
    const divisor = integerMax(spec.precision) || 1;
    const component = ['r', 'g', 'b'].indexOf(name), rgb = [0, 0, 0];
    const decode = color && name !== 'alpha' && convertColor(spec, name === 'luminance' ? 'srgb-linear' : spec.colorSpace);
    function sample(p) {
      if (!color) return I.decode(data[p],divisor);
      const i = p * channels;
      if (name === 'alpha') return alphaAt(data, i, spec);
      if (!alphaAt(data, i, spec)) return 0;
      decode(data, i, rgb);
      return component < 0 ? luminance(rgb) : rgb[component];
    }
    return { grid, spec, width, height, sample, units: color ? 'unitless' : spec.units };
  };
  const finite = Number.isFinite, maxCells = 6000000;
  const modes = ['clamp', 'wrap', 'mirror', 'transparent'];


  function borders(spec, border = {}) {
    if (typeof border !== 'string' && !fields(border, ['u', 'v']))
      throw new TypeError('Material morphology border needs a mode or u and v modes');
    const { u = spec.tiling.u, v = spec.tiling.v } = typeof border === 'string' ? { u: border, v: border } : border;
    if (!modes.includes(u) || !modes.includes(v)) throw new RangeError('Unknown material morphology border');
    return [u, v];
  }

  function plane(image, data, settings) {
    const { width, height, grid: { pivot }, spec: previous } = image;
    const layout = settings.layout ?? 'r', grid = { width, height, channels: layout.length, pivot, data };
    const spec = descriptor(grid, { ...previous, ...settings, layout, alpha: 'none', colorSpace: 'none', domain: undefined });
    return wrap(grid, spec);
  }

  function maskPlane(image, coverage, precision = 'float64') {
    if (!Object.hasOwn(storage, precision)) throw new TypeError('Unknown material morphology precision');
    const data = new storage[precision](coverage.length);
    const scale = integerMax(precision) || 1;
    for (let i = 0; i < data.length; i++) data[i] = scale === 1 ? coverage[i] : I.quantize(coverage[i],scale);
    return plane(image, data, { intent: 'mask', units: 'unitless', precision });
  }

  function features(source, options, signed, owners = false) {
    const image = measure(source, options), { width, height, spec, sample } = image;
    const { units = 'pixels', threshold = .5, invert = false } = options;
    if (!['pixels', 'normalized'].includes(units) || !finite(threshold) || typeof invert !== 'boolean')
      throw new RangeError('Distance needs pixels or normalized units, a finite threshold and a boolean invert flag');
    const border = borders(spec, options.border);
    const samples=new Float64Array(width*height);
    for(let p=0;p<samples.length;p++){
      samples[p]=sample(p);
      if(!finite(samples[p]))throw new RangeError('Material morphology needs finite decoded samples');
    }
    const transform=I.euclidean(samples,field({width,height,channels:1},{u:border[0],v:border[1]}),
      threshold,invert,signed,owners);
    return {...image,transform,scale:units==='pixels'?1:Math.min(width,height),
      distanceUnits: units === 'pixels' ? 'art-px' : 'normalized' };
  }

  function distancePlane(feature, { maxDistance = I.decode(I.magnitude(feature.width,feature.height),feature.scale),
    precision = 'float64' } = {}) {
    if (!finite(maxDistance) || maxDistance < 0 || !['float32', 'float64'].includes(precision) ||
        precision === 'float32' && !finite(Math.fround(maxDistance)))
      throw new RangeError('Distance needs a finite nonnegative cap and float32 or float64 precision');
    const data=storage[precision].from(I.limitDistances(feature.transform.distance,maxDistance,feature.scale));
    return plane(feature, data, { intent: 'height', units: feature.distanceUnits, precision });
  }

  function distance(source, options = {}) {
    const feature = features(source, options, false, true), { width, transform: { nearest } } = feature;
    const {coords,valid}=I.siteCoords(nearest,width);
    return {
      value: distancePlane(feature, options),
      nearest: plane(feature, Float32Array.from(coords), { intent: 'data', units: 'art-px', precision: 'float32', layout: 'rg' }),
      valid: maskPlane(feature, valid, 'unorm8')
    };
  }

  function signedDistance(source, options = {}) {
    return distancePlane(features(source, options, true), options);
  }

  function propagate(source, nearest) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const { raster: owners, descriptor: indices } = requireImage(nearest, 'data');
    const { width, height, channels, pivot, data } = grid;
    const samePair = (a, b) => a === b || a && b && a[0] === b[0] && a[1] === b[1];
    if (width * height > maxCells || width !== owners.width || height !== owners.height || indices.layout !== 'rg' ||
        indices.units !== 'art-px' || !samePair(pivot, owners.pivot) || !samePair(spec.pixelPitchMm, indices.pixelPitchMm))
      throw new TypeError('Material propagation needs an aligned nearest-seed coordinate image');
    const result=I.propagate(data,owners.data,field(grid,spec.tiling));
    if(result.invalid>=0)throw new RangeError('Invalid nearest-seed coordinate at index '+result.invalid);
    const output=storage[spec.precision].from(result.data);
    return wrap({ ...grid, data: output }, spec);
  }

  function morphology(source, options, erode) {
    const { radius = 1, precision = 'float64' } = options;
    if (!finite(radius) || radius < 0) throw new RangeError('Material morphology needs a finite nonnegative radius');
    const feature = features(source, options, erode);
    const coverage=I.radiusMask(feature.transform.distance,feature.scale,radius,erode);
    return maskPlane(feature, coverage, precision);
  }

  function outline(source, options = {}) {
    const { inner = 0, outer = 1, feather = 0, precision = 'float64' } = options;
    if (![inner, outer, feather].every(value => finite(value) && value >= 0))
      throw new RangeError('Material outline widths and feather must be finite and nonnegative');
    const feature=features(source,options,true);
    const {distance}=feature.transform;
    return {
      value:maskPlane(feature,I.outlines(distance,feature.scale,inner,outer,feather),precision),
      outer:maskPlane(feature,I.outlines(distance,feature.scale,0,outer,feather),precision),
      inner:maskPlane(feature,I.outlines(distance,feature.scale,inner,0,feather),precision)
    };
  }

  function edgeDetect(source, options = {}) {
    const image = measure(source, options), { width, height, sample } = image;
    const { method = 'sobel', threshold = .08, softness = 0, precision = 'float64' } = options;
    if (!['sobel', 'scharr'].includes(method) ||
        ![threshold, softness].every(value => finite(value) && value >= 0))
      throw new RangeError('Edge detection needs sobel or scharr and nonnegative threshold and softness');
    const [u,v]=borders(image.spec,options.border);
    const samples=new Float64Array(width*height);
    for(let p=0;p<samples.length;p++)samples[p]=sample(p);
    const result=I.edgeField(samples,field({width,height,channels:1},{u,v}),method==='sobel'?1:2,threshold,softness);
    if(!result.magnitude.every(finite))throw new RangeError('Edge derivative exceeds the finite sample range');
    const magnitude=Float64Array.from(result.magnitude),coverage=result.coverage;
    return { value: maskPlane(image, coverage, precision),
      magnitude: plane(image, magnitude, { intent: 'data', units: image.units, precision: 'float64' }) };
  }

  return {measure,morphology:Object.freeze({ distance, signedDistance, propagate,
    dilate: (source, options = {}) => morphology(source, options, false),
    erode: (source, options = {}) => morphology(source, options, true), outline, edgeDetect })};
};
