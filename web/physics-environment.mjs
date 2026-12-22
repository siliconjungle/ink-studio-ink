import {point as vec,xyz as arr,axes,rows} from './geometry-values.mjs';

export function environment(I,K) {
  const P=K.procedural,V=K.V;
  const wrap = (v, span) => ((v % span) + span) % span;
  const within = (v, a, b) => Number.isFinite(v) && v >= a && v <= b;
  const vector = p => Array.isArray(p) && p.length === 3 && p.every(Number.isFinite);
  const fogDefaults = { density: .038, height: 2.2, floor: 0, cling: .65, color: [.67, .74, .73] };
  const defaults = P.data.freeze({ hour: 12, rate: 0, latitude: 39, declination: 18, north: 0,
    fog: fogDefaults, autumn: 0, snow: 0, wind: [.18, .10] });

  function medium(options = {}) {
    const f = { ...fogDefaults, ...options };
    if (!within(f.density, 0, 2) || !within(f.height, .03, 128) || !within(f.floor, -256, 256) ||
        !within(f.cling, 0, 1) || !vector(f.color) || !f.color.every(v => within(v, 0, 1)))
      throw Error('Invalid height-fog medium');
    return { density: f.density, height: f.height, floor: f.floor, cling: f.cling, color: f.color.slice() };
  }

  function evaluate(options = {}, elapsed = 0) {
    const p = { ...defaults, ...options };
    if (!within(p.hour, 0, 24) || !within(p.rate, -24, 24) || !within(p.latitude, -90, 90) ||
        !within(p.declination, -90, 90) || !Number.isFinite(p.north) || !Number.isFinite(elapsed) ||
        !within(p.autumn, 0, 1) || !within(p.snow, 0, 1) || !Array.isArray(p.wind) ||
        p.wind.length !== 2 || !p.wind.every(v => within(v, -20, 20))) throw Error('Invalid environment clock or surface settings');
    const period = p.rate ? 24 / Math.abs(p.rate) : Infinity;
    const advance = (Number.isFinite(period) ? elapsed % period : elapsed) * p.rate;
    const hour=wrap(p.hour+advance,24);
    const q=I.light(hour,p.latitude,p.declination,wrap(p.north,360));
    return P.data.freeze({hour,sun:arr(q.sun),daylight:q.daylight,twilight:q.twilight,ambient:q.ambient,tint:arr(q.tint),
      fog: medium(p.fog), autumn: p.autumn, snow: p.snow, wind: p.wind.slice(),
      ...(p.coating===undefined?{}:{coating:coatingProfile(p.coating)}) });
  }

  function opticalDepth(from, to, options) {
    if (!vector(from) || !vector(to)) throw Error('Fog segment needs finite XYZ endpoints');
    return I.optical_depth(vec(from),vec(to),medium(options));
  }

  function deposition({ normal, load, exposure = 1, shelter = 0, texture = .5, slope = [.28, .88] }) {
    if (!vector(normal) || V.len(normal) < 1e-8 || ![load, exposure, shelter, texture].every(v => within(v, 0, 1)) ||
        !Array.isArray(slope) || slope.length !== 2 || !slope.every(v => within(v, -1, 1)) || slope[0] >= slope[1])
      throw Error('Deposition needs a surface normal and bounded coverage inputs');
    return I.deposition(vec(normal),load,exposure,shelter,texture,...slope);
  }

  const coatingDefaults = P.data.freeze({
    slope: [.28,.88], bias: 0, blend: [.12,.92], variation: .5, depth: 0,
    shadow: [.50,.60,.66], highlight: [.95,.96,.90],
    retention: { other:1, foliage:.84, wood:.80, roof:1, stone:1, soil:.94, metal:.58, plaster:.90 }
  });
  const compiledCoats = new WeakMap([[coatingDefaults,coatingDefaults]]);
  const orderedPair = (pair, min, max) => Array.isArray(pair) && pair.length === 2 &&
    within(pair[0],min,max) && within(pair[1],min,max) && pair[0] < pair[1];

  function coatingProfile(raw = coatingDefaults) {
    const compiled=compiledCoats.get(raw);
    if (compiled) return compiled;
    if (!raw || typeof raw !== 'object' || Array.isArray(raw) ||
        raw.retention !== undefined && (!raw.retention || typeof raw.retention !== 'object' || Array.isArray(raw.retention)))
      throw Error('Coating needs a profile and a material retention map');
    const p={...coatingDefaults,...raw,retention:{...coatingDefaults.retention,...raw.retention}};
    if (!orderedPair(p.slope,-1,1) || !orderedPair(p.blend,0,1) ||
        !within(p.bias,-.5,.5) || !within(p.variation,0,1) || !within(p.depth,0,16) ||
        ![p.shadow,p.highlight].every(color=>vector(color)&&Array.from(color).every(v=>within(v,0,1))) ||
        Object.keys(p.retention).length>64 ||
        !Object.entries(p.retention).every(([role,amount])=>/^[a-z][a-z0-9_-]{0,47}$/i.test(role)&&within(amount,0,1)))
      throw Error('Coating needs ordered slope and blend bounds, normalized colors, bounded depth and retention');
    const profile=P.data.freeze({slope:p.slope.slice(),blend:p.blend.slice(),bias:p.bias,variation:p.variation,
      depth:p.depth,shadow:p.shadow.slice(),highlight:p.highlight.slice(),retention:p.retention});
    compiledCoats.set(profile,profile);
    if (P.data.isImmutable(raw)) compiledCoats.set(raw,profile);
    return profile;
  }

  function coatingAmount({normal,load,texture=.5,exposure=1,material='other'}, raw) {
    if (!vector(normal) || !Array.from(normal).every(Number.isFinite) || V.len(normal)<1e-8 ||
        ![load,texture,exposure].every(v=>within(v,0,1)) || typeof material !== 'string')
      throw Error('Coating sample needs a normal and normalized load, texture and exposure');
    const p=coatingProfile(raw), keep=Object.hasOwn(p.retention,material)?p.retention[material]:p.retention.other;
    return I.coating(vec(normal),load,exposure,texture,keep,p.variation,...p.slope,p.bias);
  }

  function coatingColor(color, amount, raw) {
    if (!vector(color) || !Array.from(color).every(v=>within(v,0,1)) || !within(amount,0,1))
      throw Error('Coating color needs normalized RGB and amount');
    const p=coatingProfile(raw);
    return arr(I.tint(vec(color),amount,vec(p.shadow),vec(p.highlight),...p.blend));
  }

  function coatingThickness(amount, raw) {
    if (!within(amount,0,1)) throw Error('Coating thickness needs a normalized amount');
    const p = coatingProfile(raw);
    return I.thickness(p.depth,amount,...p.blend);
  }

  // Preserve the lower three-sigma bound of the substrate in the normal direction.
  function coatingShape({point,normal,covariance,amount}, raw) {
    if (!vector(point) || !vector(normal) || V.len(normal)<1e-8 ||
        (!Array.isArray(covariance) && !ArrayBuffer.isView(covariance)) || covariance.length!==9 ||
        !Array.from(covariance).every(Number.isFinite)) throw Error('Coating shape needs a point, normal and finite 3x3 covariance');
    const depth=coatingThickness(amount,raw);
    const q=I.shape(vec(point),vec(normal),axes(covariance),depth);
    return {depth,point:arr(q.p),covariance:rows(q.cov)};
  }

  function scatter(from, to, light, options) {
    if (!vector(from) || !vector(to) || !vector(light?.p) || !within(light.radius, .001, 1024) || !within(light.intensity, 0, 64))
      throw Error('Fog light needs finite endpoints, a position, radius and intensity');
    return I.scatter(vec(from),vec(to),vec(light.p),light.radius,light.intensity,medium(options));
  }

  const coating={profile:coatingProfile,amount:coatingAmount,color:coatingColor,
    thickness:coatingThickness,shape:coatingShape};
  return {evaluate,medium,opticalDepth,deposition,scatter,coating};
}
