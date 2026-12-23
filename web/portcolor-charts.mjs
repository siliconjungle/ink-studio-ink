// Studio chart contracts and indexed buffer layout.
export function charts(I,P,colors,freeze) {
  const types = ['swatches','brightness','saturation','closest-pairs','dither-pairs'];
  const integer = (n,min,max)=>Number.isSafeInteger(n) && n>=min && n<=max;
  const record = value=>value && Object.getPrototypeOf(value)===Object.prototype;
  const unit = n=>Number.isFinite(n) && n>=0 && n<=1;
  const hex = rgb=>'#'+I.pack(...rgb).toString(16).padStart(6,'0');

  function swatchRows(palette) {
    return Array.from(palette,(value,index)=>{
      const input = colors.parse(value);
      if (!Array.from(input).every(unit)) throw new TypeError('Palette swatches need finite normalized RGB');
      const rgb = input.map(n=>P.share(I.byte(n),255));
      const lab=colors.lab(rgb);
      return {index,rgb,lab,lightness:I.sat(lab[0]),saturation:P.saturation(rgb)};
    });
  }

  function swatchPairs(rows) {
    const pairs = [];
    for (let a=0;a<rows.length-1;a++) for (let b=a+1;b<rows.length;b++) {
      const x = rows[a].lab, y = rows[b].lab;
      pairs.push({indices:[a,b],distance:P.delta(x,y),
        lightnessDelta:I.distance(x[0],y[0])});
    }
    return pairs.sort((a,b)=>a.distance-b.distance || a.indices[0]-b.indices[0] || a.indices[1]-b.indices[1]);
  }

  function reviewPairs(definition) {
    if (!record(definition) || Object.keys(definition).some(key=>
      !['palette','maxDistance','maxLightnessDelta','sort','limit','columns'].includes(key)))
      throw new TypeError('Palette pair review needs a palette and review settings');
    const {palette, maxDistance=.035, maxLightnessDelta=.02, sort='distance', limit=12, columns=4} = definition;
    if (!Array.isArray(palette) || palette.length>256 || !unit(maxDistance) || !unit(maxLightnessDelta) ||
        !['distance','lightness'].includes(sort) || !integer(limit,1,256) || !integer(columns,1,16))
      throw new RangeError('Use up to 256 swatches, thresholds in [0, 1], a distance or lightness sort, and valid preview dimensions');

    const rows = swatchRows(palette), swatches = rows.map(row=>hex(row.rgb));
    const pairs = swatchPairs(rows).map((pair,i)=>{
      const [a,b] = pair.indices, duplicate = swatches[a] === swatches[b];
      return { ...pair, swatches:[swatches[a],swatches[b]], distanceRank:i+1,
        classification:duplicate ? 'duplicate' : pair.distance<=maxDistance ? 'close' : 'distinct',
        lowLightnessSeparation:pair.lightnessDelta<=maxLightnessDelta };
    });
    const lightnessOrder = pairs.slice().sort((a,b)=>a.lightnessDelta-b.lightnessDelta || a.distanceRank-b.distanceRank);
    lightnessOrder.forEach((pair,i)=>{pair.lightnessRank=i+1;});
    const ordered = sort === 'lightness' ? lightnessOrder : pairs;
    const groups = new Map();
    swatches.forEach((swatch,index)=>{
      if (!groups.has(swatch)) groups.set(swatch,[]);
      groups.get(swatch).push(index);
    });
    const duplicateGroups = Array.from(groups,([swatch,indices])=>({swatch,indices})).filter(row=>row.indices.length>1);
    const visible = ordered.slice(0,limit), cols = Math.min(columns,visible.length);
    const cells = visible.map(({indices,distanceRank,lightnessRank},i)=>({
      indices,distanceRank,lightnessRank,bounds:P.bounds(i,cols)
    }));
    const w = cols ? 3*cols-1 : 1, h = cols ? 2*Math.ceil(cells.length/cols)-1 : 1;
    const bytes = rows.map(row=>row.rgb.map(n=>I.byte(n)));
    function preview(scale=1) {
      if (!integer(scale,1,64) || w*h*scale*scale>2**22)
        throw new RangeError('Palette pair preview exceeds its scale or pixel budget');
      const width=w*scale,height=h*scale, rgb=new Uint8Array(width*height*3), alpha=new Uint8Array(width*height);
      for (const {indices,bounds:[x,y]} of cells) {
        for (let dy=0;dy<scale;dy++) for (let side=0;side<2;side++) {
          const at=(y*scale+dy)*width+(x+side)*scale;
          alpha.fill(255,at,at+scale);
          for (let dx=0;dx<scale;dx++) rgb.set(bytes[indices[side]],(at+dx)*3);
        }
      }
      return { w:width,h:height,rgb,alpha };
    }
    const report = freeze({
      palette:swatches, sort, thresholds:{maxDistance,maxLightnessDelta}, duplicateGroups, pairs:ordered,
      counts:{
        pairs:pairs.length,
        duplicate:pairs.filter(pair=>pair.classification==='duplicate').length,
        close:pairs.filter(pair=>pair.classification==='close').length,
        lowLightnessSeparation:pairs.filter(pair=>pair.lowLightnessSeparation).length
      },
      cells
    });
    return Object.freeze({ report, preview });
  }

  function chart(definition) {
    if (!record(definition) || Object.keys(definition).some(key=>
      !['type','palette','columns','cell','gap','labels','limit','pairs','mix'].includes(key)))
      throw new TypeError('A palette chart needs a palette and chart settings');
    const {type = 'swatches', palette, labels = true, gap = 2, pairs, mix = [0,.25,.5,.75,1]} = definition;
    if (!types.includes(type) || !Array.isArray(palette) || !integer(palette.length,1,48) ||
        typeof labels !== 'boolean' || !integer(gap,0,32))
      throw new RangeError('Use a known chart type, 1–48 swatches, a boolean label setting and a gap from 0 to 32');
    const bars = type === 'brightness' || type === 'saturation', dither = type === 'dither-pairs';
    const paired = dither || type === 'closest-pairs';
    const {cell = bars ? [104,8] : dither ? [24,16] : [32,20], columns = type === 'swatches' ? 4 : 3,
      limit = dither ? 4 : 12} = definition;
    if (!Array.isArray(cell) || cell.length!==2 || !integer(cell[0],1,256) || !integer(cell[1],1,128) ||
        !integer(columns,1,48) || !integer(limit,1,48) ||
        (labels && (cell[1] < (bars || dither ? 8 : 10) || !bars && !dither && cell[0] < (paired ? 28 : 14))))
      throw new RangeError('Palette chart cells, labels, columns or limit are out of range');
    if (!dither && (pairs !== undefined || definition.mix !== undefined) ||
        paired && palette.length < 2 ||
        dither && (!Array.isArray(mix) || !integer(mix.length,1,17) || !Array.from(mix).every(unit)))
      throw new RangeError('Dither charts take a list of pairs and 1–17 mix shares. Pair charts need at least two swatches');

    const rows = swatchRows(palette);
    const swatches = Object.freeze(rows.map(row=>hex(row.rgb)));
    const ranked = paired ? swatchPairs(rows) : [];
    let selected = ranked.slice(0,limit);
    if (pairs !== undefined) {
      if (!Array.isArray(pairs) || !integer(pairs.length,1,48)) throw new RangeError('Use 1–48 dither pairs');
      selected = Array.from(pairs,pair=>{
        if (!Array.isArray(pair) || pair.length!==2 || !Array.from(pair).every(n=>integer(n,0,rows.length-1)) || pair[0]===pair[1])
          throw new RangeError('A dither pair needs two distinct palette indices');
        const [a,b] = pair, row = ranked.find(({indices:[i,j]})=>i===Math.min(a,b) && j===Math.max(a,b));
        return {indices:[a,b],distance:row.distance};
      });
    }
    const entries = dither ? selected.map(({indices,distance})=>({indices,distance})) : paired ? selected : rows;
    const cols = bars ? 1 : dither ? mix.length : Math.min(columns,entries.length);
    const rowCount = bars || dither ? entries.length : Math.ceil(entries.length/cols);
    const gutter = labels ? bars ? 16 : dither ? 34 : 0 : 0;
    const [cw,ch] = cell, w = P.size(cols,cw,gap,gutter), h = P.size(rowCount,ch,gap,0);
    if (w*h > 2**20) throw new RangeError('Palette chart exceeds 1,048,576 pixels');
    const slots = new Int16Array(w*h).fill(-1), cells = [];
    const fill = (x,y,width,height,index)=>{
      for (let dy=0;dy<height;dy++) slots.fill(index,(y+dy)*w+x,(y+dy)*w+x+width);
    };
    const low = rows.reduce((a,b)=>a.lightness<=b.lightness ? a : b);
    const high = rows.reduce((a,b)=>a.lightness>=b.lightness ? a : b);
    const contrast = index=>P.contrast(rows[index].lightness,low.lightness,high.lightness) ? low.index : high.index;
    function label(index,x,y,ink) {
      const text = String(index).padStart(2,'0');
      for (let i=0;i<text.length;i++) {
        const digit=Number(text[i]);
        for (let dy=0;dy<8;dy++) for (let dx=0;dx<6;dx++)
          if (P.digit(digit,dx,dy)) slots[(y+dy)*w+x+i*6+dx] = ink;
      }
    }

    for (let i=0;i<entries.length;i++) {
      const row = entries[i], y = (bars || dither ? i : Math.floor(i/cols))*(ch+gap);
      if (dither) {
        const [a,b] = row.indices;
        if (labels) {
          label(a,0,y,high.index);
          label(b,16,y,high.index);
        }
        for (let col=0;col<cols;col++) {
          const x = gutter+col*(cw+gap), share = mix[col];
          let pixels = 0;
          for (let dy=0;dy<ch;dy++) for (let dx=0;dx<cw;dx++) {
            const second = P.bayer(dx,dy) < share;
            slots[(y+dy)*w+x+dx] = second ? b : a;
            pixels += Number(second);
          }
          cells.push({...row,bounds:[x,y,cw,ch],share,actualShare:P.share(pixels,cw*ch)});
        }
        continue;
      }
      const x = gutter+(i%cols)*(cw+gap), bounds = [x,y,cw,ch];
      if (bars) {
        const value = type === 'brightness' ? row.lightness : row.saturation;
        const length = P.rounded(value,cw);
        fill(x,y,length,ch,row.index);
        if (labels) label(row.index,0,y,high.index);
        cells.push({index:row.index,bounds,value,pixels:length});
      } else if (paired) {
        const [a,b] = row.indices, left = I.bucket(cw,2);
        fill(x,y,left,ch,a);
        fill(x+left,y,cw-left,ch,b);
        if (labels) {
          label(a,x+1,y+1,contrast(a));
          label(b,x+left+1,y+1,contrast(b));
        }
        cells.push({...row,bounds});
      } else {
        fill(x,y,cw,ch,row.index);
        if (labels) label(row.index,x+1,y+1,contrast(row.index));
        cells.push({index:row.index,bounds});
      }
    }

    function indexed({size = [1,P.share(h,w)], wrap = false} = {}) {
      return {width:w,height:h,slots:Array.from(slots,index=>index<0 ? null : index),
        palette:swatches.slice(),origin:'top-left',size,wrap};
    }
    function raster() {
      const rgb = new Uint8Array(w*h*3), alpha = new Uint8Array(w*h);
      const bytes = rows.map(row=>row.rgb.map(n=>I.byte(n)));
      slots.forEach((index,pixel)=>{
        if (index<0) return;
        rgb.set(bytes[index],pixel*3);
        alpha[pixel] = 255;
      });
      return {w,h,rgb,alpha,indices:slots.slice(),palette:swatches};
    }
    return Object.freeze({type,w,h,palette:swatches,cells:freeze(cells),indexed,raster});
  }

  return {chart,reviewPairs};
}

export function rampReview(I,P,color,freeze){
  const record = value=>value && Object.getPrototypeOf(value)===Object.prototype;
  const unit = n=>Number.isFinite(n) && n>=0 && n<=1;

  function swatch(value) {
    const rgb = color.parse(value);
    if (!Array.from(rgb).every(unit)) throw new TypeError('Ramp review stops need finite RGB colors');
    const packed = I.pack(...rgb);
    const rendered = color.parse(packed);
    return { color:'#'+packed.toString(16).padStart(6,'0'),lightness:color.lab(rendered)[0] };
  }

  function reviewRamp(definition) {
    if (!record(definition) || Object.keys(definition).some(key=>
      !['stops','positions','direction','maxDeviation','maxGap','reversalTolerance','resolved'].includes(key)))
      throw new TypeError('Ramp review needs ordered stops and optional spacing settings');
    const { stops, positions, direction='auto', maxDeviation=.035,maxGap=.22,reversalTolerance=.005,resolved } = definition;
    if (!Array.isArray(stops) || stops.length<1 || stops.length>256 ||
        !['auto','ascending','descending'].includes(direction) ||
        ![maxDeviation,maxGap,reversalTolerance].every(unit))
      throw new RangeError('Use 1–256 ramp stops, a valid direction, and thresholds in [0, 1]');
    const count=stops.length;
    const pair = value=>Array.isArray(value) && value.length===2;
    const positioned = stops.some(pair);
    if (positioned && (positions!==undefined || !Array.from(stops).every(pair)))
      throw new TypeError('Use ordered colors with positions or [position, color] stops');
    const at = positioned ? stops.map(stop=>stop[0]) : positions;
    if (at!==undefined && (!Array.isArray(at) || at.length!==count ||
        !Array.from(at).every((value,i)=>unit(value) && (!i || value>at[i-1]))))
      throw new RangeError('Ramp positions must increase in [0, 1] with one position per stop');
    if (resolved!==undefined && (!Array.isArray(resolved) || resolved.length!==count))
      throw new TypeError('Supply one resolved color or null per ramp stop');
    const rows=Array.from(stops,(value,index)=>{
      const output=resolved && resolved[index]!==null ? swatch(resolved[index]) : null;
      return { index, position:at?.[index] ?? P.share(index,Math.max(1,count-1)), ...swatch(positioned ? value[1] : value),
        ...(resolved && {resolved:output?.color ?? null,resolvedLightness:output?.lightness ?? null}) };
    });
    const first=rows[0], last=rows.at(-1), span=I.span(first.lightness,last.lightness);
    const departure=rows.find(row=>I.distance(row.lightness,first.lightness)>reversalTolerance);
    const inferred=Math.abs(span)>reversalTolerance ? span : I.span(first.lightness,departure?.lightness ?? first.lightness);
    const slope=direction==='auto' ? inferred : direction==='ascending' ? 1 : -1;
    const sign = slope>0 ? 1 : slope<0 ? -1 : 0;
    const steps=[], flags=[];
    for (let i=1;i<count;i++) {
      const a=rows[i-1], b=rows[i], indices=[a.index,b.index];
      const delta=I.span(a.lightness,b.lightness);
      const expected=P.expected(sign,span,a.position,b.position,first.position,last.position);
      const deviation=I.distance(delta,expected);
      steps.push({indices,delta,expected,deviation,...(a.resolved && b.resolved &&
        {resolvedDelta:I.span(a.resolvedLightness,b.resolvedLightness)})});
      if (P.reversal(delta,sign,reversalTolerance)) flags.push({kind:'reversal',indices,delta});
      else if (deviation>maxDeviation) flags.push({kind:'uneven-step',indices,delta,expected,deviation});
      if (a.color===b.color) flags.push({kind:'duplicate-stop',indices,color:a.color});
      if (a.resolved && a.resolved===b.resolved)
        flags.push({kind:'resolved-collapse',indices,color:a.resolved,authoredDuplicate:a.color===b.color});
    }
    // Read gaps across the available lightness levels, even if authoring order reverses.
    const sorted=rows.slice().sort((a,b)=>a.lightness-b.lightness || a.index-b.index);
    for (let i=1;i<sorted.length;i++) {
      const a=sorted[i-1], b=sorted[i], gap=I.span(a.lightness,b.lightness);
      if (gap>maxGap) flags.push({kind:'missing-midtones',indices:[a.index,b.index],gap,
        lightness:[a.lightness,b.lightness],midpoint:I.mix(a.lightness,b.lightness,.5)});
    }
    return freeze({
      direction:sign>0 ? 'ascending' : sign<0 ? 'descending' : 'flat',
      thresholds:{maxDeviation,maxGap,reversalTolerance},stops:rows,steps,flags
    });
  }

  return reviewRamp;
}

export function plots(I,P,color,freeze){
  const layouts = {
    rgb: {
      labels: ['R', 'G', 'B'], spans: [[0,1],[0,1],[0,1]], axisStart: [0,0,0],
      tones: ['#ef766e','#7dcb8e','#76a5ec'], position: rgb => rgb
    },
    oklab: {
      labels: ['a', 'L', 'b'], spans: [[-.35,.35],[0,1],[-.35,.35]], axisStart: [0,0,0],
      tones: ['#df8cb3','#e3e7e7','#efc477'], position(coordinates) {
        const [L,a,b] = coordinates;
        return [a,L,b];
      }
    }
  };
  const finite = value => Number.isFinite(value);
  const point = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(finite);
  const packedRGB = rgb => rgb.map(value => I.byte(value));
  const hex = rgb => '#' + I.pack(...rgb).toString(16).padStart(6,'0');

  function plot(definition) {
    if (!definition || Object.getPrototypeOf(definition) !== Object.prototype ||
        Object.keys(definition).some(key => !['palette','space','size','radius','frame'].includes(key)))
      throw new TypeError('A palette plot needs a palette, colour space, size, radius and frame settings');
    const { palette, space = 'rgb', size = 4, radius = .023, frame = space === 'rgb' ? 'box' : 'axes' } = definition;
    if (!Array.isArray(palette) || !palette.length || palette.length > 256 ||
        !Object.hasOwn(layouts,space) || !['box','axes','off'].includes(frame) ||
        !finite(size) || size < .01 || size > 10000 || !finite(radius) || radius < .001 || radius > .15)
      throw new RangeError('Use 1–256 swatches, rgb or oklab space, a positive plot size, radius in [.001, .15], and box, axes or off');
    const layout = layouts[space];
    const center = layout.spans.map(([lo,hi]) => I.mix(lo,hi,.5));
    const position = coordinates => coordinates.map((value,i) => P.plot_component(value,center[i],size));
    const points = Array.from(palette,(swatch,index) => {
      const rgb = color.parse(swatch);
      if (!Array.from(rgb).every(finite)) throw new TypeError('A palette plot swatch needs three finite RGB channels');
      const coordinates = space === 'rgb' ? rgb : color.lab(rgb);
      return { index, swatch:hex(rgb), coordinates, position:position(layout.position(coordinates)) };
    });
    const axes = layout.labels.map((label,i) => {
      const [low,high] = layout.spans[i];
      const endpoint = value => position(layout.axisStart.map((n,k) => k === i ? value : n));
      return { label, range:[low,high], from:endpoint(low), to:endpoint(high), color:layout.tones[i] };
    });

    function emit(builder, { origin = [0,0,0], scale = 1, id, frameColor = '#50647a' } = {}) {
      if (!point(origin) || !finite(scale) || scale <= 0 || id !== undefined && (typeof id !== 'string' || !id.trim() || id.length > 256))
        throw new TypeError('Plot placement needs a finite XYZ origin, positive scale and an optional object ID');
      const colorFrame = packedRGB(color.parse(frameColor));
      const placed = p => p.map((n,i)=>I.scale(n,origin[i],scale));
      const span = I.premul(size,scale);
      const line = (a,b,r,tint) => {
        const delta = I.difference(...b,...a);
        const steps = 12, axis = I.normal(...delta), length = I.premul(I.magnitude(...delta),scale);
        for (let i=0;i<steps;i++) {
          const middle = a.map((value,k) => P.line_center(value,delta[k],i));
          builder.stick(...placed(middle),axis,P.line_radius(length),I.premul(span,r),tint,3,{em:true,nd:true});
        }
      };
      const first = builder.count();
      if (frame === 'box') {
        const corners = Array.from({length:8},(_,i) =>
          position(layout.spans.map((range,k) => range[(i >> k) & 1])));
        for (let i=0;i<8;i++) for (const axis of [1,2,4]) if (!(i & axis))
          line(corners[i],corners[i | axis],.0032,colorFrame);
      }
      const visibleAxes = frame === 'off' ? [] : axes;
      for (const axis of visibleAxes) {
        const tint = packedRGB(color.parse(axis.color));
        line(axis.from,axis.to,.006,tint);
        builder.iso(...placed(axis.to),I.premul(span,.013),tint,3,{em:true,nd:true});
      }
      const firstSwatch = builder.count();
      for (const row of points) builder.iso(...placed(row.position),I.premul(span,radius),packedRGB(color.parse(row.swatch)),3,{em:true,nd:true});
      if (id !== undefined) {
        builder.describeSplats?.(first,firstSwatch,{object:id,target:{tags:['palette-plot-frame']}});
        builder.describeSplats?.(firstSwatch,builder.count(),{object:id,target:{tags:['palette-plot-swatch']}});
      }
      return visibleAxes.map(({label,to,color}) => ({label,at:placed(to),color}));
    }

    return Object.freeze({ space, size, axes:freeze(axes), points:freeze(points), emit });
  }

  return plot;
}
