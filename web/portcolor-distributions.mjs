// Raster formats and sparse/dense frequency storage follow palette-extract.js.
function extraction(P){
  const channel=P.component;
  const hex = color => '#' + color.toString(16).padStart(6, '0');

  function alphaStats(mode, total) {
    let transparent = 0, partial = 0, included = 0;
    return {
      add(alpha, max, count = 1) {
        if (alpha === 0) transparent += count;
        else if (alpha < max) partial += count;
        const keep = P.include_sample(mode,alpha,max);
        if (keep) included += count;
        return keep;
      },
      report() { return { mode, transparent, partial, opaque: total-transparent-partial, included, excluded: total-included }; }
    };
  }

  function histogram() {
    let sparse = new Map(), dense, size = 0;
    return {
      add(color, occurrences = 1) {
        if (dense) {
          if (dense[color] === 0) size++;
          dense[color] += occurrences;
          return;
        }
        const count = sparse.get(color) ?? 0;
        sparse.set(color,count+occurrences);
        if (!count) size++;
        // Keep small palettes cheap and avoid an unbounded object per color in photographs.
        if (size === 65536 && !count) {
          dense = new Uint32Array(2 ** 24);
          for (const [key, count] of sparse) dense[key] = count;
          sparse = null;
        }
      },
      finish() {
        const counts = dense ? color => dense[color] : color => sparse.get(color);
        if (!dense) return { colors: Uint32Array.from(sparse.keys()), counts };
        const colors = new Uint32Array(size);
        let at = 0;
        for (let color=0; color<dense.length; color++) if (dense[color]) colors[at++] = color;
        return { colors, counts };
      }
    };
  }

  function summarize(colors, counts, start, end) {
    const moments=[[],[],[]];
    for(let i=start;i<end;i+=1024){
      const chunk=Array.from(colors.subarray(i,Math.min(i+1024,end)));
      const frequencies=chunk.map(color=>counts(color));
      for(let axis=0;axis<3;axis++)moments[axis]=P.moments(chunk,frequencies,axis,moments[axis]);
    }
    const [pixels,color,axis,score]=P.summary(moments[0][0],...moments.map(m=>m[1]),...moments.map(m=>m[2]));
    return {start,end,pixels,color,axis,score};
  }

  function split(colors, counts, box) {
    const { start, end, axis, pixels } = box, bands = new Uint32Array(256);
    for (let i=start; i<end; i++) bands[channel(colors[i],axis)] += counts(colors[i]);
    // Cut between channel values so one source color always stays in one group.
    const cut=P.median(Array.from(bands),pixels);
    let boundary = start;
    for (let i=start; i<end; i++) if (channel(colors[i],axis) <= cut) {
      const color = colors[boundary];
      colors[boundary++] = colors[i];
      colors[i] = color;
    }
    return [summarize(colors,counts,start,boundary), summarize(colors,counts,boundary,end)];
  }

  function reduce(colors, counts, size) {
    const groups = [summarize(colors,counts,0,colors.length)];
    while (groups.length < size) {
      let next = -1, score = -Infinity;
      for (let i=0; i<groups.length; i++) {
        const group = groups[i];
        if (group.end-group.start > 1 && group.score > score) {
          next = i;
          score = group.score;
        }
      }
      const [a,b] = split(colors,counts,groups[next]);
      groups[next] = a;
      groups.push(b);
    }
    return groups;
  }

  function rasterColors(image, alpha) {
    if (!['visible','opaque','all'].includes(alpha))
      throw new RangeError('Reference alpha mode must be visible, opaque or all');
    const { w: width = image?.width, h: height = image?.height, bitDepth, indexed, rgb } = image ?? {};
    const data = image?.data ?? image?.rgba ?? rgb, separateAlpha = data === rgb ? image?.alpha : undefined;
    const total = width*height;
    if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) || width < 1 || height < 1 || total > 2 ** 24)
      throw new RangeError('Reference raster needs positive dimensions and up to 16,777,216 pixels');
    const transparency = alphaStats(alpha,total), dimensions = { width, height, ...(bitDepth !== undefined && { bitDepth }) };
    if (indexed) {
      const {table, counts, transparency: opacity} = indexed;
      if (!(table instanceof Uint8Array) || !(counts instanceof Uint32Array) ||
          counts.length < 1 || counts.length > 256 || table.length !== counts.length*3 ||
          (opacity !== undefined && (!(opacity instanceof Uint8Array) || opacity.length > counts.length)) ||
          counts.reduce((sum,count)=>sum+count,0) !== total)
        throw new TypeError('Indexed reference needs RGB bytes, optional alpha bytes and a count per source slot');
      const swatches = Array.from(counts,(pixels,index)=>{
        const a = opacity?.[index] ?? 255, offset = index*3;
        const included = transparency.add(a,255,pixels);
        return { index, color:hex(P.quantize(table[offset],table[offset+1],table[offset+2],255)),
          alpha:a, pixels, includedPixels:included ? pixels : 0 };
      });
      return {dimensions, alpha:transparency.report(), swatches};
    }

    const depth = data instanceof Uint16Array ? 65535 :
      data instanceof Uint8Array || data instanceof Uint8ClampedArray ? 255 : 0;
    const max = image.max ?? depth, stride = data?.length / total;
    if (!depth || !Number.isInteger(max) || max < 1 || max > depth || (stride !== 3 && stride !== 4))
      throw new TypeError('Reference raster needs RGB or RGBA integer samples and a valid sample maximum');
    if (separateAlpha !== undefined &&
        (!(separateAlpha instanceof Uint8Array || separateAlpha instanceof Uint8ClampedArray ||
          separateAlpha instanceof Uint16Array) || separateAlpha.length !== total || stride !== 3))
      throw new TypeError('Reference alpha needs one integer sample per RGB pixel');
    const hist = histogram();
    for (let i=0; i<data.length; i+=stride) {
      const r = data[i], g = data[i+1], b = data[i+2],
        a = stride === 4 ? data[i+3] : separateAlpha?.[i/3] ?? max;
      if (r > max || g > max || b > max || a > max) throw new RangeError('Reference sample exceeds its maximum');
      if (transparency.add(a,max)) hist.add(P.quantize(r,g,b,max));
    }
    return {dimensions, alpha:transparency.report(), ...hist.finish()};
  }

  function colorHistogram(image, { alpha='visible' } = {}) {
    const source = rasterColors(image,alpha);
    if (!source.swatches) return source;
    const hist = histogram();
    for (const {color,includedPixels} of source.swatches) if (includedPixels)
      hist.add(parseInt(color.slice(1),16),includedPixels);
    return {dimensions:source.dimensions,alpha:source.alpha,...hist.finish()};
  }

  function extract(image, { size = 32, alpha = 'visible' } = {}) {
    if (!Number.isSafeInteger(size) || size < 1 || size > 256)
      throw new RangeError('Reference palette size must be an integer from 1 to 256');
    const input = rasterColors(image,alpha);
    function report(source, requestedSize, sourceSwatches, method, swatches) {
      return { ...input.dimensions, source, alpha:input.alpha, requestedSize, sourceSwatches,
        reduced: method === 'weighted-median-cut', method, palette: swatches.map(row=>row.color), swatches };
    }
    if (input.swatches) return report('indexed',null,input.swatches.length,'indexed',input.swatches);
    const { colors, counts } = input, reduced = colors.length > size;
    const rows = reduced ? reduce(colors,counts,size) : Array.from(colors,color=>({ color, pixels:counts(color) }));
    rows.sort((a,b)=>b.pixels-a.pixels || a.color-b.color);
    return report('rgb',size,colors.length,reduced ? 'weighted-median-cut' : 'exact',
      rows.map(({color,pixels},index)=>({ index, color:hex(color), pixels })));
  }

  return Object.freeze({ extract, colorHistogram });
}

export function distributions(I,P,spaces){
  const rasters=extraction(P);
  const families = [
    ['red','#e45d62'],['orange','#e68c52'],['yellow','#e5c663'],['lime','#a6c459'],
    ['green','#63b875'],['mint','#56bf9f'],['cyan','#58bfc8'],['azure','#629bd7'],
    ['blue','#697bd5'],['violet','#9a77d3'],['magenta','#c974c5'],['rose','#d7739c'],
    ['neutral','#9ba2aa']
  ];
  const roles = ['shadows','midtones','highlights','accents'];
  const metrics = Object.freeze({brightness:'oklab-lightness',hue:'hsv-hue-families',saturation:'hsv-saturation'});
  const unit = n=>Number.isFinite(n) && n>=0 && n<=1;
  const fraction=P.share;
  const swatch = packed=>'#'+packed.toString(16).padStart(6,'0');

  function settings(value = {}) {
    if (!value || Object.getPrototypeOf(value)!==Object.prototype || Object.keys(value).some(key=>
      !['bins','alpha','shadow','highlight','neutralSaturation','neutralChroma','accentSaturation','accentChroma'].includes(key)))
      throw new TypeError('Palette distributions need histogram and colour classification settings');
    const { bins=12,alpha='visible',shadow=.40,highlight=.75,neutralSaturation=.10,neutralChroma=.02,
      accentSaturation=.65,accentChroma=.10 } = value;
    if (!Number.isSafeInteger(bins) || bins<2 || bins>32 || !['visible','opaque','all'].includes(alpha) ||
        ![shadow,highlight,neutralSaturation,neutralChroma,accentSaturation,accentChroma].every(unit) || shadow>=highlight)
      throw new RangeError('Use 2–32 bins, an alpha mode, and valid distribution thresholds with shadow below highlight');
    return {bins,alpha,shadow,highlight,neutralSaturation,neutralChroma,accentSaturation,accentChroma};
  }

  function inspect(image, config) {
    const { colors,counts,dimensions,alpha } = rasters.colorHistogram(image,{alpha:config.alpha});
    const brightness = new Uint32Array(config.bins), saturation = new Uint32Array(config.bins);
    const hue = new Uint32Array(families.length);
    const toneSwatches = new Uint32Array(roles.length);
    const groups = roles.map(()=>families.map(()=>({pixels:0,peak:0,color:0})));
    const push = (role,family,color,pixels)=>{
      const row = groups[role][family];
      toneSwatches[role]++;
      row.pixels += pixels;
      if (pixels>row.peak || pixels===row.peak && color<row.color) {
        row.peak = pixels;
        row.color = color;
      }
    };
    const {bins:count,shadow,highlight,neutralSaturation,neutralChroma,accentSaturation,accentChroma}=config;
    for(const color of colors){
      const pixels=counts(color),rgb=I.unpack(color);
      const [light,sat,family,tone,accent]=P.classify(rgb,...spaces.toOKLab(rgb),count,shadow,highlight,
        neutralSaturation,neutralChroma,accentSaturation,accentChroma);
      brightness[light]+=pixels;
      saturation[sat]+=pixels;
      hue[family]+=pixels;
      push(tone,family,color,pixels);
      if(accent)push(3,family,color,pixels);
    }
    const bins = histogram=>Array.from(histogram,(pixels,i)=>({
      range:[fraction(i,config.bins),fraction(i+1,config.bins)],pixels,share:fraction(pixels,alpha.included)
    }));
    const tones = Object.fromEntries(groups.map((rows,i)=>{
      const pixels=rows.reduce((sum,row)=>sum+row.pixels,0);
      const present=rows.flatMap((row,k)=>row.pixels ? [{
        family:families[k][0],swatch:swatch(row.color),pixels:row.pixels,share:fraction(row.pixels,pixels)
      }] : []).sort((a,b)=>b.pixels-a.pixels);
      return [roles[i],{pixels,share:fraction(pixels,alpha.included),swatches:toneSwatches[i],families:present}];
    }));
    return { ...dimensions, alpha, sourceSwatches:colors.length, brightness:bins(brightness),saturation:bins(saturation),
      hue:Array.from(hue,(pixels,i)=>({family:families[i][0],swatch:families[i][1],pixels,share:fraction(pixels,alpha.included)})),
      tones };
  }

  function analyze(image, options) {
    const config=settings(options);
    return { settings:config,metrics,...inspect(image,config) };
  }

  function compare(reference, studio, options) {
    const config=settings(options), source=inspect(reference,config), result=inspect(studio,config);
    const delta=key=>source[key].map(({share,range,family},i)=>({
      ...(range ? {range:range.slice()} : {family}),referenceShare:share,studioShare:result[key][i].share,
      change:I.span(share,result[key][i].share)
    }));
    return { settings:config,metrics,reference:source,studio:result,
      differences:{brightness:delta('brightness'),hue:delta('hue'),saturation:delta('saturation'),
        tones:Object.fromEntries(roles.map(role=>[role,I.span(source.tones[role].share,result.tones[role].share)]))} };
  }
  return {extract:rasters.extract,distributions:analyze,compareDistributions:compare};
}
