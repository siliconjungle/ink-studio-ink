// Typed image descriptors and option contracts from paq-advanced-height-images.
import {numberValue} from './numeric-values.mjs';
export function makeHeight({I,requireImage,descriptor,wrap,pack,storage,integerMax,fields,alignedGrid,field},
  {borders},morphology,filters,normals) {
  const maxCells = 4e6, visitBudget = 128e6;
  const finite = Number.isFinite;
  const within = (x, lo, hi) => finite(x) && x >= lo && x <= hi;
  function settings(options, keys) {
    if (!fields(options, keys)) throw new TypeError('Unknown advanced height filter option');
  }

  function frame(source, border) {
    const { raster: grid, descriptor: spec } = requireImage(source, 'height');
    if (grid.width * grid.height > maxCells) throw new RangeError('Advanced height filter exceeds its grid budget');
    return { grid, spec, tiling: borders(border, spec.tiling) };
  }

  function plane({ grid, spec }, data, intent, units, precision) {
    const out = { ...grid, channels: 1, data };
    return wrap(out, descriptor(out, { intent, precision, units, tiling: spec.tiling,
      sampling: spec.sampling, pixelPitchMm: spec.pixelPitchMm, materialSeed: spec.materialSeed }));
  }

  function outputHeight(input, precision, sample) {
    if (!['float32', 'float64'].includes(precision)) throw new RangeError('Height output needs float32 or float64');
    const target = descriptor(input.grid, { ...input.spec, precision });
    const data=storage[precision].from(sample(),x=>pack(numberValue(x),target,false,'error'));
    return wrap({ ...input.grid, data }, target);
  }

  function spacingFor(spec, spacing) {
    const result = spacing ?? (spec.units === 'mm' ? spec.pixelPitchMm : undefined) ?? [1, 1];
    if (!Array.isArray(result) || result.length !== 2 || !Array.from(result).every(n => finite(n) && n > 0))
      throw new RangeError('Height spacing needs two positive values in the source height units');
    return result;
  }

  function bevel(source, options = {}) {
    settings(options, ['channel', 'threshold', 'invert', 'border', 'width', 'height', 'profile', 'side']);
    const { width = 3, height = 2, profile = 'round', side = 'inside', border = {}, ...selection } = options;
    if (!within(width, .125, 128) || !within(height, -4096, 4096) ||
        !['linear', 'round', 'smooth'].includes(profile) || !['inside', 'outside', 'both'].includes(side))
      throw new RangeError('Invalid bevel width, height, profile or side');
    const distance = morphology.signedDistance(source, { ...selection, border, maxDistance: width + 1 });
    const input = frame(distance, border);
    return outputHeight(input,'float32',()=>I.bevel(input.grid.data,width,height,
      ['linear','round','smooth'].indexOf(profile),['inside','outside','both'].indexOf(side)));
  }

  function emboss(source, options = {}) {
    settings(options, ['azimuth', 'elevation', 'strength', 'bias', 'border', 'method', 'spacing']);
    const { azimuth = -135, elevation = 35, strength = 1, bias = .5, border = {}, method = 'scharr', spacing } = options;
    if (!finite(azimuth) || !within(elevation, 0, 90) || !within(strength, 0, 8) || !within(bias, 0, 1))
      throw new RangeError('Invalid emboss light or strength');
    const input = frame(source, border);
    const n = normals.heightToNormal(source, { method, border, spacing: spacingFor(input.spec, spacing), precision: 'float64' }).raster.data;
    const data=Float32Array.from(I.emboss(n,input.grid.data.length,azimuth,elevation,strength,bias),numberValue);
    return plane(input, data, 'mask', 'unitless', 'float32');
  }

  function heightShadow(source, options = {}) {
    settings(options, ['azimuth', 'elevation', 'softness', 'reach', 'step', 'bias', 'border', 'filter', 'spacing', 'opacity']);
    const { azimuth = -135, elevation = 25, softness = 0, reach = 32, step = 1, bias = .01,
      border = {}, filter = 'linear', spacing, opacity = 1 } = options;
    if (!finite(azimuth) || !within(elevation, .1, 89.9) || !within(softness, 0, 30) || !within(reach, 0, 512) ||
        !within(step, .25, 16) || !finite(bias) || bias < 0 || !['nearest', 'linear'].includes(filter) || !within(opacity, 0, 1))
      throw new RangeError('Invalid height shadow direction, sampling, bias or softness');
    const input = frame(source, border), { grid: { width, height, data: heights }, spec } = input;
    const count = opacity ? Math.ceil(reach / step) : 0;
    if (heights.length * count * (filter === 'linear' ? 4 : 1) > visitBudget)
      throw new RangeError('Height shadow exceeds its sample budget. Reduce reach or increase step.');
    const light=I.light(azimuth,elevation,softness,...spacingFor(spec,spacing));
    if(!finite(light.high)||!finite(light.low))throw new RangeError('Height shadow spacing exceeds its numeric range');
    const data=Float32Array.from(I.shadow(heights,field(input.grid,input.tiling),light,reach,step,count,
      filter==='linear',bias,opacity),numberValue);
    return plane(input, data, 'mask', 'unitless', 'float32');
  }

  function heightFrequency(source, options = {}) {
    settings(options, ['fineRadius', 'coarseRadius', 'fineGain', 'midGain', 'coarseGain', 'precision', 'border']);
    const { fineRadius = 2, coarseRadius = 12, fineGain = 1, midGain = 1, coarseGain = 1,
      precision = 'float64', border = {} } = options;
    if (!Number.isSafeInteger(fineRadius) || !Number.isSafeInteger(coarseRadius) ||
        fineRadius < 1 || coarseRadius > 64 || coarseRadius <= fineRadius ||
        ![fineGain, midGain, coarseGain].every(n => within(n, -16, 16)))
      throw new RangeError('Height frequency needs two increasing Gaussian radii and bounded band gains');
    const input = frame(source, border), samples = input.grid.data;
    const blur = radius => filters.gaussianBlur(source, { radius, border, precision: 'float64' }).raster.data;
    const a = blur(fineRadius), b = blur(coarseRadius);
    const band=part=>outputHeight(input,precision,()=>I.band(samples,a,b,fineGain,midGain,coarseGain,part));
    const fine=band(1),mid=band(2),coarse=band(3),value=band(0);
    return { value, fine, mid, coarse };
  }

  function edgeWear(source, options = {}, mask = null) {
    settings(options, ['radius', 'threshold', 'softness', 'amount', 'depth', 'edge', 'border']);
    const { radius = 3, threshold = .06, softness = .24, amount = 1, depth = 0, edge = 'convex', border = {} } = options;
    if (!Number.isSafeInteger(radius) || radius < 1 || radius > 64 || !finite(threshold) || threshold < 0 ||
        !finite(softness) || softness < 0 || !within(amount, 0, 1) || !finite(depth) || depth < 0 ||
        !['convex', 'concave', 'both'].includes(edge))
      throw new RangeError('Invalid edge wear radius, response or removal depth');
    const input = frame(source, border), heights = input.grid.data;
    const selection = mask === null ? null : requireImage(mask, 'mask');
    if (selection && (!alignedGrid(source, selection, true) || selection.descriptor.units !== 'unitless'))
      throw new TypeError('Edge wear mask must be an aligned unitless mask');
    const divisor = selection && (integerMax(selection.descriptor.precision) || 1);
    const low = filters.gaussianBlur(source, { radius, precision: 'float64', border }).raster.data;
    const data=Float32Array.from(I.wear(heights,low,selection?.raster.data??[],divisor??1,threshold,softness,amount,
      ['convex','concave','both'].indexOf(edge)),numberValue);
    const height=depth?outputHeight(input,input.spec.precision,()=>I.removeWear(heights,data,depth)):source;
    return { value: plane(input, data, 'mask', 'unitless', 'float32'), height };
  }

  return Object.freeze({ bevel, emboss, heightShadow, heightFrequency, edgeWear });
};
