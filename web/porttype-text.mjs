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
    // Providers can be stateful. Resolve glyphs and kerning in source order.
    const refs=[],metrics=[[]];
    let previous=null;
    for(const char of text.replace(/\r\n?/g,'\n')){
      if(char==='\n'){
        metrics.push([]);
        previous=null;
        continue;
      }
      const tab=char==='\t',glyph=f.glyph(tab?' ':char);
      const kern=previous!==null&&kerning?f.kerning(previous,char):0;
      metrics.at(-1).push({advance:glyph.advance,kern,tab});
      refs.push({char,glyph});
      previous=char;
    }
    const result=I.placeText(metrics,{scale,tracking,align:['left','center','right'].indexOf(align),
      leading,ascender:f.ascender,descender:f.descender});
    const glyphs=result.glyphs.map(({x,y,advance,line},index)=>({
      index,...refs[index],x,y,advance,scale,line
    }));
    return Object.freeze({font:f,text,size,glyphs:freeze(glyphs),lines:freeze(result.lines),
      width:result.width,height:result.height});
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
    const input=run.glyphs.map(({index,x,y,advance})=>({index,x,y,advance}));
    const stage=I.textStage(point(angles),point(position),scale,run.width,offset,path?.length??0,wrap,
      !!path&&fit,input.map(g=>g.x));
    const chars=scramble?[...(scramble.chars??'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')]:[];
    const plan=I.planGlyphs(input,stage,{
      time,start:writeOn?.start??0,stagger:writeOn?.stagger??0,duration:writeOn?.duration??1,
      reverse:!!writeOn?.reverse,enabled:!!writeOn
    },{
      start:scramble?.start??0,stagger:scramble?.stagger??0,duration:scramble?.duration??1,
      rate:scramble?.rate??16,seed:scramble?.seed??1,count:chars.length
    });
    const plain=!path&&!transform?I.plainFrames(stage,input):null;
    return run.glyphs.map((g,i)=>{
      const {substitute,progress,distance,sample,visible}=plan[i];
      const char=substitute>=0&&g.char.trim()?chars[substitute]:g.char;
      const frame=plain?plain[i]:customFrame(g,sample);
      return {index:g.index,char,glyph:run.font.glyph(char),position:xyz(frame.offset),matrix:rows(frame.axes),
        progress,opacity:visible?(frame.opacity??1):0,scale:g.scale,pathDistance:path?distance:null};
    });
    function customFrame(g,d){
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
      const factor=stage.factor;
      let p=[g.x,g.y,0],basis=identity;
      if(path){
        const f = path.frame(d);
        check(vector(f.p, 3) && vector(f.T, 3) && vector(f.N, 3) && vector(f.B, 3), 'invalid path frame');
        basis = [f.T[0], f.N[0], f.B[0], f.T[1], f.N[1], f.B[1], f.T[2], f.N[2], f.B[2]];
        p = f.p.map((v, i) => I.onPath(v,f.T[i],g.advance,factor,f.N[i],g.y));
      }
      const scales=typeof s==='number'?[s,s,s]:s;
      const frame=I.glyphFrame(stage,axes(basis),point(p),{delta:point(delta),turn:point(turn),scales:point(scales)});
      return {...frame,opacity};
    }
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
        const trace=I.traceBitmap(Array.from(bits,v=>+!!v),width,height,baseline);
        const cs=trace.map(({op,x,y})=>op===2?['Z']:[op===0?'M':'L',x,y]);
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
    const tolerance=I.divide(f.unitsPerEm,I.product(pixelsPerEm,8));
    const loops=outline(f,ch,{tolerance}).map(loop=>loop.map(([x,y])=>({x,y})));
    const spec=I.rasterSpec(loops,I.divide(pixelsPerEm,f.unitsPerEm),padding,samples);
    check(spec.valid,'glyph raster budget exceeded');
    const {width,height,bounds}=spec,rgba=new Uint8Array(width*height*4);
    const band=Math.max(1,Math.floor(32768/width));
    for(let start=0;start<height;start+=band){
      const data=I.rasterBand(loops,spec,start,Math.min(band,height-start),color);
      rgba.set(data,start*width*4);
    }
    return {width,height,rgba,bounds,pixelsPerEm};
  }
  return {layout,pose,outline,raster,bitmapFont};
}
