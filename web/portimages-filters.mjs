// The host validates plans, owns color callbacks and checks allocation budgets.
// All filtering and association run on interleaved Ink batches.
import {numberValue} from './numeric-values.mjs';
export function makeFilters({I,requireImage,descriptor,wrap,storage,pack,integerMax,convertColor,fields,edges,ColorSpace}) {
  function weights(radius,kind,sigma=Math.max(.5,radius/2)) {
    if (!Number.isSafeInteger(radius) || radius<0 || radius>64 || kind!=='gaussian' || !Number.isFinite(sigma) || sigma<=0)
      throw new RangeError('Blur needs a radius from 0 to 64 and a positive sigma');
    return I.weights(radius,sigma);
  }
  const finite = Number.isFinite;
  const inRange = (n, min, max) => finite(n) && n >= min && n <= max;
  const integer = (n, min, max) => Number.isSafeInteger(n) && inRange(n, min, max);
  const pair = (value, check) => Array.isArray(value) && value.length === 2 && Array.from(value).every(check);
  const edgeModes = ['clamp', 'wrap', 'mirror', 'transparent'];
  const maxVisits = 128000000, maxBytes = 192 * 1024 * 1024;

  function frame(source, options, detail = false, signed = false) {
    const { raster: grid, descriptor: spec } = requireImage(source);
    const { width, height, channels } = grid, color = spec.intent === 'color';
    const { intensity = 1, border = {}, space = 'linear',
      precision = signed ? 'float64' : spec.precision, outOfRange = signed ? 'error' : 'clamp' } = options;
    if (spec.intent === 'normal' || !color && spec.alpha !== 'none')
      throw new TypeError('Material filters need color or unassociated numeric channels. Split other channels first.');
    if (!inRange(intensity, 0, detail ? 16 : 1) || !['linear', 'native'].includes(space) ||
        !['error', 'clamp'].includes(outOfRange) || signed && space !== 'linear' ||
        typeof border !== 'string' && !fields(border, ['u', 'v']))
      throw new RangeError('Invalid material filter intensity, border, space or range policy');
    const { u = spec.tiling.u, v = spec.tiling.v } = typeof border === 'string' ? { u: border, v: border } : border;
    if (!edgeModes.includes(u) || !edgeModes.includes(v)) throw new RangeError('Unknown material filter border');
    const native = spec.colorSpace;
    const working = color && space === 'linear' && !native.endsWith('-linear') ? native + '-linear' : native;
    const target = descriptor(grid, { ...spec, precision, domain: undefined,
      ...(signed && color && { colorSpace: working }), ...(signed && spec.intent === 'mask' && { intent: 'data' }) });
    return { source, grid, spec, target, color, working, policy: outOfRange, intensity, width, height, channels,
      components: color ? 3 : channels, alpha: color && channels === 4, field:{width,height,channels,u:edges.indexOf(u),v:edges.indexOf(v)} };
  }

  function checkWork(input, visits, workingBuffers) {
    const { width, height, channels, target } = input;
    const pixels = width * height;
    if (pixels * visits > maxVisits) throw new RangeError('Material filter exceeds its sample budget');
    if (pixels * channels * (8 * workingBuffers + storage[target.precision].BYTES_PER_ELEMENT) > maxBytes)
      throw new RangeError('Material filter exceeds its working memory budget');
  }

  function decode(input) {
    const { grid: { data }, spec, color, working, alpha, channels } = input;
    if (!color) return I.decoded(data,integerMax(spec.precision)||1);
    const out=new Float64Array(data.length);
    const read = convertColor(spec, working), rgb = [0, 0, 0];
    for (let i = 0; i < data.length; i += channels) {
      const coverage = read(data, i, rgb);
      if (alpha) out[i + 3] = coverage;
      out.set(rgb,i);
    }
    return I.associated(out,channels);
  }

  function encode(input, data) {
    const { grid, target, color, working, policy, channels, alpha } = input;
    const output = new storage[target.precision](data.length);
    const destination = target.domain === 'unit' ? { space: target.colorSpace, outOfRange: policy } : target.colorSpace;
    const convert = color && ColorSpace.prepare(working, destination), rgb = [0, 0, 0];
    if(!color){
      for(let i=0;i<data.length;i++)output[i]=pack(numberValue(data[i]),target,false,policy);
    } else {
      const straight=I.displayChannels(data,channels,integerMax(target.precision),target.precision==='float32');
      for(let i=0;i<data.length;i+=channels){
        const coverage=alpha?numberValue(straight[i+3]):1;
        if(alpha)output[i+3]=pack(coverage,target,true,'error');
        for(let c=0;c<3;c++)rgb[c]=numberValue(straight[i+c]);
        convert(rgb,rgb);
        const gain=target.alpha==='premultiplied'?coverage:1;
        for(let c=0;c<3;c++)output[i+c]=pack(I.mul(rgb[c],gain),target,false,policy);
      }
    }
    return wrap({ ...grid, data: output }, target);
  }

  function unchanged(input) {
    if (input.spec.precision === input.target.precision) return input.source;
    checkWork(input, 0, 1);
    return encode(input, decode(input));
  }

  function gaussianPlan(radius,sigma=Math.max(.5,radius/2)) {
    if(!integer(radius,0,64)||!finite(sigma)||sigma<=0)
      throw new RangeError('Blur needs a radius from 0 to 64 and a positive sigma');
    return I.gaussianPlans(radius,sigma);
  }

  function runBlur(input, plans, active = true) {
    if (!active || !input.intensity || !plans.length) return unchanged(input);
    checkWork(input, plans.reduce((total, plan) => total + plan.visits, 0), plans.length > 1 ? 3 : 2);
    const data = decode(input);
    return encode(input,I.filterPasses(data,input.field,plans,input.intensity));
  }

  function gaussianBlur(source, options = {}) {
    const { radius = 2, sigma } = options;
    return runBlur(frame(source, options), gaussianPlan(radius, sigma));
  }

  function directionalBlur(source, options = {}) {
    const { radius = 4, angle = 0, samples = 17 } = options;
    if (!inRange(radius, 0, 64) || !integer(samples, 2, 65))
      throw new RangeError('Directional blur needs radius 0–64 and 2–65 samples');
    if(!finite(angle))throw new RangeError('Material blur angle must be finite');
    return runBlur(frame(source,options),[I.directionalPlan(radius,samples,angle)],radius!==0);
  }

  function radialBlur(source, options = {}) {
    const input = frame(source, options);
    const { width, height } = input;
    const { radius = 7, center = [.5, .5], mode = 'spin', samples = 17 } = options;
    if (!inRange(radius, 0, 64) || !pair(center, n => inRange(n, 0, 1)) ||
        !['spin', 'zoom'].includes(mode) || !integer(samples, 2, 65))
      throw new RangeError('Radial blur needs radius 0–64, a normalized center, spin or zoom and 2–65 samples');
    return runBlur(input,[I.spinPlan(width,height,...center,radius,samples,mode==='spin')],radius!==0);
  }

  function anisotropicBlur(source, options = {}) {
    const { radii = [7, 2], angle = 0, sigma } = options;
    if(!finite(angle))throw new RangeError('Material blur angle must be finite');
    if (!pair(radii, n => integer(n, 0, 64)) || sigma !== undefined && !pair(sigma, n => finite(n) && n > 0))
      throw new RangeError('Anisotropic blur needs along/across radii 0–64 and optional positive sigmas');
    return runBlur(frame(source,options),I.anisotropicPlans(...radii,
      sigma?.[0]??Math.max(.5,radii[0]/2),sigma?.[1]??Math.max(.5,radii[1]/2),angle));
  }

  function variableBlur(source, radiusMap, options = {}) {
    const input = frame(source, options);
    const { radius = 4, sigma } = options;
    const { raster: map, descriptor: spec } = requireImage(radiusMap);
    if (!integer(radius, 0, 16) || map.width !== input.width || map.height !== input.height || map.channels !== 1 ||
        !['mask', 'data'].includes(spec.intent) || spec.units !== 'unitless')
      throw new RangeError('Variable blur needs radius 0–16 and an aligned unitless scalar radius map');
    const divisor = integerMax(spec.precision) || 1, row = weights(radius, 'gaussian', sigma);
    const {full,part:partial,valid}=I.countRadii(map.data,divisor);
    if(!valid)throw new RangeError('Variable blur radius map samples must be in [0, 1]');
    if ((!full && !partial) || !radius) return unchanged(input);
    if (full === map.data.length) return runBlur(input, gaussianPlan(radius, sigma));
    const kernelVisits = row.length ** 2;
    const visits = 1 + kernelVisits * (full + 4 * partial) / map.data.length;
    if(!input.intensity)return unchanged(input);
    checkWork(input,visits,2);
    const data=decode(input),filtered=I.varying(data,input.field,row,radius,map.data,divisor);
    return encode(input,input.intensity===1?filtered:I.blendPass(data,filtered,input.intensity));
  }

  function detailFilter(source, options, mode) {
    const signed = mode === 'highPass';
    const input = frame(source, options, true, signed);
    const { radius = mode === 'sharpen' ? 1 : 2, sigma, threshold = 0, bias = 0 } = options;
    const { alpha, intensity } = input;
    if (!finite(threshold) || threshold < 0 || !finite(bias) || mode === 'sharpen' && !integer(radius, 0, 64))
      throw new RangeError('Invalid detail filter radius, threshold or bias');
    const plans=mode==='sharpen'?(radius?[I.crossPlan(radius)]:[]):gaussianPlan(radius,sigma);
    if (!signed && (!plans.length || !intensity)) return unchanged(input);
    const activePlans = intensity ? plans : [];
    checkWork(input, activePlans.reduce((total, plan) => total + plan.visits, 0), Math.min(3, activePlans.length + 1));
    const data = decode(input), filtered = I.filterPasses(data,input.field,activePlans,1);
    return encode(input,I.detailPass(data,filtered,input.field,alpha,threshold,intensity,bias,signed));
  }

  function antialias(source, options = {}) {
    const input = frame(source, options);
    const { radius = .85, threshold = .08 } = options;
    if (!inRange(radius, 0, 2) || !finite(threshold) || threshold < 0)
      throw new RangeError('Antialias needs radius 0–2 and a nonnegative contrast threshold');
    if (!radius || !input.intensity) return unchanged(input);
    checkWork(input, 17, 2);
    return encode(input,I.antialias(decode(input),input.field,threshold,radius,input.intensity));
  }

  return Object.freeze({ gaussianBlur, directionalBlur, radialBlur, anisotropicBlur, variableBlur,
    highPass: (source, options = {}) => detailFilter(source, options, 'highPass'),
    unsharpMask: (source, options = {}) => detailFilter(source, options, 'unsharpMask'),
    sharpen: (source, options = {}) => detailFilter(source, options, 'sharpen'), antialias });
};
