// SceneOptics descriptor validation, color callbacks and field handles.
import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
export function fields(I,media,common,original){
  const densities=original('VolumeField'),geometry=original('KIT.procedural.density');
  const palettes=original('AtmospherePalette');
  const {fog,box,sphere,shaft}=media;
  const nonnegative=(n,name)=>{
    if(!Number.isFinite(n)||n<0)throw new RangeError(name+' must be nonnegative');
    return n;
  };
  const record = (value, keys) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const unit = value => Number.isFinite(value) && value >= 0 && value <= 1;

  function settings(value) {
    if (!record(value, ['stops', 'edge']) || !Array.isArray(value.stops) || !value.stops.length || value.stops.length > 32)
      throw new TypeError('Field bands need one to 32 color stops');
    let last = -1;
    const stops = Array.from(value.stops, stop => {
      if (!record(stop, ['at', 'color']) || !unit(stop.at) || stop.at <= last || stop.color === undefined)
        throw new RangeError('Field band stops need a color and strictly increasing thresholds in [0, 1]');
      last = stop.at;
      return { at: stop.at, color: stop.color };
    });
    const { edge } = value;
    if (edge !== undefined && (!record(edge, ['width', 'color']) || !unit(edge.width) || edge.color === undefined || !I.edge(edge.width,stops[0].at,stops[1]?.at??1)))
      throw new RangeError('The field band edge needs a color and a positive width inside the first band');
    return { stops, ...(edge && { edge: { width: edge.width, color: edge.color } }) };
  }

  function bind({ stops, edge }, color) {
    const entries = stops.map(({ at, color: swatch }) => ({ at, rgb: color(swatch) }));
    const rim = edge && { at: entries[0].at, rgb: color(edge.color) };
    const thresholds=entries.map(row=>row.at);
    if(rim)entries.push(rim);
    return {palette:entries.map(entry=>entry.rgb),sample(value){
      if(!Number.isFinite(value))return;
      return entries[I.band(thresholds,edge?.width??0,value)];
    }};
  }

  const fieldBands={settings,bind};
  function resolve(source){
    switch(I.shape(typeof source?.sample==='function',typeof source?.type==='string'?source.type:'')){
      case 0: densities.bounds(source.bounds);return source;
      case 1: return geometry.fromPath(source);
      case 2: return densities.fromSdf({...source,bounds:source.bounds??source.field?.bounds});
      case 3: return geometry.fromTerrain(source);
      default: throw new TypeError('Shaped density needs a bounded field, path, SDF or terrain');
    }
  }
  function medium(profile,fallback,transform){
    const tint=profile.scatteringColor?transform?.(profile.scatteringColor)??profile.scatteringColor:fallback;
    const reflected=profile.reflection?transform?.(profile.reflectionColor)??profile.reflectionColor:profile.reflectionColor;
    const response=I.medium(profile.absorption,profile.scattering,profile.reflection,profile.depth.scale,p(tint),p(reflected));
    const rgb=xyz(response.tint);
    return {extinction:response.extinction,tint:tint.map((_,i)=>rgb[i])};
  }
  function colorVector(value){
    if(value.length!==3||!value.every(Number.isFinite))throw new TypeError('Volume colour must be a finite XYZ vector');
    return xyz(I.color(p(value)));
  }
  function volumeColor(value, palette) {
    if (typeof value === 'string' && /^#[\da-f]{6}$/i.test(value)) value = parseInt(value.slice(1), 16);
    else if (Number.isInteger(value)) value = palette[value];
    else if (Array.isArray(value)) return colorVector(value);
    if (!Number.isInteger(value))
      throw new TypeError('Volume colour must be a palette index, hex colour or RGB triple');
    return xyz(I.unpack(value));
  }

  function field(options = {}) {
    const { field, step = .16, lit = true, anisotropy = .15, ramp, bands, emissive = '#000000', emissiveGain = 0 } = options;
    if (typeof field?.sample !== 'function') throw new TypeError('Expected a bounded density field');
    const { min, max } = densities.bounds(field.bounds);
    if (![step,anisotropy,emissiveGain].every(Number.isFinite)||!I.march(step,anisotropy,emissiveGain)||typeof lit!=='boolean'||
        (ramp !== undefined && (bands !== undefined || !Array.isArray(ramp) || !ramp.length || ramp.length > 32)))
      throw new RangeError('Invalid density march or optical settings');
    return { type: 'field', ...common(options), field, min, max, step, lit, anisotropy, ramp, emissive, emissiveGain,
      ...(bands !== undefined && { bands: fieldBands.settings(bands) }) };
  }

  function shaped(options) {
    const { source, ...optics } = options ?? {};
    return field({ ...optics, field:resolve(source) });
  }
  function shapedVolumes(authored, override) {
    const source=override===true ? authored : override??authored;
    if (source===false || source===undefined) return [];
    if (!Array.isArray(source)) throw new TypeError('Shaped atmosphere must be a list of volumes');
    return source.map(v=>v?.type==='field' ? field(v) : shaped(v));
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
          else volume.density = nonnegative(volume.density * gain, 'Volume density');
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
          volume.density = nonnegative(volume.density * response.extinction, 'Optical volume extinction');
          volume.rgb = response.tint;
          // An authored field ramp supplies the scattering color at each height.
          volume.ramp = volume.ramp?.map(rgb => medium(volume.optical, rgb, transform).tint);
        }
        const field = palettes.compile(volume.paletteField, palettes.volumeDomains, color);
        if (field?.strength) volume.paletteField = field.frame?.(time) ?? field;
        else delete volume.paletteField;
        if (volume.bands) volume.bands = fieldBands.bind(volume.bands, swatch => {
          const rgb = color(swatch);
          return volume.optical ? medium(volume.optical, rgb, transform).tint : rgb;
        });
        if (volume.type === 'shaft') {
          const span=I.shaft(p(volume.from),p(volume.to));
          volume.height=numberValue(I.magnitude(span));
          volume.axis=xyz(I.divide(span,volume.height));
        }
        return volume;
      })
      .filter(d => d.density > 0);
  }

  return {api:{field,shaped,shapedVolumes,prepareVolumes},volumeColor};
}

export function materials(I,original){
  const lut=original('ColorLUT.normalize'),stack=original('ColorStack.normalize');
  const record=v=>!!v&&Object.getPrototypeOf(v)===Object.prototype;
  function merge(base,changes){
    const a=record(base)?base:{},b=record(changes)?changes:{};
    const keys=I.mergeKeys(Object.keys(a),Object.keys(b));
    return Object.fromEntries(keys.map(({name,changed})=>{
      const value=changed||Object.hasOwn(b,name)?b[name]:a[name];
      const type=(name==='lut'||name==='stack')?b.type??a.type:'';
      switch(I.strategy(name,typeof type==='string'?type:'',record(value),Array.isArray(value))){
        case 1:return [name,lut(value)];
        case 2:return [name,stack(value)];
        case 3:return [name,merge({},value)];
        case 4:return [name,merge(a[name],value)];
        case 5:return [name,value.slice()];
        default:return [name,value];
      }
    }));
  }
  function apply(base,layer){
    const source=Array.isArray(base)?{r:base}:base;
    return Object.assign({},source,{surface:merge(source?.surface,{layers:layer})});
  }
  return {
    localMaterial:(base,probe,options)=>apply(base,{local:{...options,type:'localReflection',probe}}),
    material:(base,plane,options)=>apply(base,{mirror:{...options,type:'planarReflection',plane}})
  };
}
