// Adapted from Studio target-selectors.js and splat-relighting.js.
// Host objects preserve metadata identity and JS UTF-16 name lengths.
import {point,xyz} from './geometry-values.mjs';
const asPoint=point;
export function selectors(I){
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const name = value => typeof value === 'string' && I.validName(value.length,value.trim().length,256);
  function prepare(selector) {
    if (!record(selector) || !Object.keys(selector).length) throw new TypeError('Expected a nonempty target selector');
    for (const [key, value] of Object.entries(selector)) {
      if (!I.allowed(key,name(value),Number.isSafeInteger(value)))
        throw new TypeError('Invalid target selector field: ' + key);
    }
    return Object.freeze({ ...selector });
  }

  function matches(selector, target) {
    return Object.entries(selector).every(([key, value]) => {
      const mode=I.match(key);
      if(mode){
        const values=mode===1?target.tags:target.prefabs;
        if(Array.isArray(values)&&typeof value==='string'&&Array.from(values).every(v=>typeof v==='string'))
          return I.includes(values,value);
        return values?.includes(value);
      }
      const actual=target[key];
      if(typeof actual==='string'&&typeof value==='string')return I.sameName(actual,value);
      if(typeof actual==='number'&&typeof value==='number')return I.sameId(actual,value);
      return actual===value;
    });
  }

  function objectScope(scope, target) {
    const mode=I.scope(scope.part===undefined||scope.part===target.part,scope.object===target.object,scope.object===target.entity);
    const key=[null,'object','entity'][mode];
    return key && { [key]:scope.object, ...(scope.part !== undefined && { part:scope.part }) };
  }

  function describe(target) {
    if (!record(target)) throw new TypeError('Expected named target metadata');
    for (const [key, value] of Object.entries(target)) {
      const names=(key==='tags'||key==='prefabs')&&Array.isArray(value)&&Array.from(value).every(name);
      if (!I.metadata(key,name(value),Number.isSafeInteger(value),typeof value==='boolean',names)) throw new TypeError('Invalid target metadata field: ' + key);
    }
    return target;
  }

  const namedGlass = (world, i) => I.glass(+(world.data?.[i * 16 + 11]??0));
  function index(world) {
    const { objectIds, materialIds, targetIds, objects, materials, targets } = world.renderMetadata ?? {};
    const cache = new Map();
    const stride = 8; // SurfaceLook.STRIDE
    const dims = [objects?.length ?? 1, materials?.length ?? 1, (world.surfaces?.length ?? 0) + 1];
    const packedKey = I.capacity(...dims,targets?.length??1);
    function row(i) {
      const objectId = objectIds?.[i] || 0, materialId = materialIds?.[i] || 0, targetId = targetIds?.[i] || 0;
      const glass = namedGlass(world, i);
      const surfaceSlot = world.surfaceData?.[i * stride] || 0;
      const surfaceName = world.surfaces?.[surfaceSlot - 1]?.settings?.id;
      const group = packedKey ? I.group({x:objectId,y:materialId,z:targetId},point(dims),surfaceSlot,glass) :
        [objectId, materialId, targetId, surfaceSlot, Number(glass)].join('/');
      if (!cache.has(group)) {
        const object = objects?.[objectId], material = materials?.[materialId], extra = targets?.[targetId];
        const surface = extra?.surface ?? surfaceName;
        cache.set(group, { kind: 'splat', ...(object != null && { object, entity: object }),
          ...(material != null && { material }), ...(name(surface) && { surface }),
          ...(glass && { mediumKind: 'glass', ...(name(surface ?? object) && { medium: surface ?? object }) }), ...extra });
      }
      return cache.get(group);
    }
    function groups(selector, { includeUnnamed = false } = {}) {
      const result = new Map();
      for (let i = 0; i < world.count; i++) {
        const target = row(i);
        if (!result.has(target)) result.set(target, !selector || matches(selector, target) ? { target, first: i, count: 0 } : null);
        const group = result.get(target);
        if (group) group.count++;
      }
      return [...result.values()].filter(group => group && I.retain(!!includeUnnamed,!!selector,Object.keys(group.target).length));
    }
    return { row, groups };
  }

  const medium = (id, kind, tags) => ({ kind: 'medium', ...(name(id) && { medium: id }), mediumKind: kind,
    ...(tags?.length && { tags }) });
  function media(world) {
    return [
      ...(world.atmosphere ?? []).map(volume => medium(volume.id, volume.mediumKind ?? volume.type, volume.tags)),
      ...(world.atmosphereDepthBands || []).map(band => medium(band.id, 'fog', band.tags)),
      ...(world.water?.media ?? []).map(item => medium(item.id, item.kind)),
      ...(world.reflections ?? []).map(item => medium(item.id, 'reflection', item.tags))
    ];
  }

  return {prepare,matches,objectScope,describe,index,name,medium,media,isGlass:namedGlass};
}
export function rigs(I,Target,Celestial){
  const white = [1, 1, 1];
  const vector = v => Array.isArray(v) && v.length === 3 && Array.from(v).every(Number.isFinite);
  const record = v => v && (Object.getPrototypeOf(v) === Object.prototype || Object.getPrototypeOf(v) === null);
  const fields = (v, keys, label) => {
    if (!record(v) || Object.keys(v).some(k => !keys.includes(k))) throw new TypeError('Invalid ' + label + ' settings');
  };
  function range(value, lo, hi, label) {
    if (typeof value!=='number'||!I.range(value,lo,hi)) throw new RangeError(label + ' must be in ' + lo + '..' + hi);
    return value;
  }
  function tint(value = '#ffffff') {
    if (typeof value !== 'string' || !/^#[0-9a-f]{6}$/i.test(value))
      throw new TypeError('A relight color needs #rrggbb');
    return xyz(I.tint(parseInt(value.slice(1),16)));
  }
  function directional(raw) {
    if (raw === false || raw === 'environment') return raw;
    fields(raw, ['direction', 'color', 'intensity'], 'relight sun');
    const { direction, color, intensity = 1 } = raw;
    const length = vector(direction) && Math.hypot(...direction);
    if (!(length > 1e-8 && Number.isFinite(length))) throw new TypeError('A relight sun needs a nonzero XYZ direction');
    return { direction: xyz(I.direction(asPoint(direction))), color: tint(color), intensity: range(intensity, 0, 8, 'Sun intensity') };
  }
  function point(raw) {
    fields(raw, ['at', 'range', 'color', 'intensity', 'enabled', 'select'], 'point light');
    const { at, range: reach = 4, color, intensity = 1, enabled = true, select } = raw;
    if (!vector(at) || typeof enabled !== 'boolean') throw new TypeError('A point light needs XYZ and a boolean enabled flag');
    range(reach, .001, 1024, 'Point light range');
    return { at, reach, reach2: I.reach2(reach), color: tint(color),
      intensity: range(intensity, 0, 8, 'Point light intensity'), enabled,
      select: select === undefined ? undefined : Target.prepare(select) };
  }
  function definition(input) {
    if (input === undefined || input === false || input === true) return {};
    fields(input, ['ambient', 'sun', 'referenceTime', 'strength', 'lights', 'select'], 'splat relighting');
    if (input.lights !== undefined && !record(input.lights)) throw new TypeError('Relight lights need a table of named lights');
    return input;
  }

  function settings(authored, override) {
    if (override === false || override === undefined && (authored === undefined || authored === false)) return null;
    const base = definition(authored), update = definition(override);
    const { ambient = .45, sun = 'environment', referenceTime = 0, strength = 1, select } = { ...base, ...update };
    const lights = new Map(Object.entries(base.lights ?? {}));
    for (const [id, patch] of Object.entries(update.lights ?? {})) {
      if (patch === null) lights.delete(id);
      else {
        if (!record(patch)) throw new TypeError('Point light edits need a settings object or null');
        lights.set(id, { ...lights.get(id), ...patch });
      }
    }
    if (lights.size > 32) throw new RangeError('A relight rig supports up to 32 point lights');
    const lamps = [];
    for (const [id, raw] of lights) {
      if (!Target.name(id)) throw new TypeError('A point light needs a name');
      const light = point(raw);
      if (light.enabled && light.intensity) lamps.push(light);
    }
    return { ambient: range(ambient, .02, 4, 'Relight ambient'), sun: directional(sun),
      referenceAmbient: range(base.ambient ?? .45, .02, 4, 'Reference ambient'),
      referenceSun: directional(base.sun ?? 'environment'), lamps,
      referenceTime: range(referenceTime, -1e9, 1e9, 'Relight reference time'),
      strength: range(strength, 0, 1, 'Relight strength'),
      select: select === undefined ? undefined : Target.prepare(select) };
  }

  function environmentSun(clock, celestial, time, profiles) {
    const tracks = celestial?.frame(time);
    if (tracks?.sun) return { direction: tracks.sun.direction, color: tracks.sun.color ?? white, intensity: tracks.sun.gain };
    if (tracks?.replacesSun) return null;
    const sampled = clock?.frame(time, profiles), sky = sampled?.sky;
    return sky && { direction: sky.sun, color: sky.sunColor, intensity: I.strength(sampled.parameters.daylight??1,sky.sunStrength) };
  }

  function frame(world, options, timeline) {
    const config = settings(world.relighting, options.relighting);
    if (!config?.strength) return null;
    const tracks = config.sun === 'environment' || config.referenceSun === 'environment' ?
      Celestial.settings(world.celestialTracks, options.celestialTracks) : null;
    const at = time => environmentSun(timeline?.clock, tracks, time, options.skyProfiles);
    const sun = config.sun === 'environment' ? at(timeline?.skyTime ?? 0) : config.sun;
    const reference = config.referenceSun === 'environment' ? at(config.referenceTime) : config.referenceSun;
    const same = !sun?.intensity && !reference?.intensity ||
      sun?.intensity === reference?.intensity && sun.direction.every((v, i) => v === reference.direction[i]) &&
      sun.color.every((v, i) => v === reference.color[i]);
    if (same && !I.changed(config.ambient,config.referenceAmbient,config.lamps.length)) return null;
    return { ...config, sun, reference };
  }


  return {settings,frame};
}
