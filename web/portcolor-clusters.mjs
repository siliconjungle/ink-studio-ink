// Cluster contracts from color-clusters.js and cluster-coherence.js.
export function clusters(I,selectors) {
  function projector({view,tangent,ortho,clipNear=.4,clipFar=400},positions){
    return (i,w,h)=>{
      const [x,y,z]=positions(i);
      const point=I.project(Array.from({length:15},(_,j)=>+view[j]),+x,+y,+z,+w,+h,+tangent,!!ortho,+clipNear,+clipFar);
      return point.length?point:null;
    };
  }
  const within=(value,lo,hi)=>Number.isFinite(value)&&I.within(value,lo,hi);
  const keys = ['swatches', 'birthFrames', 'holdFrames', 'splitFrames', 'mergeFrames', 'overlap'];

  function coherence(rules = []) {
    if (!Array.isArray(rules) || rules.length > 32) throw new TypeError('Expected up to 32 cluster coherence rules');
    const colors = new Map();
    for (const rule of rules) {
      if (!rule || Object.getPrototypeOf(rule) !== Object.prototype || Object.keys(rule).some(key => !keys.includes(key)))
        throw new TypeError('Invalid cluster coherence rule');
      const { swatches, birthFrames = 1, holdFrames = 1, splitFrames = 2, mergeFrames = 2, overlap = .35 } = rule;
      if (!Array.isArray(swatches) || !swatches.length || swatches.length > 64 ||
          !Array.from(swatches).every(color => typeof color === 'string' && /^#[\da-f]{6}$/i.test(color)))
        throw new TypeError('Cluster coherence needs exact #rrggbb swatches');
      if (![birthFrames, splitFrames, mergeFrames].every(n => Number.isInteger(n) && within(n, 1, 60)) ||
          !Number.isInteger(holdFrames) || !within(holdFrames, 0, 60) || !within(overlap, .01, 1))
        throw new RangeError('Invalid cluster coherence frame counts or overlap');
      const policy = { birthFrames, holdFrames, splitFrames, mergeFrames, overlap };
      for (const hex of swatches) {
        const color = parseInt(hex.slice(1), 16);
        if (colors.has(color)) throw new TypeError('Duplicate cluster coherence swatch');
        colors.set(color, policy);
      }
    }
    return colors;
  }

  const directions = [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, -1], [-1, 1], [1, 1]];
  const record = value => value && typeof value === 'object' && !Array.isArray(value);
  function fields(value, keys, name) {
    if (!record(value) || Object.keys(value).some(key => !keys.includes(key))) throw new TypeError('Invalid ' + name);
    return value;
  }

  function prepare(definition) {
    if (definition === undefined || definition === false) return null;
    const { targets, maxMotion = 12 } = fields(definition, ['targets', 'maxMotion'], 'color cluster settings');
    if (!Array.isArray(targets) || targets.length < 1 || targets.length > 128)
      throw new RangeError('Color clusters need 1 to 128 target rules');
    if (!within(maxMotion,.01,256))
      throw new RangeError('Color cluster maxMotion must be in [.01, 256] art pixels');
    const rules = Array.from(targets, raw => {
      const { select, minPixels = 4, grain = {}, protect = {} } =
        fields(raw, ['select', 'minPixels', 'grain', 'protect', 'coherence'], 'color cluster target');
      if (!Number.isSafeInteger(minPixels) || minPixels < 1 || minPixels > 4096)
        throw new RangeError('Color cluster minPixels must be an integer from 1 to 4096');
      const { angle = 0, strength = 0 } = fields(grain, ['angle', 'strength'], 'color cluster grain');
      if (!Number.isFinite(angle) || !within(strength,0,1))
        throw new RangeError('Color cluster grain needs an angle in degrees and strength in [0, 1]');
      const { boundaries = true, details = true, swatches = [], targets = [] } =
        fields(protect, ['boundaries', 'details', 'swatches', 'targets'], 'color cluster protection');
      if (typeof boundaries !== 'boolean' || typeof details !== 'boolean' ||
          !Array.isArray(swatches) || swatches.length > 256 ||
          !Array.from(swatches).every(hex => typeof hex === 'string' && /^#[\da-f]{6}$/i.test(hex)) ||
          !Array.isArray(targets) || targets.length > 128)
        throw new TypeError('Color cluster protection needs boolean switches, #rrggbb swatches and target selectors');
      return { select: selectors.prepare(select), minPixels, boundaries, details, coherence: coherence(raw.coherence),
        swatches: new Set(swatches.map(hex => parseInt(hex.slice(1), 16))),
        targets: Array.from(targets, selectors.prepare),
        weights: directions.map(([x,y])=>I.grain(angle,strength,x,y))
      };
    });
    const coherent = rules.some(rule => rule.coherence.size);
    return { rules, ...(coherent && { coherent, maxMotion, key:JSON.stringify(definition) }) };
  }

  return {projector,prepare};
}
