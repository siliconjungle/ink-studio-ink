import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function optics(I){
  const mix=(a,b,t)=>numberValue(I.mix(a,b,t));
  const bounded=(v,lo,hi,name)=>{
    if(!Number.isFinite(v)||!I.bounded(v,lo,hi))throw new RangeError(name+' is out of range');
  };
  const record=(value,name)=>{
    if(!value||typeof value!=='object'||Array.isArray(value)||![Object.prototype,null].includes(Object.getPrototypeOf(value)))
      throw new TypeError(name+' needs an object');
    return value;
  };
  const ranges={aerialStart:[0,1e6],aerialDensity:[0,64],aerialContrast:[0,1]};
  function withCelestials(sky, celestial, background = [0, 0, 0]) {
    if (!celestial || (!celestial.visible && !celestial.replacesSun)) return sky;
    if (!sky && !celestial.visible) return sky;
    const backdrop = sky ?? { orthoFov: Math.PI / 3, sun: [0, 1, 0], sunStrength: 0, sunColor: background,
      sunEdge: 0, sunCore: 1, horizon: background, zenith: background, ground: background, splats: [] };
    if (!celestial.replacesSun) return { ...backdrop, celestial };
    const sun = celestial.sun;
    return { ...backdrop, celestial, sun: sun?.direction ?? backdrop.sun, sunColor: sun?.color ?? backdrop.sunColor,
      sunStrength: sun ? numberValue(I.multiply(+backdrop.sunStrength,+sun.gain)) : 0 };
  }

  function aerial(authored, override, profile = {}) {
    const enabled = override ?? authored;
    if (enabled === false || enabled === undefined) return null;
    function settings(value) {
      if (value === true || value === false || value === undefined) return {};
      const result = record(value, 'Aerial perspective');
      if (Object.keys(result).some(key => !['start', 'density', 'contrast'].includes(key)))
        throw new TypeError('Aerial perspective needs start, density and contrast settings');
      return result;
    }
    const { start = profile.aerialStart ?? 8, density = profile.aerialDensity ?? .065,
      contrast = profile.aerialContrast ?? .15 } = { ...settings(authored), ...settings(override ?? undefined) };
    bounded(start, ...ranges.aerialStart, 'Aerial start distance');
    bounded(density, ...ranges.aerialDensity, 'Aerial density');
    bounded(contrast, ...ranges.aerialContrast, 'Aerial contrast');
    return I.aerialActive(density,contrast) ? { start, density, contrast } : null;
  }

  function airTransmission(settings,distance){
    return numberValue(I.transmission(+settings.contrast,+settings.density,+distance));
  }
  function atmosphere(sky,ray,output,diskVisible){
    const height=ray[1],horizon=height>0?sky.zenith:sky.ground;
    const gradient=numberValue(I.gradient(height));
    const fade=sky.bands?sky.bands(gradient):gradient;
    const direction=point(ray),angle=numberValue(I.dot(direction,point(sky.sun)));
    const visible=diskVisible&&!sky.celestial?.replacesSun&&height>=0;
    const sunlight=numberValue(I.sunlight(height,angle,visible,visible?+sky.sunEdge:0,visible?+sky.sunCore:1,+sky.sunStrength));
    const ramp=height>=0?sky.paletteRamp:undefined;
    if(ramp)ramp.sample(numberValue(I.ramp(direction,ramp.axis==='elevation',ramp.start,ramp.span)),output);
    for(let c=0;c<3;c++){
      const base=mix(sky.horizon[c],horizon[c],fade);
      output[c]=ramp?mix(base,output[c],ramp.strength):base;
    }
    const field=sky.paletteField;
    if(field){
      const value=field.source==='elevation'||field.source==='azimuth'
        ?numberValue(I.field(direction,field.source==='elevation',field.source==='azimuth'?field.low:0)):sunlight;
      field.apply(value,output,output,field.strength);
    }
    for(let c=0;c<3;c++)output[c]=mix(output[c],sky.sunColor[c],sunlight);
    return output;
  }
  function scattering(sky,direction,output=[0,0,0]){
    const ray=direction[1]>=0?direction:xyz(I.horizon(direction[0],direction[2]));
    return atmosphere(sky,ray,output,false);
  }
  function shade(sky,ray,output=[0,0,0]){
    atmosphere(sky,ray,output,true);
    for(const s of sky.splats){
      const alpha=numberValue(I.splat(point(ray),point(s.direction),point(s.right),point(s.up),s.size[0],s.size[1],s.opacity));
      if(alpha===-1)continue;
      for(let i=0;i<3;i++)output[i]=mix(output[i],s.color[i],alpha);
    }
    return sky.celestial?sky.celestial.shade(ray,output):output;
  }
  function forReflection(sky){
    const field=sky?.paletteField;
    return I.reflectPalette(field!=null,field?.reflections===false)?{...sky,paletteField:undefined}:sky;
  }
  return {aerial,airTransmission,withCelestials,shade,scattering,forReflection};
}

export function shadows(I){
  const record = (value, name) => {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) throw new TypeError(name + ' needs an object');
    return value;
  };
  const vector = (value, size, name) => {
    if (!Array.isArray(value) || value.length !== size || !Array.from(value).every(Number.isFinite))
      throw new TypeError(name + ' needs ' + size + ' finite numbers');
    return value.slice();
  };
  const number = (value, lo, hi, name) => {
    if (!Number.isFinite(value) || !I.bounded(value,lo,hi)) throw new RangeError(name + ' is out of range');
    return value;
  };
  function shadowSettings(authored, override, profile = {}) {
    const enabled = override ?? authored;
    if (enabled === false || enabled === undefined) return null;
    const settings = value => value === true || value === false || value === undefined ? {} : record(value, 'Cloud shadows');
    const merged = { ...settings(authored), ...settings(override ?? undefined) };
    if (Object.keys(merged).some(key => !['strength', 'softness', 'direction'].includes(key)))
      throw new TypeError('Cloud shadows need strength, softness or direction settings');
    const { strength = profile.cloudShadowStrength ?? .72, softness = profile.cloudShadowSoftness ?? .7, direction } = merged;
    number(strength, 0, 1, 'Cloud shadow strength');
    number(softness, 0, 1000, 'Cloud shadow softness');
    if (direction !== undefined) {
      const length = Math.hypot(...vector(direction, 3, 'Cloud light direction'));
      if (!length || !Number.isFinite(length)) throw new RangeError('Cloud light direction must be nonzero');
    }
    return strength ? { strength, softness, direction } : null;
  }

  return shadowSettings;
}
