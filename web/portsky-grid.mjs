export function installGrid({ink,provide}){
  const I=ink('portsky_grid');
  const modes=Object.freeze(['hex','triangle','diamond']);
  const plans = new WeakSet();
  function finite(v, lo, hi, name) {
    if (!Number.isFinite(v) || v < lo || v > hi) throw new RangeError('Render grid: invalid ' + name);
    return v;
  }
  function pair(v, name, lo, hi) {
    if (!Array.isArray(v) || v.length !== 2) throw new TypeError('Render grid: invalid ' + name);
    return Object.freeze(Array.from(v, n => finite(n, lo, hi, name)));
  }
  function prepare(definition) {
    if (definition === undefined || definition === false) return null;
    if (plans.has(definition)) return definition;
    if (typeof definition === 'string') definition = { mode: definition };
    if (
      !definition ||
      Object.getPrototypeOf(definition) !== Object.prototype ||
      Object.keys(definition).some(
        k => !['mode', 'size', 'origin', 'angle', 'aspect', 'gap', 'gapColor', 'maxPixels'].includes(k)
      )
    )
      throw new TypeError('Render grid: expected a mode or settings');
    const {
      mode = 'hex',
      size = 8,
      origin = [0, 0],
      angle = 0,
      aspect = 1,
      gap = 0,
      gapColor = [0, 0, 0],
      maxPixels = 8388608
    } = definition;
    if (!modes.includes(mode)) throw new TypeError('Render grid: unknown mode ' + mode);
    finite(size, 2, 2048, 'size');
    finite(angle, -Math.PI * 2, Math.PI * 2, 'angle');
    finite(aspect, 0.25, 4, 'aspect');
    finite(gap, 0, 0.5, 'gap');
    finite(maxPixels, 1, 67108864, 'maxPixels');
    if (!Number.isInteger(maxPixels)) throw new RangeError('Render grid: maxPixels must be an integer');
    if (
      !Array.isArray(gapColor) ||
      gapColor.length !== 3 ||
      Array.from(gapColor).some(v => !Number.isInteger(v) || v < 0 || v > 255)
    )
      throw new TypeError('Render grid: gapColor needs three RGB bytes');
    const plan = {
      mode,
      size,
      origin: pair(origin, 'origin', -32768, 32768),
      angle,
      aspect,
      gap,
      gapColor: Object.freeze(gapColor.slice()),
      maxPixels
    };
    // Derived values are not JSON settings. Plans round-trip between the CLI and a bundled host.
    const rotation=I.rotation(angle);
    Object.defineProperties(plan, {
      kind: { value: modes.indexOf(mode) },
      cos: { value: rotation.cos },
      sin: { value: rotation.sin }
    });
    Object.freeze(plan);
    plans.add(plan);
    return plan;
  }
  function dimensions(plan, w, h) {
    if (![w, h].every(v => Number.isInteger(v) && v > 0 && v <= 16384) || w * h > plan.maxPixels)
      throw new RangeError('Render grid: frame exceeds the pixel budget or dimension limit');
    return I.dimensions(w,h);
  }
  function present(p,{address,center,edge,vertices},query){
    return {id:p.mode+':'+address.join(':'),address,center,...(query&&{edge}),vertices};
  }
  function cellAt(definition, x, y) {
    const p = prepare(definition);
    if (!p) throw new TypeError('Render grid: cell queries need an enabled grid');
    finite(x, -1e7, 1e7, 'x');
    finite(y, -1e7, 1e7, 'y');
    return present(p,I.cell(p,x,y),true);
  }
  function cells(definition, bounds, { maxCells = 65536 } = {}) {
    const p = prepare(definition);
    if (!p) throw new TypeError('Render grid: cell enumeration needs an enabled grid');
    if (!Array.isArray(bounds) || bounds.length !== 4)
      throw new TypeError('Render grid: bounds are [x,y,width,height]');
    Array.from(bounds).forEach(v => finite(v, -1e7, 1e7, 'bounds'));
    const [x, y, w, h] = bounds;
    if (w <= 0 || h <= 0 || !Number.isInteger(maxCells) || maxCells < 1 || maxCells > 1000000)
      throw new RangeError('Render grid: invalid bounds or cell budget');
    const b=I.region(p,x,y,w,h);
    if(b.count>maxCells)
      throw new RangeError('Render grid: cell enumeration exceeds maxCells (including boundary candidates)');
    const result=[];
    for(let first=0;first<b.count;first+=1024)
      for(const cell of I.enumerate(p,b,first,Math.min(1024,b.count-first)))result.push(present(p,cell,false));
    return result;
  }
  function apply(frame, definition) {
    const p = prepare(definition);
    if (!p) return frame;
    const { w, h, rgb, alpha } = frame;
    dimensions(p, w, h);
    if (
      !(rgb instanceof Uint8Array || rgb instanceof Uint8ClampedArray) ||
      rgb.length !== w * h * 3 ||
      (alpha !== undefined &&
        (!(alpha instanceof Uint8Array || alpha instanceof Uint8ClampedArray) || alpha.length !== w * h))
    )
      throw new TypeError('Render grid: expected packed RGB bytes and optional alpha bytes');
    const out=new Uint8Array(rgb.length), al=alpha&&new Uint8Array(alpha.length);
    for(let first=0;first<w*h;first+=4096){
      const indices=I.sources(p,w,h,first,Math.min(4096,w*h-first));
      let dest=first;
      for(const source of indices){
        if(source<0)out.set(p.gapColor,dest*3);
        else for(let c=0;c<3;c++)out[dest*3+c]=rgb[source*3+c];
        if(al)al[dest]=source<0?255:alpha[source];
        dest++;
      }
    }
    return {...frame,rgb:out,...(al&&{alpha:al})};
  }
  for(const [name,fn] of Object.entries({prepare,dimensions,cellAt,cells,apply}))provide('RenderGrid.'+name,fn);
}
