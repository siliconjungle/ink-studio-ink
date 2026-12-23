import {numberValue} from './numeric-values.mjs';
import {point as pack,xyz} from './geometry-values.mjs';

export function descriptors(I,load,{bands:fieldBands,compile}){
  const point = (value, name) => {
    if (!Array.isArray(value) || value.length !== 3 || !value.every(Number.isFinite))
      throw new TypeError(name + ' must be a finite XYZ vector');
    return value.slice();
  };
  const positive = (n, name) => {
    if (!(Number.isFinite(n) && I.validDepth(0,n))) throw new RangeError(name + ' must be positive');
    return n;
  };
  const nonnegative = (n, name) => {
    if (!(Number.isFinite(n) && I.bounded(n,0,Number.MAX_VALUE))) throw new RangeError(name + ' must be nonnegative');
    return n;
  };

  const common = ({ density = 0.2, color = '#99b1c4', near = 0, far, id, tags, mediumKind, optical,lit,step=.2,anisotropy=0,paletteField } = {}) => {
    if((lit!==undefined||paletteField)&&(lit!==undefined&&typeof lit!=='boolean'||typeof step!=="number"||typeof anisotropy!=="number"||!I.validLit(step,anisotropy)))throw new RangeError('Invalid lit volume settings');
    nonnegative(near, 'Volume near distance');
    if (far !== undefined && (!Number.isFinite(far) || !I.validDepth(near,far)))
      throw new RangeError('Volume far distance must exceed near');
    return { density: nonnegative(density, 'Volume density'), color, near, far, ...(id !== undefined && { id }),
      ...(tags !== undefined && { tags }), ...(mediumKind !== undefined && { mediumKind }),
      ...(optical !== undefined && { optical: load('KIT.optical.material')(optical) }),...(lit!==undefined&&{lit,step,anisotropy}),
      ...(paletteField !== undefined && { paletteField, step }) };
  };
  function fog(options = {}) {
    const { bottom, top, depthBand } = options;
    if (
      (bottom !== undefined && !Number.isFinite(bottom)) ||
      (top !== undefined && !Number.isFinite(top)) ||
      (bottom !== undefined && top !== undefined && !I.validDepth(bottom,top))
    )
      throw new RangeError('Invalid height-fog range');
    if (depthBand !== undefined && (!depthBand || !Array.isArray(depthBand.axis) || depthBand.axis.length !== 3 ||
      !depthBand.axis.every(Number.isFinite) || !Number.isFinite(depthBand.low) || !Number.isFinite(depthBand.high) ||
      depthBand.high <= depthBand.low || !Number.isFinite(depthBand.step) || depthBand.step <= 0 ||
      depthBand.sample !== undefined && typeof depthBand.sample !== 'function'))
      throw new TypeError('Invalid bound atmosphere depth band');
    return { type: 'fog', ...common(options), bottom, top, ...(depthBand && {depthBand}) };
  }
  function sphere(options) {
    return {
      type: 'sphere',
      ...common(options),
      at: point(options.at, 'Mist centre'),
      radius: positive(options.radius, 'Mist radius')
    };
  }
  function box(options) {
    const min = point(options.min, 'Volume minimum'),
      max = point(options.max, 'Volume maximum');
    if (min.some((n, i) => !I.validDepth(n,max[i]))) throw new RangeError('Volume bounds must have positive extent');
    return { type: 'box', ...common(options), min, max };
  }
  function shaft(options) {
    const from = point(options.from, 'Shaft start'),
      to = point(options.to, 'Shaft end');
    const delta=xyz(I.delta(pack(to),pack(from)));
    if(!delta.every(Number.isFinite))throw new TypeError('Shaft direction must be a finite XYZ vector');
    if(!(Math.hypot(...delta)>1e-9))throw new RangeError('Shaft direction must be nonzero');
    return { type: 'shaft', ...common(options), from, to, radius: positive(options.radius, 'Shaft radius') };
  }

  function volumeColor(value, palette) {
    if (typeof value === 'string' && /^#[\da-f]{6}$/i.test(value)) value = parseInt(value.slice(1), 16);
    else if (Number.isInteger(value)) value = palette[value];
    else if (Array.isArray(value)) return point(value, 'Volume colour').map(n => I.unitColor(n));
    if (!Number.isInteger(value))
      throw new TypeError('Volume colour must be a palette index, hex colour or RGB triple');
    return xyz(I.unpackVolumeColor(value));
  }

  function field(options = {}) {
    const { field, step = .16, lit = true, anisotropy = .15, ramp, bands, emissive = '#000000', emissiveGain = 0 } = options;
    if (typeof field?.sample !== 'function') throw new TypeError('Expected a bounded density field');
    const { min, max } = load('VolumeField.bounds')(field.bounds);
    if (![step,anisotropy,emissiveGain].every(Number.isFinite)||typeof lit!=='boolean'||!I.validMarch(step,anisotropy,emissiveGain)||
        (ramp !== undefined && (bands !== undefined || !Array.isArray(ramp) || !ramp.length || ramp.length > 32)))
      throw new RangeError('Invalid density march or optical settings');
    return { type: 'field', ...common(options), field, min, max, step, lit, anisotropy, ramp, emissive, emissiveGain,
      ...(bands !== undefined && { bands: fieldBands.settings(bands) }) };
  }

  function resolve(source) {
    if (typeof source?.sample==='function') {
      load('VolumeField.bounds')(source.bounds);
      return source;
    }
    switch (source?.type) {
      case 'path': return load('KIT.procedural.density.fromPath')(source);
      case 'sdf': return load('VolumeField.fromSdf')({ ...source, bounds:source.bounds??source.field?.bounds });
      case 'terrain': return load('KIT.procedural.density.fromTerrain')(source);
      default: throw new TypeError('Shaped density needs a bounded field, path, SDF or terrain');
    }

  }
  function medium(profile,fallback,transform){
    const p=load('KIT.optical.material')(profile);
    const total=I.extinction(p.absorption,p.scattering,p.reflection);
    const tint=p.scatteringColor?transform?.(p.scatteringColor)??p.scatteringColor:fallback;
    const reflected=p.reflection?transform?.(p.reflectionColor)??p.reflectionColor:p.reflectionColor;
    return {extinction:I.multiply(total,p.depth.scale),
      tint:tint.map((value,i)=>I.medium(value,p.scattering,reflected[i],p.reflection,total))};
  }
  function shaped(options) {
    const { source, ...optics } = options ?? {};
    return field({ ...optics, field:resolve(source) });
  }
  const volumeKinds = { fog, sphere, box, shaft, field };
  function prepareVolumes(list, palette = [], colorFor, densityGain, time = 0) {
    if (!Array.isArray(list)) throw new TypeError('Atmosphere must be a list of volumes');
    return list
      .map(d => {
        if (!d || !Object.hasOwn(volumeKinds, d.type)) throw new TypeError('Unknown atmosphere volume');
        const volume = volumeKinds[d.type](d);
        if (densityGain) {
          const gain = densityGain(volume);
          if (gain && typeof gain.sample === 'function' && Number.isFinite(gain.step) && gain.step > 0)
            volume.densityField = gain;
          else volume.density = nonnegative(numberValue(I.multiply(volume.density,+gain)), 'Volume density');
        }
        const transform = colorFor?.(volume);
        const color = value => {
          const rgb = volumeColor(value, palette);
          return transform ? transform(rgb) : rgb;
        };
        volume.rgb = color(volume.color);
        if (volume.type === 'field') {
          volume.ramp = volume.ramp?.map(color);
          volume.emissiveRgb = color(volume.emissive);
        }
        if (volume.optical) {
          const response = medium(volume.optical, volume.rgb, transform);
          volume.density = nonnegative(I.multiply(volume.density,response.extinction), 'Optical volume extinction');
          volume.rgb = response.tint;
          // An authored field ramp supplies the scattering color at each height.
          volume.ramp = volume.ramp?.map(rgb => medium(volume.optical, rgb, transform).tint);
        }
        const field = compile(volume.paletteField,load('AtmospherePalette.volumeDomains'),color);
        if (field?.strength) volume.paletteField = field.frame?.(time) ?? field;
        else delete volume.paletteField;
        if (volume.bands) volume.bands = fieldBands.bind(volume.bands, swatch => {
          const rgb = color(swatch);
          return volume.optical ? medium(volume.optical, rgb, transform).tint : rgb;
        });
        if (volume.type === 'shaft') {
          const span = xyz(I.delta(pack(volume.to),pack(volume.from)));
          volume.height = Math.hypot(...span);
          volume.axis = span.map(n => I.divide(n,volume.height));
        }
        return volume;
      })
      .filter(d => d.density > 0);
  }

  function lighting(settings,palette,options){
    return load('VolumeLight.lighting')(settings,volumeColor,palette,options);
  }
  return {...volumeKinds,shaped,prepare:prepareVolumes,lighting};
}
