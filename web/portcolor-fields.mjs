// Studio palette field validation, callbacks, frame cache and raster buffers.
export function fields(I,spaces,curves) {
  const packed=new WeakMap();
  function nearest(rgb,swatches){
    if(!packed.has(swatches))packed.set(swatches,swatches.flat());
    return I.nearest(...rgb,packed.get(swatches),swatches.length);
  }
  const fraction=n=>Number.isFinite(n)&&I.unit(n);
  const coord=I.sat,wrap=I.turn;
  const record=value=>value&&Object.getPrototypeOf(value)===Object.prototype;
  function hsv(hue,saturation,value,out) {
    const rgb=I.hsv(+hue,+saturation,+value);
    for(let i=0;i<3;i++)out[i]=rgb[i];
    return out;
  }

  function swatch(value) {
    if (typeof value === 'string' && /^#[\da-f]{6}$/i.test(value)) {
      const packed = parseInt(value.slice(1), 16);
      return I.unpack(packed);
    }
    return value;
  }

  function vector(values, length) {
    return Array.isArray(values) && values.length === length && Array.from(values).every(Number.isFinite);
  }
  const pair = values => vector(values, 2);
  const rgbaBytes = palette => palette.map(color => color.map(value => I.byte(value)));
  function rasterSize(w, h) {
    if (!Number.isSafeInteger(w) || !Number.isSafeInteger(h) || Math.min(w, h) < 1 || w * h > 2 ** 20)
      throw new RangeError('Palette field raster needs positive integer dimensions and at most 1,048,576 pixels');
  }
  function checkCoordinates(u, v) {
    if (!Number.isFinite(u) || !Number.isFinite(v)) throw new TypeError('Palette field coordinates must be finite');
  }
  function hueBrightness(definition, resolveColor = swatch, reference) {
    if (!record(definition) || Object.keys(definition).some(key => !['palette', 'hue', 'brightness', 'saturation'].includes(key)))
      throw new TypeError('A hue–brightness field needs a palette and optional hue, brightness and saturation');
    const { palette, hue = [0, 1], brightness = [0, 1], saturation = 1 } = definition;
    if (!pair(hue) || hue[1] <= hue[0] || hue[1] - hue[0] > 1 + 1e-12 ||
        !pair(brightness) || !brightness.every(fraction) || brightness[0] > brightness[1] || !fraction(saturation))
      throw new RangeError('Use an increasing hue range up to one turn, ordered brightness in [0, 1], and saturation in [0, 1]');
    const startHue = wrap(hue[0]), hueSpan = coord(I.span(...hue)), [dark, light] = brightness;
    return field(palette, resolveColor, match => (u, v, axes) =>
      match(I.scale(coord(u),startHue,hueSpan), saturation, I.blend(dark,light,coord(v)), axes), false, reference);
  }

  function polar(definition, resolveColor = swatch, reference) {
    if (!record(definition) || Object.keys(definition).some(key =>
      !['palette', 'radial', 'range', 'rotation', 'brightness', 'saturation'].includes(key)))
      throw new TypeError('A polar field needs a palette and optional radial, range, rotation, brightness or saturation');
    const { palette, radial = 'brightness', range = [0, 1], rotation = 0, brightness, saturation } = definition;
    if (!['brightness', 'saturation'].includes(radial) || !pair(range) || !range.every(fraction) || !Number.isFinite(rotation))
      throw new RangeError('Use a brightness or saturation radius, radial endpoints in [0, 1], and a finite rotation in turns');
    const byBrightness = radial === 'brightness', supplied = byBrightness ? saturation : brightness;
    const fixed = supplied === undefined ? 1 : supplied;
    if ((byBrightness ? brightness : saturation) !== undefined || !fraction(fixed))
      throw new RangeError('Set only the fixed axis in [0, 1]. Use range to control the radial axis');
    const startHue = wrap(rotation), [inner, outer] = range;
    return field(palette, resolveColor, match => (u, v, axes) => {
      const point=I.disk(u,v,startHue,inner,outer);
      if(!point.length)return -1;
      const [hue,value]=point;
      return byBrightness ? match(hue, fixed, value, axes) : match(hue, value, fixed, axes);
    }, true, reference);
  }

  function readSwatches(palette, resolveColor) {
    if (!Array.isArray(palette) || !palette.length || palette.length > 48)
      throw new RangeError('A palette field needs 1–48 palette swatches');
    return Object.freeze(Array.from(palette, value => {
      if (value === undefined) throw new TypeError('Invalid palette field swatch');
      const rgb = resolveColor(value);
      if (!Array.isArray(rgb) || rgb.length !== 3 || !Array.from(rgb).every(fraction))
        throw new TypeError('Palette fields require hex colors or normalized RGB swatches');
      return Object.freeze(rgb.slice());
    }));
  }

  function field(palette, resolveColor, sampler, disk = false, reference) {
    const swatches = readSwatches(palette, resolveColor);
    const rgb = [0, 0, 0];
    const pick = sampler((hue, saturation, value, axes) =>
      nearest(hsv(axes?.hue ?? hue,axes?.saturation ?? saturation,axes?.brightness ?? value,rgb),reference ?? swatches));
    function index(u, v) {
      checkCoordinates(u, v);
      return pick(u, v);
    }
    function sample(u, v, out = [0, 0, 0], axes) {
      checkCoordinates(u,v);
      const slot = pick(u,v,axes);
      if (slot < 0) return null;
      const swatch = swatches[slot];
      for (let k = 0; k < 3; k++) out[k] = swatch[k];
      return out;
    }
    function raster(w, h) {
      rasterSize(w, h);
      const count = w * h, rgb = new Uint8Array(count * 3);
      const indices = disk ? new Int16Array(count) : new Uint8Array(count);
      const alpha = disk ? new Uint8Array(count) : undefined;
      const bytes = rgbaBytes(swatches);
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
        const p = y * w + x;
        const slot=indices[p]=pick(...I.coords(x,y,w,h,disk));
        if (slot < 0) continue;
        rgb.set(bytes[slot], p * 3);
        if (alpha) alpha[p] = 255;
      }
      return { w, h, rgb, indices, palette: swatches, ...(alpha && { alpha }) };
    }
    return Object.freeze({ palette: swatches, index, sample, raster });
  }

  const dot=(a,b)=>I.dot(...a,...b);
  const diagnosticRamp=['#162135','#334f77','#597fa6','#65b4b4','#a3d5ae','#f1dc8e','#f59b65','#ed6258'];
  function coverage(definition, resolveColor = swatch, reference) {
    if (!record(definition) || Object.keys(definition).some(key =>
      !['palette','space','slice','view','displayRange','ramp','edge'].includes(key)))
      throw new TypeError('A coverage field needs a palette and optional space, slice, view, display range, ramp or edge');
    const { palette, space = 'rgb', view = 'nearest', edge: lead } = definition;
    if (!['rgb','oklab'].includes(space) || !['nearest','error','boundary'].includes(view))
      throw new RangeError('Coverage fields use rgb or oklab and a nearest, error or boundary view');
    const displayRange = definition.displayRange ?? (view === 'boundary' ? [0,.09] : [0,.25]);
    if (!pair(displayRange) || displayRange[0] < 0 || displayRange[1] <= displayRange[0])
      throw new RangeError('Coverage display range must be finite, nonnegative and increasing');
    if (lead !== undefined && (!record(lead) || Object.keys(lead).some(key => !['width','color'].includes(key)) ||
        !Number.isFinite(lead.width) || lead.width <= 0 || lead.color === undefined))
      throw new TypeError('Coverage edge requires a positive width and a color');
    const edge = view === 'nearest' ? lead : undefined;
    const slice = definition.slice ?? (space === 'rgb'
      ? { origin:[0,0,.5], along:[1,0,0], across:[0,1,0] }
      : { origin:[.62,-.24,-.24], along:[0,.48,0], across:[0,0,.48] });
    if (!record(slice) || Object.keys(slice).some(key => !['origin','along','across'].includes(key)) ||
        ![slice.origin,slice.along,slice.across].every(row => vector(row,3) && row.every(n => Math.abs(n) <= 10)))
      throw new TypeError('Coverage slice needs bounded XYZ vectors for origin, along and across');
    const swatches = readSwatches(palette,resolveColor);
    const scale = space === 'rgb' ? I.basis_weights() : [1,1,1];
    const metric = rgb => rgb.map((n,i) => I.premul(n,scale[i]));
    const origin = metric(slice.origin), uAxis = metric(slice.along), vAxis = metric(slice.across);
    const uLength = I.magnitude(...uAxis), basisU = uAxis.map(n => I.fraction(n,0,uLength));
    const projection = dot(vAxis,basisU), vPerpendicular = vAxis.map((n,i) => I.span(I.premul(projection,basisU[i]),n));
    const vLength = I.magnitude(...vPerpendicular), basisV = vPerpendicular.map(n => I.fraction(n,0,vLength));
    if (!(uLength > 1e-10 && vLength > 1e-10))
      throw new RangeError('Coverage slice axes must span a plane');
    const sites = (view === 'nearest' && reference || swatches).map(value => space === 'oklab' ? spaces.toOKLab(value) : metric(value));
    // Each cell is the intersection of pairwise half-planes on this slice.
    const inverseNormals = sites.map(site => sites.map(other => {
      const delta=I.difference(...other,...site);
      return I.inverse_normal(...delta,dot(delta,basisU),dot(delta,basisV));
    }));
    let outputPalette = swatches, edgeSlot;
    if (edge) {
      const [color] = readSwatches([edge.color],resolveColor);
      edgeSlot = reference ? -1 : swatches.findIndex(row => row.every((n,i) => n === color[i]));
      if (edgeSlot < 0) {
        if (swatches.length === 48) throw new RangeError('Coverage edge and swatches must fit in 48 output colors');
        edgeSlot = swatches.length;
        outputPalette = Object.freeze([...swatches,color]);
      }
    } else if (view !== 'nearest') {
      outputPalette = readSwatches(definition.ramp ?? diagnosticRamp, definition.ramp === undefined ? swatch : resolveColor);
      if (outputPalette.length < 2) throw new RangeError('A diagnostic ramp needs at least two colors');
    }
    const bytes = rgbaBytes(outputPalette), count = sites.length;
    const squared = new Float64Array(count);
    const [r0,g0,b0] = origin, [ur,ug,ub] = uAxis, [vr,vg,vb] = vAxis;
    function evaluate(u, v, boundaryNeeded) {
      const x = coord(u), y = coord(v);
      const a = I.plane(r0,ur,vr,x,y), b = I.plane(g0,ug,vg,x,y), c = I.plane(b0,ub,vb,x,y);
      let index = 0, best = Infinity;
      for (let i = 0; i < count; i++) {
        const [r,g,h] = sites[i];
        squared[i] = I.squared(a,b,c,r,g,h);
        if (squared[i] < best) { best = squared[i]; index = i; }
      }
      let boundary = Infinity;
      if (boundaryNeeded) for (let i = 0; i < count; i++) {
        const inverse = inverseNormals[index][i];
        if (inverse) boundary = I.boundary(boundary,squared[i],best,inverse);
      }
      return { index, error:I.root(best), boundary };
    }
    const low = displayRange[0], span = I.span(low,displayRange[1]), bands = outputPalette.length-1;
    function outputSlot(row) {
      if (view === 'nearest') return edge && row.boundary <= edge.width ? edgeSlot : row.index;
      return I.diagnostic(row[view],low,span,bands);
    }
    function measure(u,v) {
      checkCoordinates(u,v);
      return evaluate(u,v,true);
    }
    function index(u,v) {
      checkCoordinates(u,v);
      return evaluate(u,v,false).index;
    }
    function sample(u,v,out=[0,0,0]) {
      checkCoordinates(u,v);
      const color = outputPalette[outputSlot(evaluate(u,v,edge || view === 'boundary'))];
      for (let k=0;k<3;k++) out[k] = color[k];
      return out;
    }
    function raster(w,h) {
      rasterSize(w,h);
      const rgb = new Uint8Array(w*h*3), indices = new Uint8Array(w*h);
      const errors = new Float32Array(w*h), boundaries = new Float32Array(w*h);
      for (let y=0;y<h;y++) for (let x=0;x<w;x++) {
        const p = y*w+x, row = evaluate(...I.coords(x,y,w,h,false),true);
        indices[p] = row.index;
        errors[p] = row.error;
        boundaries[p] = row.boundary;
        rgb.set(bytes[outputSlot(row)],p*3);
      }
      return {w,h,rgb,indices,errors,boundaries,palette:swatches,outputPalette};
    }
    return Object.freeze({palette:swatches,outputPalette,index,sample,measure,raster});
  }

  function chromaField(definition, resolveColor = swatch, reference) {
    if (!record(definition)) throw new TypeError('A chroma field needs complementary or desaturation controls');
    const {type, color, opposite, neutralLightness, route = 'neutral', shade = [.68,0],
      shadow = '#000000', steps, palette} = definition;
    const common = ['type','color','shade','shadow','steps','palette'];
    const controls = type === 'complementary' ? ['opposite','route','neutralLightness'] :
      type === 'desaturation' ? ['neutralLightness'] : null;
    if (!controls || Object.keys(definition).some(key=>!common.includes(key) && !controls.includes(key)))
      throw new TypeError('Unknown chroma field type or controls');
    if (!['neutral','increasing','decreasing'].includes(route) || !pair(shade) || !shade.every(fraction) ||
        (neutralLightness !== undefined && (route !== 'neutral' || !fraction(neutralLightness))))
      throw new RangeError('Use a neutral or directed hue route, with shade and neutral lightness in [0, 1]');
    if (steps !== undefined && (!pair(steps) || !steps.every(n=>Number.isInteger(n) && n>=2 && n<=48)))
      throw new RangeError('Chroma field steps need two integers from 2 to 48');

    const [start,shadowColor] = readSwatches([color,shadow],resolveColor);
    const a = spaces.toOKLab(start), darkness = spaces.toOKLab(shadowColor);
    let end;
    if (opposite !== undefined) [end] = readSwatches([opposite],resolveColor);
    else if (type === 'complementary') end = I.opposite(...a);
    const b = end ? spaces.toOKLab(end) : [neutralLightness ?? a[0],0,0];
    const middle = [neutralLightness ?? I.mix(a[0],b[0],.5),0,0];
    const path=I.route(a[1],a[2],b[1],b[2],route==='decreasing');
    const colors = palette === undefined ? undefined : readSwatches(palette,resolveColor);
    const match = reference ?? colors;
    const {blend:mix,band}=I;
    const [dim,bright] = shade;
    function paint(u,v) {
      checkCoordinates(u,v);
      let x = coord(u), y = coord(v);
      if (steps) { x = band(x,steps[0]); y = band(y,steps[1]); }
      const amount = mix(dim,bright,y);
      if (amount === 1) return shadowColor;
      if (amount === 0) {
        if (x === 0) return start;
        if (x === 1 && end) return end;
      }
      let value;
      if (route !== 'neutral') {
        value=I.chroma(a[0],b[0],...path,x);
      } else {
        value=[0,0,0];
        let from = a, to = b, t = x;
        if (type === 'complementary') {
          if (x <= .5) { to = middle; t = I.premul(x,2); }
          else { from = middle; t = I.scale(x,-1,2); }
        }
        for (let i=0;i<3;i++) value[i] = mix(from[i],to[i],t);
      }
      for (let i=0;i<3;i++) value[i] = mix(value[i],darkness[i],amount);
      return spaces.fromOKLab(value);
    }
    function sample(u,v,out=[0,0,0]) {
      const raw = paint(u,v), rgb = colors ? colors[nearest(raw,match)] : raw;
      for (let i=0;i<3;i++) out[i] = rgb[i];
      return out;
    }
    function raster(w,h) {
      rasterSize(w,h);
      const rgb = new Uint8Array(w*h*3), indices = colors && new Uint8Array(w*h);
      for (let y=0;y<h;y++) for (let x=0;x<w;x++) {
        const p = y*w+x, raw = paint(...I.coords(x,y,w,h,false));
        const slot = colors && (indices[p] = nearest(raw,match)), color = colors ? colors[slot] : raw;
        for (let c=0;c<3;c++) rgb[p*3+c] = I.byte(color[c]);
      }
      return {w,h,rgb,...(colors && {indices,palette:colors})};
    }
    return Object.freeze({type,outputPalette:colors,sample,raster,
      ...(colors && {index:(u,v)=>nearest(paint(u,v),match)})});
  }

  function rampRaster(sample, outputPalette, w, h) {
    rasterSize(w,h);
    const rgb = new Uint8Array(w*h*3), row = new Uint8Array(w*3), color = [0,0,0];
    for (let x=0;x<w;x++) {
      sample(I.pixel(x,w),color);
      for (let i=0;i<3;i++) row[x*3+i] = I.byte(color[i]);
    }
    for (let y=0;y<h;y++) rgb.set(row,y*row.length);
    return {w,h,rgb,outputPalette};
  }

  function grayscale(definition, resolveColor, reference) {
    const { palette, metric = 'nearest', range = [0,1] } = definition;
    if (Object.keys(definition).some(key => !['type','palette','metric','range'].includes(key)) ||
        !['nearest','lightness'].includes(metric) || !pair(range) || !range.every(fraction) || range[0] > range[1])
      throw new RangeError('Grayscale ramps need a palette, nearest or lightness metric and ordered gray endpoints in [0, 1]');
    const outputPalette = readSwatches(palette,resolveColor);
    const match = reference ?? outputPalette;
    const lightness = match.map(color=>spaces.toOKLab(color)[0]);
    const outputLightness = match === outputPalette ? lightness : outputPalette.map(color=>spaces.toOKLab(color)[0]);
    const [low,high] = range, span = I.span(low,high), gray = [0,0,0];
    function setTarget(t) {
      if (!Number.isFinite(t)) throw new TypeError('Palette ramp coordinate must be finite');
      gray.fill(I.scale(coord(t),low,span));
    }
    function pick(targetLightness) {
      if (metric === 'nearest') return nearest(gray,match);
      targetLightness ??= spaces.toOKLab(gray)[0];
      let index = 0, best = Infinity;
      for (let i=0;i<lightness.length;i++) {
        const error = I.distance(lightness[i],targetLightness);
        if (error < best) { index = i; best = error; }
      }
      return index;
    }
    function index(t) {
      setTarget(t);
      return pick();
    }
    function sample(t,out=[0,0,0]) {
      const color = outputPalette[index(t)];
      for (let i=0;i<3;i++) out[i] = color[i];
      return out;
    }
    function measure(t) {
      setTarget(t);
      const targetLightness = spaces.toOKLab(gray)[0];
      const slot = pick(targetLightness), color = outputPalette[slot];
      const error = metric === 'nearest' ? I.gray_error(gray[0],...color) :
        I.distance(lightness[slot],targetLightness);
      return {index:slot,color,gray:gray[0],targetLightness,swatchLightness:outputLightness[slot],error};
    }
    function report(width=192) {
      if (!Number.isSafeInteger(width) || width < 1 || width > 4096)
        throw new RangeError('A grayscale report needs a width from 1 to 4096 pixels');
      const swatches = outputPalette.map((rgb,index)=>({index,rgb,lightness:outputLightness[index],pixels:0}));
      const bands = [];
      for (let pixel=0;pixel<width;pixel++) {
        const slot = index(I.pixel(pixel,width));
        swatches[slot].pixels++;
        const band = bands.at(-1);
        if (band?.index === slot) band.endPixel = pixel+1;
        else bands.push({index:slot,startPixel:pixel,endPixel:pixel+1});
      }
      return {type:'grayscale',metric,range:[low,high],width,swatches,bands};
    }
    return Object.freeze({type:'grayscale',metric,range:Object.freeze(range.slice()),outputPalette,index,sample,measure,report,
      raster:(w,h)=>rampRaster(sample,outputPalette,w,h)});
  }

  function ramp(definition, resolveColor = swatch, reference, layout) {
    if (!record(definition)) throw new TypeError('A palette ramp needs a spectrum, primary or grayscale definition');
    const { type, steps, palette } = definition;
    if (type === 'grayscale') return grayscale(definition,resolveColor,reference);
    const fields = type === 'spectrum' ? ['hue','saturation','brightness'] :
      type === 'primary' ? ['accent','accentAt','shadow','highlight'] : null;
    if (!fields || Object.keys(definition).some(key => !['type','steps','palette',...fields].includes(key)))
      throw new TypeError('Unknown palette ramp type or controls');
    if (steps !== undefined && (!Number.isSafeInteger(steps) || steps < 2 || steps > 48))
      throw new RangeError('Palette ramp steps must be an integer from 2 to 48');

    let paint, fullTurn = false, accentStop;
    if (type === 'spectrum') {
      const { hue = [0, 1], saturation = 1, brightness = 1 } = definition;
      if (!pair(hue) || Math.abs(hue[1]-hue[0]) > 1 + 1e-12 || !fraction(saturation) || !fraction(brightness))
        throw new RangeError('Spectrum ramps need a hue span of at most one turn and saturation and brightness in [0, 1]');
      const start = wrap(hue[0]), span = I.bound(I.span(...hue),-1,1);
      fullTurn = Math.abs(span) >= 1 - 1e-12;
      paint = (t,out) => hsv(I.scale(t,start,span),saturation,brightness,out);
    } else {
      const { accent, accentAt = .5, shadow = '#000000', highlight = '#ffffff' } = definition;
      if (!Number.isFinite(accentAt) || accentAt <= 0 || accentAt >= 1)
        throw new RangeError('Primary accent position must be between 0 and 1');
      accentStop = accentAt;
      const stops = readSwatches([shadow,accent,highlight],resolveColor);
      const lab = stops.map(spaces.toOKLab), value = [0,0,0];
      paint = (t,out) => {
        let paint;
        if (t === 0) paint = stops[0];
        else if (t === accentAt) paint = stops[1];
        else if (t === 1) paint = stops[2];
        else {
          const low = t < accentAt ? 0 : 1;
          const u = low ? I.fraction(t,accentAt,I.span(accentAt,1)) : I.fraction(t,0,accentAt);
          for (let i=0;i<3;i++) value[i] = I.blend(lab[low][i],lab[low+1][i],u);
          paint = spaces.fromOKLab(value);
        }
        for (let i=0;i<3;i++) out[i] = paint[i];
        return out;
      };
    }

    const swatches = palette === undefined ? undefined : readSwatches(palette,resolveColor);
    const match = reference ?? swatches;
    const scratch = [0,0,0];
    const accentPosition = layout?.accentAt ?? accentStop;
    const accentStep = steps >= 3 && accentPosition !== undefined
      ? I.step_index(accentPosition,steps,true) : -1;
    const closedHue = layout?.hue ? Math.abs(layout.hue[1]-layout.hue[0]) >= 1-1e-12 : fullTurn;
    const stepColors = steps && Object.freeze(Array.from({length:steps},(_,i) => {
      const t = i === accentStep ? accentStop : I.fraction(i,0,closedHue ? steps : steps-1);
      const rgb = paint(t,[0,0,0]);
      return swatches ? swatches[nearest(rgb,match)] : Object.freeze(rgb);
    }));
    const outputPalette = stepColors || swatches;
    function sample(t, out=[0,0,0]) {
      if (!Number.isFinite(t)) throw new TypeError('Palette ramp coordinate must be finite');
      const u = coord(t);
      if (!outputPalette) return paint(u,out);
      const color = stepColors ? stepColors[I.step_index(u,steps,false)] :
        swatches[nearest(paint(u,scratch),match)];
      for (let i=0;i<3;i++) out[i] = color[i];
      return out;
    }
    return Object.freeze({type,outputPalette,sample,raster:(w,h)=>rampRaster(sample,outputPalette,w,h)});
  }

  const controls = {
    hueBrightness:['palette','hue','brightness','saturation'],
    polar:['palette','rotation','range','brightness','saturation'],
    coverage:['palette','ramp','displayRange'],
    chromaField:['palette','color','shadow','opposite','shade','neutralLightness'],
    spectrum:['palette','hue','saturation','brightness'],
    primary:['palette','shadow','accent','highlight','accentAt'],
    grayscale:['palette','range'],
    bands:['palette']
  };
  const colorLists = ['palette','ramp'];
  const colors = ['shadow','accent','highlight','color','opposite'];
  const mix = (a,b,t) => a === b ? a : I.mix(a,b,t);

  function animate(compile, names) {
    return (definition, resolveColor = swatch) => {
      if (!record(definition) || definition.animation === undefined) return compile(definition, resolveColor);
      const { animation, ...source } = definition;
      if (!record(animation) || Object.keys(animation).some(key=>!['keys','playback','interpolation','protect'].includes(key)))
        throw new TypeError('Palette field animation needs keys and optional playback, interpolation and protect');
      const { keys, playback = 'clamp', interpolation = 'smooth', protect = [] } = animation;
      if (!Array.isArray(keys) || keys.length < 2 || keys.length > 128 ||
          !['clamp','loop','pingpong'].includes(playback) || !curves.modes.includes(interpolation) ||
          !Array.isArray(protect))
        throw new RangeError('Invalid palette field animation settings');
      const base = structuredClone(source), kind = names ?? base.type;
      const allowed = Object.hasOwn(controls,kind) ? controls[kind] : [];
      compile(base,resolveColor);
      const frames = Array.from(keys, (key,i) => {
        if (!record(key) || !Number.isFinite(key.time) || key.time > 1e9 ||
            (i ? !(key.time > keys[i-1].time) : key.time !== 0))
          throw new RangeError('Palette field animation keys must increase from time zero');
        const { time:at, ...values } = key;
        if (Object.keys(values).some(name=>!allowed.includes(name) || base[name] === undefined))
          throw new TypeError('Palette field keys must animate controls supplied in the base definition');
        return { at, values };
      });
      const changed = [...new Set(frames.flatMap(key=>Object.keys(key.values)))];
      const locks = new Set();
      for (const value of protect) {
        // Numeric protection addresses positions. Strings can also address a named stop.
        const palette = Array.isArray(base.palette) ? base.palette : [];
        const slots = typeof value === 'string' ? palette.flatMap((color,i)=>value === color ? [i] : []) :
          Number.isSafeInteger(value) && value >= 0 && value < palette.length ? [value] : [];
        const stop = typeof value === 'string' && colors.includes(value) && base[value] !== undefined;
        if (!slots.length && !stop) throw new RangeError('Unknown protected palette slot or stop ' + value);
        for (const slot of slots) locks.add(slot);
        if (stop) locks.add(value);
      }
      const original = changed.includes('palette') ? readSwatches(base.palette,resolveColor) : undefined;
      const rgbValues = new WeakSet();
      const rgb = (a,b,t) => {
        const result = a.map((n,i)=>mix(n,b[i],t));
        rgbValues.add(result);
        return result;
      };
      function valuesAt(key) {
        return changed.map(name=>{
          const value = Object.hasOwn(key.values,name) ? key.values[name] : base[name];
          if (colorLists.includes(name)) {
            const rows = readSwatches(value,resolveColor);
            if (rows.length !== base[name].length) throw new RangeError('Animated palette lists must keep their slot count');
            return rows.map((row,i)=>name === 'palette' && locks.has(i) ? original[i] : row);
          }
          if (colors.includes(name)) return readSwatches([locks.has(name) ? base[name] : value],resolveColor)[0];
          const compatible = Array.isArray(base[name]) ? vector(value,base[name].length) : Number.isFinite(value);
          if (!compatible) throw new TypeError('Invalid animated palette control ' + name);
          return Array.isArray(value) ? value.slice() : value;
        });
      }
      function build(a,b,t) {
        const config = { ...base };
        changed.forEach((name,i)=>{
          const x = a[i], y = b[i];
          config[name] = colorLists.includes(name) ? x.map((row,j)=>rgb(row,y[j],t)) :
            colors.includes(name) ? rgb(x,y,t) :
            Array.isArray(x) ? x.map((n,j)=>mix(n,y[j],t)) : mix(x,y,t);
        });
        return compile(config, value=>rgbValues.has(value) ? value : resolveColor(value), original, base);
      }
      const rows = frames.map(key=>{
        const values = valuesAt(key);
        return { at:key.at, values, field:build(values,values,0) };
      });
      const last = rows.at(-1), duration = last.at;
      const first = rows[0], match = (a,b)=>I.distance(a,b)<1e-9;
      if (playback === 'loop' && !first.values.every((value,i)=>{
        const end = last.values[i], name = changed[i];
        if (name === 'hue') {
          const turns = I.turns(value[0],end[0]);
          return value.every((n,j)=>match(I.scale(turns,n,1),end[j]));
        }
        if (name === 'rotation') return match(I.span(value,end),I.turns(value,end));
        return JSON.stringify(value) === JSON.stringify(end);
      })) throw new RangeError('Palette field loop endpoints must match or differ by whole hue turns');

      let previousTime, previousFrame;
      function frame(seconds = 0) {
        if (!Number.isFinite(seconds)) throw new TypeError('Palette field time must be finite');
        if (seconds === previousTime) return previousFrame;
        const time=I.playback(seconds,duration,playback);
        const hi = curves.segmentIndex(rows,time), b = rows[hi];
        let result = b.field;
        if (hi && time !== b.at) {
          const a = rows[hi-1], amount = curves.weight(interpolation,I.fraction(time,a.at,I.span(a.at,b.at)));
          result = amount === 0 ? a.field : build(a.values,b.values,amount);
        }
        previousTime = seconds;
        return previousFrame = result;
      }
      return Object.freeze({ ...first.field, duration, frame,
        ...(first.field.raster && { raster:(w,h,time)=>frame(time).raster(w,h) }) });
    };
  }

  return {coverage:animate(coverage,'coverage'),chromaField:animate(chromaField,'chromaField'),
    hueBrightness:animate(hueBrightness,'hueBrightness'),polar:animate(polar,'polar'),ramp:animate(ramp),animate};
}
