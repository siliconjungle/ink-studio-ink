import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
export function lightingAPI(I,cookies,original){
  const palettes=original('AtmospherePalette');
  const dot=(a,b)=>I.dot(p(a),p(b));
  const vector = (value, name) => {
    if (!Array.isArray(value) || value.length !== 3 || !Array.from(value).every(Number.isFinite))
      throw new RangeError(name + ' expects a finite XYZ vector');
    return value.slice();
  };
  const number = (value, min, max, name) => {
    if (!Number.isFinite(value) || value < min || value > max) throw new RangeError(name + ' is out of range');
    return value;
  };

  function unit(value, name) {
    const direction = vector(value, name), length = numberValue(I.magnitude(p(direction)));
    if (!length || !Number.isFinite(length)) throw new RangeError(name + ' must be nonzero with finite length');
    return xyz(I.divide(p(direction),length));
  }

  function cookieRaster(raw,direction,outer,time,atTime) {
    if(!raw||typeof raw!=='object'||Array.isArray(raw))throw new TypeError('Spot cookie needs a raster');
    if(raw.mask!==undefined){if(!raw.mask||raw.mask.length!==raw.width*raw.height)throw new TypeError('Spot cookie needs a bounded byte mask');for(const v of raw.mask)if(!Number.isInteger(v)||v<0||v>255)throw new RangeError('Spot cookie mask needs bytes');}
    const projected=cookies.projection(raw,direction,outer,time,atTime),rgb=[0,0,0];
    const scalar=(toLight,forward=-dot(toLight,direction))=>I.peak(p(projected.sample(toLight,forward,rgb)));
    scalar.rgb=(toLight,forward=-dot(toLight,direction))=>{const out=projected.sample(toLight,forward),max=I.peak(p(out));return max?xyz(I.divide(p(out),max)):out;};
    scalar.projection=projected;return scalar;
  }

  function lighting(settings, color, palette, { time = 0, localLights = true, localShadows = true, celestialSun, areaLights = [], cutoutShadow } = {}) {
    const { ambient = .35, sun, point, points = [], spots = [], shadow } = settings || {};
    if (shadow !== undefined && typeof shadow !== 'function') throw new TypeError('Atmosphere shadow must be a ray query');
    if (!Array.isArray(points) || !Array.isArray(spots)) throw new TypeError('Volume points and spots must be arrays');
    let directional = null, animatedLocals = Boolean(cutoutShadow || areaLights?.some(light => light.cookie?.animated));
    if (sun) {
      directional = { direction: unit(celestialSun?.direction ?? sun.direction, 'Sun direction'), rgb: color(sun.color ?? '#fff3dc', palette),
        intensity: number(sun.intensity ?? .7, 0, 64, 'Sun intensity') * (celestialSun?.gain ?? 1),
        distance: number(sun.distance ?? 20, .001, 1000, 'Sun shadow distance') };
    }

    const atTime = value => {
      if (typeof value !== 'function') return value;
      animatedLocals = true;
      return value(time);
    };
    function local(light, name) {
      if (!light || typeof light !== 'object' || Array.isArray(light)) throw new TypeError(name + ' needs an object');
      const { castsShadow = true } = light;
      if (typeof castsShadow !== 'boolean') throw new TypeError(name + ' castsShadow must be boolean');
      const field = palettes.compile(light.paletteField, palettes.lightDomains, swatch => color(swatch, palette));
      return {
        at: vector(atTime(light.at), name + ' position'),
        rgb: color(light.color ?? '#ffd095', palette),
        intensity: number(atTime(light.intensity ?? 1), 0, 64, name + ' intensity'),
        radius: number(light.radius ?? 3, .001, 1000, name + ' radius'),
        paletteField: field?.frame?.(time) ?? field,
        castsShadow
      };
    }
    function spot(light) {
      const source = local(light, 'Spot light');
      const outer = number(light.outerAngle ?? 24, .01, 90, 'Spot outer angle');
      const inner = number(light.innerAngle ?? outer * .65, 0, outer, 'Spot inner angle');
      const direction = unit(atTime(light.direction), 'Spot direction');
      const surfaceIntensity = number(atTime(light.surfaceIntensity ?? 0), 0, 64, 'Spot surface intensity');
      const cookie = light.cookie === undefined || light.cookie === false ? undefined :
        cookieRaster(light.cookie, direction, outer, time, atTime);
      animatedLocals ||= !!cookie?.projection.animated;
      const prepared = { ...source, direction, innerCos: I.cosine(inner), outerCos: I.cosine(outer),
        surfaceIntensity, cookie };
      if(light.mediumShadow!==undefined){
        prepared.mediumTransmission=prepare(light.mediumShadow,prepared,outer,time);
        animatedLocals ||= Boolean(prepared.mediumTransmission);
      }
      return prepared;
    }
    const single = localLights && point ? local(point, 'Point light') : null;
    const pointLights = localLights ? Array.from(points, light => local(light, 'Point light')) : [];
    const preparedSpots = localLights ? Array.from(spots, spot) :
      spots.filter(light => light?.surfaceIntensity !== undefined).map(spot);
    const locals = localLights ? [...pointLights, ...preparedSpots] : [];
    return { ambient: number(ambient, 0, 64, 'Ambient light'), sun: directional, point: single,
      locals, surfaceSpots: preparedSpots.filter(light => light.surfaceIntensity), shadow, localShadows,
      localShadow: cutoutShadow ? (x, y, z, direction, stop) =>
        cutoutShadow([x, y, z], direction, stop) || shadow?.(x, y, z, direction, stop) : shadow,
      areas:localLights?areaLights:[],
      paletteLocals: Boolean(single?.paletteField?.strength || locals.some(light => light.paletteField?.strength)), animatedLocals: Boolean(localLights && animatedLocals) };
  }

  const maxHarmonics=12,volumeField=original('VolumeField');
  function prepare(settings, light, outerAngle, time) {
    if (!settings || typeof settings !== 'object' || Array.isArray(settings))
      throw new TypeError('A spotlight medium shadow needs settings');
    const { field, density = 1, resolution = 40, samples = 64, harmonics = 8 } = settings;
    const integer = (value, min, max) => Number.isSafeInteger(value) && value >= min && value <= max;
    if (typeof field?.sample !== 'function' || !Number.isFinite(density) || density < 0 ||
        !integer(resolution, 4, 96) || !integer(samples, 8, 128) ||
        !integer(harmonics, 1, Math.min(maxHarmonics, samples - 1)) || outerAngle > 89.9)
      throw new RangeError('Invalid spotlight medium shadow field, cone, or map settings');
    const bounds = volumeField.bounds(field.bounds);
    if (!density || !light.castsShadow || !(light.intensity || light.surfaceIntensity)) return undefined;
    let sample;
    return (x, y, z) => {
      sample ??= build(field, bounds, light, outerAngle, time, density, resolution, samples, harmonics);
      return sample(x, y, z);
    };
  }

  function build(field,{min,max},{at,direction,radius},angle,time,density,resolution,samples,harmonics){
    const cone=I.cone(p(direction),angle),size=resolution+1;
    const empty={near:0,inverse:0,total:0,coeff:[]};
    const profiles=new Array(size*size).fill(empty),weights=I.weights(samples,harmonics);
    for(let row=0;row<size;row++)for(let col=0;col<size;col++){
      const span=I.interval(cone,p(at),p(min),p(max),col,row,resolution,radius);
      if(span.depth<=1e-9)continue;
      const step=span.depth/samples;
      const amounts=I.positions(p(at),span,samples).map(({x,y,z})=>{
        const amount=field.sample(x,y,z,time)*density*step;
        if(!(amount>=0&&Number.isFinite(Math.fround(amount))))
          throw new RangeError('Spotlight medium shadow density must be finite and nonnegative');
        return amount;
      });
      const profile=I.profile(span,amounts,weights,harmonics);
      if(!Number.isFinite(numberValue(profile.total)))throw new RangeError('Spotlight medium shadow optical depth overflow');
      profiles[row*size+col]=profile;
    }
    return (x,y,z)=>{
      const q=I.query(cone,p(at),{x,y,z},resolution),i=q.index;
      return i<0?1:I.transmission(q,profiles[i],profiles[i+1],profiles[i+size],profiles[i+size+1]);
    };
  }
  return lighting;
}
