// Validate native curve-paint and projected-width input documents before
// handing them to the builder. Width evaluation belongs to the renderer.
export function patterns(pixel){
  const stride = 16, axisOffset = 8, sideOffset = 11;
  const finite = (value, lo, hi) => Number.isFinite(value) && lo <= value && value <= hi;
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  function check(ok, message) {
    if (!ok) throw new RangeError('Curve pattern: ' + message);
  }
  function paintColor(value, palette, roles) {
    if (typeof value === 'string' && !value.startsWith('#')) {
      const packed = pixel.roleColor(value, palette, roles);
      return [packed >> 16, packed >> 8 & 255, packed & 255];
    }
    if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value))
      return [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16));
    check(Array.isArray(value) && value.length === 3 &&
      Array.from(value).every(n => Number.isInteger(n) && finite(n, 0, 255)), 'dither colors need RGB bytes, hex, or palette roles');
    return value.slice();
  }

  function prepare(value, palette, roles) {
    if (value === undefined || value === false) return;
    check(record(value) && Object.keys(value).every(key => ['dash', 'grain', 'dither'].includes(key)),
      'expected dash, grain or dither settings');
    const program = {};
    for (const [kind, settings] of Object.entries(value)) {
      if (settings === false) continue;
      const extra = kind === 'dash' ? ['duty', 'phase', 'axis', 'offOpacity'] :
        kind === 'grain' ? ['strength', 'seed'] : ['colors', 'mix'];
      check(record(settings) && Object.keys(settings).every(key => ['anchor', 'spacing', ...extra].includes(key)),
        'invalid ' + kind + ' settings');
      const { anchor = 'arc', spacing = anchor === 'screen' ? 1 : anchor === 'chart' ? .05 : .12 } = settings;
      check(['arc', 'chart', 'screen'].includes(anchor), 'anchor must be arc, chart or screen');
      const pair = typeof spacing === 'number' ? [spacing, spacing] : spacing;
      check(Array.isArray(pair) && pair.length === 2 && Array.from(pair).every(n => finite(n, 1e-5, 1e5)) &&
        (kind !== 'dash' && anchor !== 'arc' || typeof spacing === 'number'), 'invalid ' + kind + ' spacing');
      if (kind === 'dash') {
        const { duty = .5, phase = 0, axis = 'u', offOpacity = 0 } = settings;
        check(finite(duty, 0, 1) && finite(phase, -1e5, 1e5) && finite(offOpacity, 0, 1) &&
          (axis === 'u' || axis === 'v' && anchor !== 'arc'), 'invalid dash duty, phase, axis or opacity');
        if (duty < 1 && offOpacity < 1) program.dash = { anchor, spacing, duty, phase, axis, offOpacity };
      } else if (kind === 'grain') {
        const { seed = 0, strength = .25 } = settings;
        check(Number.isSafeInteger(seed) && finite(strength, 0, 1), 'invalid grain seed or strength');
        if (strength) program.grain = { anchor, spacing: pair.slice(), seed, strength };
      } else {
        const { colors, mix: amount = .5 } = settings;
        check(Array.isArray(colors) && colors.length === 2 && finite(amount, 0, 1), 'dither needs two colors and a mix from 0 to 1');
        const swatches = Array.from(colors, color => paintColor(color, palette, roles));
        program.dither = { anchor, spacing: pair.slice(), colors: swatches.map(color => color.map(n => n / 255)), amount, swatches };
      }
    }
    const channels = Object.values(program);
    if (!channels.length) return;
    program.chart = channels.some(layer => layer.anchor === 'chart');
    program.surface = channels.some(layer => layer.anchor !== 'screen');
    return program;
  }


  return {prepare,stride,axisOffset,sideOffset};
}
export function widths(selectors){
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const finite = (value, lo, hi) => Number.isFinite(value) && lo <= value && value <= hi;

  function policy(value = { mode: 'physical' }) {
    if (!record(value) || !['physical', 'minimum', 'fade'].includes(value.mode))
      throw new TypeError('Curve width mode must be physical, minimum, or fade');
    const { mode, pixels, maxScale = Infinity, range } = value;
    const keys = mode === 'minimum' ? ['mode', 'pixels', 'maxScale'] :
      mode === 'fade' ? ['mode', 'range'] : ['mode'];
    if (Object.keys(value).some(key => !keys.includes(key))) throw new TypeError('Unexpected curve width policy field');
    if (mode === 'physical') return null;
    if (mode === 'minimum') {
      if (!finite(pixels, .01, 32) || (value.maxScale !== undefined && !finite(maxScale, 1, 1e6)))
        throw new RangeError('Minimum curve width needs pixels in [.01, 32] and an optional finite maxScale of at least 1');
      return;
    }
    if (!Array.isArray(range) || range.length !== 2 || !finite(range[0], 0, 32) ||
        !finite(range[1], 0, 32) || range[0] >= range[1])
      throw new RangeError('Curve width fade needs an increasing art-pixel range within [0, 32]');

    return;
  }

  function prepare(value) {
    if (value === undefined || value === false) return null;
    if (!record(value) || Object.keys(value).some(key => !['default', 'rules'].includes(key)))
      throw new TypeError('Curve width needs default and rules settings or false');
    policy(value.default); const { rules = [] } = value;
    if (!Array.isArray(rules) || rules.length > 64) throw new TypeError('Curve width accepts up to 64 rules');
    Array.from(rules, rule => {
      if (!record(rule) || !Object.hasOwn(rule, 'policy') || Object.keys(rule).some(key => !['select', 'policy'].includes(key)))
        throw new TypeError('Curve width rules need select and policy');
      const select = selectors.prepare(rule.select);
      if ('medium' in select || 'mediumKind' in select)
        throw new TypeError('Curve width selectors must identify scene geometry');
      return { select, policy: policy(rule.policy) };
    });

  }
  return {prepare};
}
