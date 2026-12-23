import {point,xyz,axes,rows} from './geometry-values.mjs';

export function textMethods(I,source,flatten,known=new WeakSet(),createFont=source.font){
  // Fonts from the bundled TrueType, bitmap and kit providers share a private
  // WeakSet. Probe it once per font without requesting any glyphs.
  const outlines=new WeakMap();
  function isFont(f){
    if(known.has(f))return true;
    try{source.layout('',f,{lineHeight:1});}
    catch{return false;}
    known.add(f);
    return true;
  }
  const check = (ok, message) => {
    if (!ok) throw new RangeError('Typography: ' + message);
  };
  const number = (n, lo = -1e9, hi = 1e9) => Number.isFinite(n) && I.within(n,lo,hi);
  const vector = (v, n) =>
    (Array.isArray(v) || ArrayBuffer.isView(v)) && v.length === n && Array.from(v).every(x => number(x));
  const freeze = a => {
    if (a && typeof a === 'object' && !Object.isFrozen(a)) {
      Object.values(a).forEach(freeze);
      Object.freeze(a);
    }
    return a;
  };
  function outline(f, ch, { tolerance = I.divide(+f.unitsPerEm,512) } = {}) {
    check(isFont(f), 'expected a typography font');
    if (!outlines.has(f)) outlines.set(f, new Map());
    const cache = outlines.get(f),
      g = f.glyph(ch),
      key = ch + '/' + tolerance;
    if (!cache.has(key)) {
      if (cache.size >= 4096) cache.clear();
      cache.set(key, freeze(flatten(g.commands, tolerance)));
    }
    return cache.get(key);
  }
  function layout(text, f, { size = 1, tracking = 0, lineHeight, align = 'left', kerning = true } = {}) {
    check(
      isFont(f) && typeof text === 'string' && [...text].length <= 4096,
      'expected a font and at most 4096 characters'
    );
    check(
      number(size, 1e-5, 1e5) &&
        number(tracking) &&
        ['left', 'center', 'right'].includes(align) &&
        typeof kerning === 'boolean',
      'invalid layout settings'
    );
    const scale = I.textScale(size,f.unitsPerEm),
      leading = lineHeight ?? I.leading(f.ascender,f.descender,f.lineGap,scale);
    check(number(leading, 1e-5, 1e6), 'invalid line height');
    const glyphs = [],
      lines = [];
    let x = 0,
      line = 0,
      previous = null,
      index = 0;
    const finish = () => {
      const {x:width,y:shift,z:baseline}=I.lineMetrics(x,previous===null?0:tracking,['left','center','right'].indexOf(align),line,leading);
      for(const g of glyphs)if(g.line===line)g.x=I.add(g.x,shift);
      lines.push({width,baseline});
    };
    for (const char of text.replace(/\r\n?/g, '\n')) {
      if (char === '\n') {
        finish();
        x = 0;
        line++;
        previous = null;
        continue;
      }
      const g = f.glyph(char === '\t' ? ' ' : char),
        advance = I.advance(g.advance,scale,char==='\t');
      if (previous !== null && kerning) x=I.add(x,I.product(f.kerning(previous,char),scale));
      glyphs.push({ index: index++, char, glyph: g, x, y: I.product(-line,leading), advance, scale, line });
      x=I.cursor(x,advance,tracking);
      previous = char;
    }
    finish();
    return Object.freeze({
      font: f,
      text,
      size,
      glyphs: freeze(glyphs),
      lines: freeze(lines),
      width: lines.reduce((a,l)=>I.maximum(a,l.width),0),
      height: I.height(f.ascender,f.descender,scale,line,leading)
    });
  }
  const identity = [1, 0, 0, 0, 1, 0, 0, 0, 1];
  function pose(run, time = 0, options = {}) {
    check(isFont(run?.font) && number(time), 'expected a layout and finite time');
    const {
      path,
      offset = 0,
      fit = false,
      wrap = false,
      position = [0, 0, 0],
      rotation: angles = [0, 0, 0],
      scale = 1,
      transform,
      writeOn,
      scramble
    } = options;
    check(
      vector(position, 3) &&
        vector(angles, 3) &&
        number(offset) &&
        number(scale, 1e-6, 1e6) &&
        typeof fit === 'boolean' &&
        typeof wrap === 'boolean' &&
        (transform === undefined || typeof transform === 'function'),
      'invalid glyph transform'
    );
    if (path) check(number(path.length, 1e-8) && typeof path.frame === 'function', 'expected a transported curve path');
    const timing = o => {
      check(
        o && number(o.start ?? 0) && number(o.duration ?? 1, 1e-6, 1e6) && number(o.stagger ?? 0, 0, 1e6),
        'invalid animation timing'
      );
    };
    if (writeOn) timing(writeOn);
    if (scramble) {
      timing(scramble);
      check(
        number(scramble.rate ?? 16, 1e-5, 1e6) &&
          Number.isSafeInteger(scramble.seed ?? 1) &&
          typeof (scramble.chars ?? 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789') === 'string' &&
          [...(scramble.chars ?? 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')].length > 0,
        'invalid scrambling'
      );
    }
    const global = I.rotation(point(angles)),
      factor = path && fit ? I.fit(path.length,run.width) : 1,
      anchor = path && fit && run.glyphs.length ? run.glyphs.reduce((a,g)=>I.minimum(a,g.x),run.glyphs[0].x) : 0;
    return run.glyphs.map(g => {
      let char = g.char;
      if (scramble && char.trim()) {
        const chars=[...(scramble.chars??'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')];
        const index=I.scrambleIndex(g.index,time,scramble.start??0,scramble.stagger??0,scramble.duration??1,
          scramble.rate??16,scramble.seed??1,chars.length);
        if(index>=0)char=chars[index];
      }
      const progress=writeOn?I.progress(g.index,run.glyphs.length,!!writeOn.reverse,time,writeOn.start??0,
        writeOn.stagger??0,writeOn.duration??1):1;
      const custom = transform?.(g, time) ?? {},
        delta = custom.position ?? [0, 0, 0],
        turn = custom.rotation ?? [0, 0, 0],
        s = custom.scale ?? 1,
        opacity = custom.opacity ?? 1;
      check(
        vector(delta, 3) &&
          vector(turn, 3) &&
          (number(s, 0, 1e6) || (vector(s, 3) && s.every(v => v >= 0))) &&
          number(opacity, 0, 1),
        'invalid per-glyph transform'
      );
      let p = [I.product(g.x,factor), I.product(g.y,factor), 0],
        basis = identity,
        distance = I.travel(offset,g.x,anchor,g.advance,factor),
        visible = true;
      if (path) {
        const d = wrap ? I.wrap(distance,path.length) : distance;
        visible = wrap || I.within(d,0,path.length);
        const f = path.frame(d);
        check(vector(f.p, 3) && vector(f.T, 3) && vector(f.N, 3) && vector(f.B, 3), 'invalid path frame');
        basis = [f.T[0], f.N[0], f.B[0], f.T[1], f.N[1], f.B[1], f.T[2], f.N[2], f.B[2]];
        p = f.p.map((v, i) => I.onPath(v,f.T[i],g.advance,factor,f.N[i],g.y));
      }
      const matrixBasis=axes(basis),displacement=xyz(I.shift(matrixBasis,point(delta)));
      p=p.map((v,i)=>I.add(v,displacement[i]));
      p=xyz(I.position(global,point(p),point(position),scale));
      const scales=typeof s==='number'?[s,s,s]:s;
      const matrix=rows(I.glyphAxes(global,matrixBasis,point(turn),point(scales),scale,factor));
      return {
        index: g.index,
        char,
        glyph: run.font.glyph(char),
        position: p,
        matrix,
        progress,
        opacity: visible ? opacity : 0,
        scale: g.scale,
        pathDistance: path ? distance : null
      };
    });
  }
  function bitmapFont(glyphs, { width = 6, height = 8, baseline = 7, name = 'Bitmap' } = {}) {
    check(
      Number.isSafeInteger(width) &&
        width > 0 &&
        width <= 256 &&
        Number.isSafeInteger(height) &&
        height > 0 &&
        height <= 256 &&
        number(baseline, 0, height) &&
        glyphs instanceof Map,
      'invalid bitmap font'
    );
    const traced = new Map();
    return createFont({
      name,
      unitsPerEm: height,
      ascender: baseline,
      descender: I.delta(baseline,height),
      glyphs: ch => {
        if (traced.has(ch)) return traced.get(ch);
        const bits = glyphs.get(ch);
        if (!bits) return null;
        check(bits.length === I.product(width,height), 'invalid bitmap glyph');
        const edges = new Map(),
          key = (x, y) => x + ',' + y;
        const edge = (a, b) => {
          const reverse = key(...b) + '/' + key(...a);
          if (edges.has(reverse)) edges.delete(reverse);
          else edges.set(key(...a) + '/' + key(...b), [a, b]);
        };
        for (let y = 0; y < height; y++)
          for (let x = 0; x < width; x++)
            if (bits[y * width + x]) {
              const cell=I.bitmapCell(x,y,baseline);
              const a=[x,cell.y],b=[cell.x,cell.y],c=[cell.x,cell.z],d=[x,cell.z];
              edge(a, b);
              edge(b, c);
              edge(c, d);
              edge(d, a);
            }
        const starts = new Map();
        for (const [id, [a, b]] of edges) {
          const k = key(...a);
          if (!starts.has(k)) starts.set(k, []);
          starts.get(k).push([id, b]);
        }
        const cs = [];
        while (edges.size) {
          const [id, [a, b]] = edges.entries().next().value;
          edges.delete(id);
          cs.push(['M', ...a], ['L', ...b]);
          let p = b,
            guard = 0;
          while (key(...p) !== key(...a)) {
            check(++guard <= I.product(I.product(width,height),4), 'invalid bitmap boundary');
            const next = starts.get(key(...p))?.find(([i]) => edges.has(i));
            check(next, 'unclosed bitmap boundary');
            edges.delete(next[0]);
            p = next[1];
            cs.push(['L', ...p]);
          }
          cs.push(['Z']);
        }
        const g = { advance: width, commands: cs };
        traced.set(ch, g);
        return g;
      }
    });
  }
  function raster(f, ch, { pixelsPerEm = 32, padding = 1, samples = 1, color = 0xffffff } = {}) {
    check(
      isFont(f) &&
        number(pixelsPerEm, 1, 2048) &&
        Number.isSafeInteger(padding) &&
        padding >= 0 &&
        padding <= 32 &&
        [1, 2, 4].includes(samples) &&
        Number.isSafeInteger(color) &&
        color >= 0 &&
        color <= 0xffffff,
      'invalid glyph raster options'
    );
    const loops = outline(f, ch, { tolerance: I.divide(f.unitsPerEm,I.product(pixelsPerEm,8)) }),
      points = loops.flat(),
      k = I.divide(pixelsPerEm,f.unitsPerEm);
    const lo = [Infinity, Infinity],
      hi = [-Infinity, -Infinity];
    for (const p of points)
      for (let axis = 0; axis < 2; axis++) {
        lo[axis] = I.minimum(lo[axis],p[axis]);
        hi[axis] = I.maximum(hi[axis],p[axis]);
      }
    const low = points.length ? lo.map(v => I.rasterLow(v,k)) : [0, 0],
      high = points.length ? hi.map(v => I.rasterHigh(v,k)) : [1, 1];
    const width = I.rasterSize(high[0],low[0],padding),
      height = I.rasterSize(high[1],low[1],padding);
    check(I.rasterBudget(width,height,samples,points.length), 'glyph raster budget exceeded');
    const rgba = new Uint8Array(I.product(I.product(width,height),4)),
      hits = new Uint8Array(I.product(width,height));
    // Scan once per subpixel row, rather than testing every pixel against every edge.
    for (let y = 0; y < height; y++)
      for (let sy = 0; sy < samples; sy++) {
        const py = I.scanY(high[1],y,padding,sy,samples,k),
          crossings = [];
        for (const l of loops)
          for (let i = 0, j = l.length - 1; i < l.length; j = i++) {
            const a = l[i],
              b = l[j];
            if (a[1] > py !== b[1] > py)
              crossings.push(I.crossing(...a,...b,py,k,low[0],padding,samples));
          }
        crossings.sort((a, b) => a - b);
        for (let i = 0; i + 1 < crossings.length; i += 2) {
          const {x:start,y:end}=I.span(crossings[i],crossings[i+1],width,samples);
          for (let x = start; x < end; x++) hits[y * width + Math.floor(x / samples)]++;
        }
      }
    const bytes=xyz(I.rgbBytes(color));
    for (let i = 0; i < hits.length; i++)
      if (hits[i])
        rgba.set([...bytes,I.alpha(hits[i],samples)], i * 4);
    return {
      width,
      height,
      rgba,
      bounds: [...low.map(v=>I.divide(I.delta(v,padding),k)),...high.map(v=>I.divide(I.add(v,padding),k))],
      pixelsPerEm
    };
  }
  return {layout,pose,outline,raster,bitmapFont};
}
