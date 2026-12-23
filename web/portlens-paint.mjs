import {numberValue} from './numeric-values.mjs';

export function pigments(I,load){
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const check = (v, m) => {
    if (!v) throw new TypeError('Paint: ' + m);
  };
  const record = v =>
    v && typeof v === 'object' && !Array.isArray(v) && [Object.prototype, null].includes(Object.getPrototypeOf(v));
  const arrayLike = v => Array.isArray(v) || (ArrayBuffer.isView(v) && typeof v.length === 'number');
  const fields = (v, keys) => record(v) && Object.keys(v).every(k => keys.includes(k));
  const finite=Number.isFinite;
  const id = v =>
    typeof v === 'string' && v.length > 0 && v.length <= 128 && !['__proto__', 'prototype', 'constructor'].includes(v);
  const N=36;
  function display(R) {
    const C=load('KIT.procedural.materials.perceptual');
    const raw=I.display(R),rgb=C.gamut(C.lab(raw));
    return {rgb,hex:C.toHex(rgb),gamutMapped:I.error(raw,rgb)>1e-5};
  }
  const fits = new Map(),
    paints = new WeakSet(),
    gradients = new WeakSet();
  function fit(rgb) {
    const key = rgb.join(',');
    if (fits.has(key)) return fits.get(key);
    const result=I.fit(rgb);
    if (fits.size >= 256) fits.delete(fits.keys().next().value);
    fits.set(key, result);
    return result;
  }
  function values(value, wavelengths, label, limit = Infinity) {
    const source = typeof value === 'number' ? Array(wavelengths?.length ?? N).fill(value) : value;
    check(
      arrayLike(source) &&
        source.length === (wavelengths?.length ?? N) &&
        Array.from(source).every(v => finite(v) && v >= 0 && v <= limit),
      'invalid ' + label + ' spectrum'
    );
    if (!wavelengths) return Array.from(source);
    return I.resample(source,wavelengths);
  }
  function result(absorption, scattering, { name = 'Mixture', source = 'spectral', requestedRGB } = {}) {
    check(
      absorption.every(
        (v, i) => finite(v) && v >= 0 && finite(scattering[i]) && scattering[i] >= 0 && v + scattering[i] > 0
      ),
      'mixture coefficients must be finite and have positive extinction'
    );
    const R = I.reflect(absorption,scattering),
      color = display(R);
    const diagnostics = {
      source,
      observer: 'analytic-cie1931/white-balanced-6504K',
      gamutMapped: color.gamutMapped,
      ...(requestedRGB && {
        requestedRGB: requestedRGB.slice(),
        maxRGBError: I.error(color.rgb,requestedRGB)
      })
    };
    const api = freeze({
      name,
      rgb: color.rgb,
      hex: color.hex,
      reflectance: R,
      absorption: absorption.slice(),
      scattering: scattering.slice(),
      diagnostics,
      snapshot: () => ({ name, absorption: absorption.slice(), scattering: scattering.slice() })
    });
    paints.add(api);
    return api;
  }
  const definitions = {
    white: { name: 'Titanium-style white', reflectance: 0.96, scattering: 4 },
    black: { name: 'Carbon-style black', reflectance: 0.004, scattering: 0.08 },
    blue: { name: 'Blue', color: '#2d55a6' },
    yellow: { name: 'Lemon yellow', color: '#f2d02e' },
    red: { name: 'Warm red', color: '#ce4935' },
    magenta: { name: 'Magenta', color: '#ae3c86' },
    cyan: { name: 'Cyan', color: '#218d9e' },
    green: { name: 'Green', color: '#34845a' },
    ochre: { name: 'Ochre', color: '#bc8b3f' }
  };
  function swatch(input) {
    if (paints.has(input)) return input;
    if (typeof input === 'string' || typeof input === 'number' || arrayLike(input))
      input = { color: ArrayBuffer.isView(input) ? Array.from(input) : input };
    check(
      fields(input, ['name', 'preset', 'color', 'reflectance', 'absorption', 'scattering', 'wavelengths', 'strength']),
      'invalid swatch definition'
    );
    if (input.preset !== undefined) {
      check(id(input.preset) && Object.hasOwn(definitions, input.preset), 'unknown preset');
      const { preset, ...rest } = input;
      input = { ...definitions[preset], ...rest };
    }
    const { name = 'Paint', strength = 1, wavelengths } = input;
    check(id(name) && finite(strength) && strength > 0 && strength <= 1e6, 'invalid paint name or strength');
    if (wavelengths)
      check(
        arrayLike(wavelengths) &&
          wavelengths.length >= 2 &&
          wavelengths.length <= 512 &&
          Array.from(wavelengths).every((v, i) => finite(v) && (!i || v > wavelengths[i - 1])) &&
          wavelengths[0] <= 380 &&
          wavelengths.at(-1) >= 730,
        'wavelengths must increase and cover 380–730 nm'
      );
    const sources = ['color', 'reflectance', 'absorption'].filter(k => Object.hasOwn(input, k));
    check(sources.length === 1, 'a swatch needs exactly one color, reflectance or absorption source');
    const S = I.scale(values(input.scattering ?? 1, wavelengths, 'scattering'),strength).map(numberValue);
    let A, requestedRGB, source;
    if (sources[0] === 'absorption') {
      A = I.scale(values(input.absorption, wavelengths, 'absorption'),strength).map(numberValue);
      source = 'spectral-coefficients';
    } else {
      let R;
      if (sources[0] === 'color') {
        check(!wavelengths, 'RGB estimates use the native wavelength grid');
        requestedRGB = load('KIT.procedural.materials.perceptual.parse')(ArrayBuffer.isView(input.color) ? Array.from(input.color) : input.color);
        check(
          Array.from(requestedRGB).every(v => finite(v) && v >= 0 && v <= 1),
          'invalid RGB color'
        );
        R = fit(requestedRGB);
        source = 'estimated-rgb';
      } else {
        R = values(input.reflectance, wavelengths, 'reflectance', 1);
        source = 'spectral-reflectance';
      }
      A = I.absorption(R,S).map(numberValue);
    }
    check(
      A.every((v, i) => finite(v) && finite(S[i]) && v + S[i] > 0),
      'each wavelength needs positive finite absorption or scattering'
    );
    return result(A, S, { name, source, requestedRGB });
  }
  const preset = (name, options = {}) => {
    check(fields(options, ['name', 'strength', 'scattering']), 'invalid preset options');
    return swatch({ preset: name, ...options });
  };
  function normalized(weights) {
    check(
      arrayLike(weights) && weights.length >= 1 && weights.length <= 64 && weights.every(v => finite(v) && v >= 0),
      'weights must be finite and nonnegative'
    );
    const max = Math.max(...weights);
    check(max > 0, 'a mixture needs positive total weight');
    return I.normalized(weights);
  }
  function mix(entries, options = {}) {
    check(
      Array.isArray(entries) && entries.length >= 1 && entries.length <= 64 && fields(options, ['name']),
      'mix needs 1–64 paints'
    );
    const components = entries.map(v =>
      fields(v, ['paint', 'weight']) && Object.hasOwn(v, 'paint')
        ? { paint: swatch(v.paint), weight: v.weight ?? 1 }
        : { paint: swatch(v), weight: 1 }
    );
    const weights = normalized(components.map(v => v.weight)),
      A=I.mix(components.map(v=>v.paint.absorption),weights).map(numberValue),
      S=I.mix(components.map(v=>v.paint.scattering),weights).map(numberValue);
    check(options.name === undefined || id(options.name), 'invalid mixture name');
    return result(A, S, { name: options.name ?? 'Mixture', source: 'mixture' });
  }
  function amount(v) {
    check(finite(v) && v >= 0 && v <= 1, 'tint/shade amount must be 0–1');
    return v;
  }
  const tint = (paint, t, white = preset('white')) =>
    mix([
      { paint, weight: I.remainder(amount(t)) },
      { paint: white, weight: t }
    ]);
  const shade = (paint, t, black = preset('black')) =>
    mix([
      { paint, weight: I.remainder(amount(t)) },
      { paint: black, weight: t }
    ]);
  function book(input) {
    check(
      record(input) &&
        Object.keys(input).length >= 1 &&
        Object.keys(input).length <= 256 &&
        Object.keys(input).every(id),
      'book needs 1–256 named swatches'
    );
    const ready = new Map(),
      pending = new Set();
    const resolve = v => (typeof v === 'string' && Object.hasOwn(input, v) ? get(v) : swatch(v));
    function get(name) {
      check(id(name) && Object.hasOwn(input, name), 'unknown book swatch: ' + name);
      if (ready.has(name)) return ready.get(name);
      check(!pending.has(name), 'cyclic swatch recipe: ' + name);
      pending.add(name);
      const def = input[name];
      let paint;
      if (fields(def, ['mix']) && Array.isArray(def.mix)) {
        check(def.mix.length >= 1 && def.mix.length <= 64, 'invalid named mixture');
        paint = mix(
          def.mix.map(v => {
            check(fields(v, ['paint', 'weight']) && Object.hasOwn(v, 'paint'), 'invalid recipe component');
            return { paint: resolve(v.paint), weight: v.weight ?? 1 };
          }),
          { name }
        );
      } else paint = resolve(def);
      pending.delete(name);
      ready.set(name, paint);
      return paint;
    }
    Object.keys(input).forEach(get);
    return freeze({
      names: Object.keys(input),
      get,
      mix: entries =>
        mix(
          entries.map(v =>
            fields(v, ['paint', 'weight']) && Object.hasOwn(v, 'paint')
              ? { paint: resolve(v.paint), weight: v.weight ?? 1 }
              : resolve(v)
          )
        ),
      snapshot: () => Object.fromEntries([...ready].map(([n, p]) => [n, p.snapshot()]))
    });
  }
  function gradient(definition) {
    if (gradients.has(definition)) return definition;
    const ColorCurves=load('ColorCurves');
    check(fields(definition, ['stops', 'interpolation', 'steps']), 'invalid paint gradient');
    const { stops, interpolation = 'linear', steps = 17 } = definition;
    check(
      Array.isArray(stops) &&
        stops.length >= 2 &&
        stops.length <= 64 &&
        ColorCurves.modes.includes(interpolation) &&
        Number.isSafeInteger(steps) &&
        steps >= 2 &&
        steps <= 4096,
      'invalid gradient settings'
    );
    const points = stops.map((v, i) => {
      check(
        fields(v, ['at', 'paint']) && finite(v.at) && v.at >= 0 && v.at <= 1 && (!i || v.at > stops[i - 1].at),
        'gradient stops must strictly increase'
      );
      return { at: v.at, paint: swatch(v.paint) };
    });
    check(points[0].at === 0 && points.at(-1).at === 1, 'gradient must cover 0–1');
    const sample = t => {
      check(finite(t), 'gradient coordinate must be finite');
      t = I.clamp(t);
      const high = ColorCurves.segmentIndex(points, t),
        b = points[high];
      if (!high || t === b.at) return b.paint;
      const a = points[high - 1],
        w = ColorCurves.weight(interpolation, I.position(t,a.at,b.at));
      return w === 0
        ? a.paint
        : w === 1
          ? b.paint
          : mix([
              { paint: a.paint, weight: I.remainder(w) },
              { paint: b.paint, weight: w }
            ]);
    };
    const previews = I.coordinates(steps).map(sample);
    const api = freeze({
      rgb: previews.map(p => p.rgb),
      hex: previews.map(p => p.hex),
      sample,
      snapshot: () => ({ steps, interpolation, stops: points.map(p => ({ at: p.at, paint: p.paint.snapshot() })) })
    });
    gradients.add(api);
    return api;
  }
  return {swatch,preset,mix,tint,shade,book,gradient};
}
