// Host validation and callback buffers adapted from paq-advanced-texture-images.
import {numberValue} from './numeric-values.mjs';
export function makeTexture({I,requireImage,descriptor,wrap,integerMax,fields,alignedGrid,
  alphaAt,convertColor,luminance,field,storage},{borders,workingSamples}) {
  const maxCells = 4e6, visitBudget = 128e6;
  const finite = Number.isFinite, integer = Number.isSafeInteger;
  const within = (n, low, high) => finite(n) && n >= low && n <= high;

  function settings(options, keys) {
    if (!fields(options, keys)) throw new TypeError('Unknown advanced texture filter option');
  }

  function bounded(source, intent) {
    const image = requireImage(source, intent), { width, height } = image.raster;
    if (width * height > maxCells) throw new RangeError('Advanced texture filter exceeds its grid budget');
    return image;
  }


  function working(grid,spec,tiling) {
    const {channels,data}=grid;
    const transform=spec.intent==='color'&&!spec.colorSpace.endsWith('-linear');
    const input={grid:field(grid,tiling),alpha:spec.alpha!=='none',associated:spec.alpha==='premultiplied'&&!transform};
    if(!transform)return {input,samples:I.decoded(data,integerMax(spec.precision)||1)};
    const samples=new Float64Array(data.length),rgb=[0,0,0];
    const read=convertColor(spec,spec.colorSpace+'-linear');
    for(let i=0;i<data.length;i+=channels){
      const a=read(data,i,rgb);
      samples.set(rgb,i);
      if(channels===4)samples[i+3]=a;
    }
    return {input,samples};
  }
  // A zero token leaves the original pixel untouched. A negative token
  // raises the appropriate error at that point in the output stream.
  function apply(grid,spec,patch,repaired) {
    const {channels,data}=grid;
    const out=new storage[spec.precision](data),values=new Float64Array(channels);
    const {write}=workingSamples(spec,data,channels);
    for(let i=0,j=0,p=0;i<data.length;i+=channels,p++){
      const token=patch[j++];
      if(token<0)throw new RangeError(repaired?'Scan illumination multipliers must be in [1/32, 32]':
        'Slope blur gradient exceeds its numeric range');
      if(!token)continue;
      if(repaired)repaired[p]=patch[j++];
      for(let c=0;c<channels;c++)values[c]=numberValue(patch[j++]);
      out.fill(0,i,i+channels);
      write(values,i,out);
    }
    return wrap({...grid,data:out},spec);
  }
  function slopeBlur(source, slopeSource, options = {}) {
    settings(options, ['distance', 'samples', 'mode', 'slopeGain', 'border', 'mapBorder', 'filter']);
    const image = bounded(source), driver = bounded(slopeSource, 'height');
    const { raster: grid, descriptor: spec } = image, { width, height, channels } = grid;
    const { distance = 6, samples = 8, mode = 'average', slopeGain = 1, border = {},
      mapBorder = {}, filter = 'linear' } = options;
    if (!within(distance, -128, 128) || !integer(samples) || !within(samples, 2, 32) ||
        !['average', 'min', 'max'].includes(mode) || !within(slopeGain, 0, 64) || !['linear', 'nearest'].includes(filter))
      throw new RangeError('Slope blur needs bounded travel, samples, gain and a valid blend mode');
    const tiling = borders(border, spec.tiling), driverTiling = borders(mapBorder, driver.descriptor.tiling);
    if (!distance || !slopeGain) return source;
    if (width * height * samples * (filter === 'linear' ? 20 : 17) > visitBudget)
      throw new RangeError('Slope blur exceeds its sample budget');
    const {input,samples:values}=working(grid,spec,tiling);
    return apply(grid,spec,I.trailBlur(values,input,driver.raster.data,field(driver.raster,driverTiling),
      distance,samples,filter==='linear',['average','min','max'].indexOf(mode),slopeGain));
  }

  function seamRepair(source, options = {}) {
    settings(options, ['axes', 'width', 'strength']);
    const image = bounded(source), { raster: grid, descriptor: spec } = image;
    const { width, height, channels, data } = grid;
    const { axes = 'both', width: band = 8, strength = 1 } = options, size = Array.isArray(band) ? Array.from(band) : [band, band];
    if (!['u', 'v', 'both'].includes(axes) || !within(strength, 0, 1) ||
        size.length !== 2 || !size.every(n => integer(n) && within(n, 1, 256)))
      throw new RangeError('Seam repair needs valid axes, blend widths and strength');
    if (!strength || width === 1 && height === 1) return source;
    const u = axes !== 'v' && width > 1, v = axes !== 'u' && height > 1;
    if (!u && !v) return source;
    const {input,samples}=working(grid,spec,spec.tiling);
    return apply(grid,spec,I.seams(samples,input,u?size[0]:0,v?size[1]:0,strength));
  }

  function alignedPlane(source, other, kind) {
    const { raster: grid, descriptor: spec } = requireImage(other);
    if (!alignedGrid(source, other, true) || spec.units !== 'unitless' || grid.channels !== 1 ||
        (kind === 'mask' ? spec.intent !== 'mask' : !['mask', 'data'].includes(spec.intent)))
      throw new TypeError('Scan cleanup ' + kind + ' must be an aligned unitless scalar image');
    const divisor = integerMax(spec.precision) || 1;
    return I.decoded(grid.data,divisor);
  }

  function scanCleanup(source, options = {}, mask = null, illumination = null) {
    settings(options, ['radius', 'threshold', 'support', 'amount', 'border', 'illuminationStrength', 'reference']);
    const image = bounded(source), { raster: grid, descriptor: spec } = image;
    const { width, height, channels, data: original } = grid;
    const { radius = 1, threshold = .15, support = .8, amount = 1, border = {},
      illuminationStrength = 1, reference = 1 } = options;
    if (!integer(radius) || !within(radius, 1, 4) || !finite(threshold) || threshold < 0 ||
        !within(support, .5, 1) || !within(amount, 0, 1) || !within(illuminationStrength, 0, 1) ||
        !within(reference, 1 / 32, 32)) throw new RangeError('Invalid scan cleanup outlier or illumination options');
    const color = spec.intent === 'color', count = width * height;
    if(!color&&(channels!==1||spec.intent==='normal'))
      throw new TypeError('Typed image analysis needs a color channel or a single-plane numeric image');
    const gate=mask===null?[]:alignedPlane(source,mask,'mask');
    if (illumination !== null && !color) throw new TypeError('Scan illumination compensation needs a color source');
    const gain = illumination === null ? null : alignedPlane(source, illumination, 'illumination');
    if (amount && count * (2 * radius + 1) ** 2 > 24e6)
      throw new RangeError('Scan cleanup exceeds its neighborhood budget');
    const tiling=borders(border,spec.tiling);
    const {input,samples}=working(grid,spec,tiling);
    const rgb=[0,0,0],read=color&&convertColor(spec,'srgb-linear');
    const coverage=new Float64Array(count),values=new Float64Array(count);
    for(let p=0;p<count;p++){
      const i=p*channels;
      coverage[p]=alphaAt(original,i,spec);
      if(!color)values[p]=samples[p];
      else if(coverage[p]){read(original,i,rgb);values[p]=luminance(rgb);}
      if(!finite(values[p]))throw new RangeError('Scan cleanup received a nonfinite measurement');
    }
    const patch=I.cleanup(samples,input,{values,coverage,gate,gain:gain??[]},
      {threshold,support,amount,radius,reference,illumination:illuminationStrength});
    const repaired=new Float32Array(count),value=apply(grid,spec,patch,repaired);
    const maskGrid = { width, height, channels: 1, pivot: grid.pivot, data: repaired };
    const maskSpec = descriptor(maskGrid, { intent: 'mask', precision: 'float32', tiling: spec.tiling,
      sampling: spec.sampling, pixelPitchMm: spec.pixelPitchMm, materialSeed: spec.materialSeed });
    return { value, repaired: wrap(maskGrid, maskSpec) };
  }

  return Object.freeze({ slopeBlur, seamRepair, scanCleanup });

}
