import {atlas,installAtlas} from './portfield-atlas.mjs';
import {numberValue} from './numeric-values.mjs';
// Storage, validation and graph signatures follow paq-raster-core/layers/ports.
const list = value => Array.isArray(value) || ArrayBuffer.isView(value) && typeof value.length === 'number';
function all(values, valid) {
  if (!list(values)) return false;
  for (let i = 0; i < values.length; i++) if (!valid(values[i])) return false;
  return true;
}
const validDimensions = value => Number.isSafeInteger(value?.width) && value.width > 0 &&
  Number.isSafeInteger(value.height) && value.height > 0 && Number.isSafeInteger(value.width * value.height);
export function validRaster(value) {
  if (!validDimensions(value) || !list(value.data)) return false;
  const channels = value.channels ?? value.data.length / (value.width * value.height);
  return Number.isSafeInteger(channels) && channels >= 1 && channels <= 4 &&
    value.data.length === value.width * value.height * channels &&
    (value.data instanceof Uint8Array || value.data instanceof Uint8ClampedArray || all(value.data, Number.isFinite));
}
export function raster(I,O,budgetService,A){
  const maxPixels = 16 * 1024 * 1024;
  const {clamp}=I,byte=x=>numberValue(I.byte(x));
  const pair = (value, valid = Number.isFinite) => Array.isArray(value) && value.length === 2 &&
    valid(value[0]) && valid(value[1]);

  function dimensions(width, height) {
    if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) || width < 1 || height < 1 ||
        width > 8192 || height > 8192 || width * height > maxPixels)
      throw new RangeError('Raster dimensions exceed the canvas budget');
  }

  function view(source) {
    dimensions(source?.width, source?.height);
    if (!validRaster(source)) throw new TypeError('Expected a raster with one to four finite channels');
    const { width, height, data, channels = data.length / (width * height), pivot } = source;
    if (pivot !== undefined && !pair(pivot)) throw new TypeError('Raster pivot needs two finite coordinates');
    return { width, height, data, channels, pivot };
  }

  function image(width, height, channels, data, pivot) {
    return { width, height, channels, data, ...(pivot && { pivot }) };
  }

  const isByte = data => data instanceof Uint8Array || data instanceof Uint8ClampedArray;
  const allocate = (source, size) => isByte(source.data) ? new Uint8Array(size) : new Float64Array(size);
  const alphaIndex = channels => channels === 2 || channels === 4 ? channels - 1 : -1;
  const colorIndex = (channels, component) => channels < 3 ? 0 : component;
  const readColor = (source, at, component) => clamp(+source.data[at + colorIndex(source.channels, component)], 0, 255);
  const readAlpha = (source, at) => {
    const i = alphaIndex(source.channels);
    return i < 0 ? 1 : numberValue(I.alpha(+source.data[at + i]));
  };
  function rgbaPixel(raster, pixel, out, offset) {
    const src = pixel * raster.channels;
    for (let c = 0; c < 3; c++) out[offset + c] = byte(readColor(raster, src, c));
    out[offset + 3] = byte(255 * readAlpha(raster, src));
  }
  function rgbaReader(source) {
    const raster = view(source), { width, height, pivot, channels, data } = raster;
    const direct = channels === 4 && isByte(data);
    return { width, height, pivot,
      alpha: pixel => byte(255 * readAlpha(raster, pixel * channels)),
      read: direct ? (pixel, out, offset = 0) => {
        const at = pixel * 4;
        for (let c = 0; c < 4; c++) out[offset + c] = data[at + c];
      } : (pixel, out, offset = 0) => rgbaPixel(raster, pixel, out, offset) };
  }

  function rgba(source) {
    const raster = view(source);
    const {width, height, channels, data, pivot} = raster;
    if (channels === 4 && isByte(data)) return image(width, height, 4, Uint8Array.from(data), pivot?.slice());
    const out = new Uint8Array(width * height * 4);
    for (let i = 0; i < width * height; i++) rgbaPixel(raster, i, out, i * 4);
    return image(width, height, 4, out, pivot?.slice());
  }

  function canvas({width, height, color = [0, 0, 0, 0]} = {}) {
    dimensions(width, height);
    if (!Array.isArray(color) || ![3, 4].includes(color.length) ||
        !Array.from(color).every(n => Number.isFinite(n) && n >= 0 && n <= 255))
      throw new TypeError('Canvas color needs three or four values from 0 to 255');
    const pixel = Array.from({length: 4}, (_, i) => byte(color[i] ?? 255));
    const data = new Uint8Array(width * height * 4);
    for (let i = 0; i < data.length; i += 4) data.set(pixel, i);
    return image(width, height, 4, data);
  }

  function sampler(source, channel) {
    const {data, channels} = source;
    if (Number.isInteger(channel) && channel >= 0 && channel < channels) return i => data[i * channels + channel];
    if (channel === 'alpha') {
      const index = alphaIndex(channels);
      return index < 0 ? () => 255 : i => data[i * channels + index];
    }
    if (channel === 'luma') return channels < 3 ? i => data[i * channels] : i => {
      const at = i * channels;
      return numberValue(I.luma(data[at],data[at+1],data[at+2]));
    };
    const color = ['r', 'g', 'b'].indexOf(channel);
    if (color >= 0) return i => data[i * channels + colorIndex(channels, color)];
    throw new RangeError('Unknown or unavailable raster channel ' + channel);
  }

  function channel(source, {channel: key = 0} = {}) {
    const raster = view(source), {width, height, pivot} = raster, read = sampler(raster, key);
    return image(width, height, 1, Float64Array.from({length: width * height}, (_, i) => read(i)), pivot?.slice());
  }

  function aligned(source, width, height, one = false) {
    const raster = view(source);
    if (raster.width !== width || raster.height !== height || one && raster.channels !== 1)
      throw new RangeError('Raster channels must have matching dimensions' + (one ? ' and one channel each' : ''));
    return raster;
  }

  function channels(planes) {
    if (!Array.isArray(planes) || planes.length < 1 || planes.length > 4)
      throw new RangeError('Provide one to four raster channels or constants');
    const source = planes.find(value => !Number.isFinite(value));
    const {width, height, pivot} = view(source);
    const read = Array.from(planes, plane => Number.isFinite(plane) ? () => plane :
      sampler(aligned(plane, width, height, true), 0));
    const data = new Float64Array(width * height * planes.length);
    for (let i = 0; i < width * height; i++) for (let c = 0; c < planes.length; c++) data[i * planes.length + c] = read[c](i);
    return image(width, height, planes.length, data, pivot?.slice());
  }

  const RasterChannelMath={min:I.low,max:I.high};
  for(const key of ['add','subtract','multiply','divide','difference','power','greater','less','equal'])
    RasterChannelMath[key]=O['channel_'+key];
  function math(a, b, op) {
    const left = view(a), {width, height, channels: count, pivot} = left;
    if (!Object.hasOwn(RasterChannelMath, op)) throw new RangeError('Unknown raster math operation ' + op);
    const scalar = Number.isFinite(b), right = scalar ? null : aligned(b, width, height);
    if (right && right.channels !== count && right.channels !== 1)
      throw new RangeError('Raster math needs matching channel counts or a single-channel right operand');
    const out = new Float64Array(left.data.length), apply = RasterChannelMath[op];
    for (let i = 0; i < out.length; i++) {
      const value = numberValue(apply(left.data[i], scalar ? b : right.data[right.channels === 1 ? Math.floor(i / count) : i]));
      if (!Number.isFinite(value)) throw new RangeError('Raster math returned a nonfinite sample at index ' + i);
      out[i] = value;
    }
    return image(width, height, count, out, pivot?.slice());
  }

  function coverage(mask, width, height, {channel = 'luma', scale = 255, invert = false} = {}) {
    if (!Number.isFinite(scale) || scale <= 0 || typeof invert !== 'boolean')
      throw new RangeError('Raster mask needs a positive scale and a boolean invert flag');
    const read = sampler(aligned(mask, width, height), channel);
    return i => {
      return I.cover(read(i),scale,invert);
    };
  }

  function mask(source, gate, options) {
    const {width, height, data, pivot} = rgba(source), read = coverage(gate, width, height, options);
    for (let i = 0; i < width * height; i++) data[i * 4 + 3] = I.masked(data[i*4+3],read(i));
    return image(width, height, 4, data, pivot);
  }

  function crop(source, {x, y, width, height} = {}) {
    const input = view(source), {data, channels, pivot} = input;
    dimensions(width, height);
    if (![x, y].every(Number.isSafeInteger) || x < 0 || y < 0 || x + width > input.width || y + height > input.height)
      throw new RangeError('Crop rectangle must lie inside the raster');
    const out = allocate(input, width * height * channels);
    for (let row = 0; row < height; row++) {
      const at = I.index(x,y+row,input.width,channels);
      out.set(data.slice(at, at + width * channels), row * width * channels);
    }
    return image(width, height, channels, out, pivot && [I.offset(pivot[0],x),I.offset(pivot[1],y)]);
  }

  function remap(source, width, height, locate, pivot) {
    const {channels, data} = source, out = allocate(source, width * height * channels);
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      const src = locate(x, y) * channels, dst = (y * width + x) * channels;
      if (src >= 0) for (let i = 0; i < channels; i++) out[dst + i] = data[src + i];
    }
    return image(width, height, channels, out, pivot);
  }

  const {nearest}=I;
  function resize(source, {width, height, filter = 'nearest', premultiply = true} = {}) {
    const input = view(source), {channels, data, pivot} = input;
    dimensions(width, height);
    const scaledPivot = pivot && [I.scale(pivot[0],width,input.width),I.scale(pivot[1],height,input.height)].map(numberValue);
    if (filter === 'nearest') return remap(input, width, height,
      (x, y) => nearest(y, input.height, height) * input.width + nearest(x, input.width, width), scaledPivot);
    if (filter !== 'bilinear' || typeof premultiply !== 'boolean') throw new RangeError('Invalid raster resize filter');
    const out = allocate(input, width * height * channels), alpha = premultiply ? alphaIndex(channels) : -1;
    const parts=(i,a,b)=>{
      const {first,last,fraction}=I.parts(i,a,b);
      return [first,last,fraction];
    };
    const columns = Array.from({length: width}, (_, x) => parts(x, input.width, width));
    const rows = Array.from({length: height}, (_, y) => parts(y, input.height, height));
    const indices = new Array(4);
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      const [x0, x1, fx] = columns[x], [y0, y1, fy] = rows[y];
      indices[0] = (y0 * input.width + x0) * channels;
      indices[1] = (y0 * input.width + x1) * channels;
      indices[2] = (y1 * input.width + x0) * channels;
      indices[3] = (y1 * input.width + x1) * channels;
      const weight=k=>alpha<0?1:readAlpha(input,indices[k]);
      const w=I.weights(fx,fy,weight(0),weight(1),weight(2),weight(3),alpha>=0);
      for (let c = 0; c < channels; c++) {
        const sum=I.interpolate(w,data[indices[0]+c],data[indices[1]+c],data[indices[2]+c],data[indices[3]+c],c===alpha);
        out[(y * width + x) * channels + c] = isByte(data) ? byte(sum) : numberValue(sum);
      }
    }
    return image(width, height, channels, out, scaledPivot);
  }

  function nineSlice(source, {width, height, insets, fill = 'stretch'} = {}) {
    const input = view(source);
    dimensions(width, height);
    if (!Array.isArray(insets) || insets.length !== 4 || !Array.from(insets).every(n => Number.isSafeInteger(n) && n >= 0) ||
        !['stretch', 'repeat'].includes(fill)) throw new TypeError('Nine-slice needs four nonnegative insets and stretch or repeat fill');
    const [left, top, right, bottom] = insets;
    function axis(from, to, start, end) {
      const src = from - start - end, dst = to - start - end;
      if (src < 0 || dst < 0 || !src && dst) throw new RangeError('Nine-slice insets do not fit source or target');
      return Array.from({length:to},(_,i)=>I.slice(i,from,to,start,end,fill==='repeat'));
    }
    const xs=axis(input.width,width,left,right),ys=axis(input.height,height,top,bottom);
    const {place}=I;
    const pivot = input.pivot && [place(input.pivot[0], input.width, width, left, right),
      place(input.pivot[1], input.height, height, top, bottom)].map(numberValue);
    return remap(input, width, height, (x, y) => ys[y] * input.width + xs[x], pivot);
  }

  const R={canvas,rgba,rgbaReader,channel,channels,math,mask,crop,resize,nineSlice};
  const RasterHeightWeight=O.height_RasterHeightWeight;
  const blends={normal:O.blend_copy,darken:I.low,lighten:I.high,
    hardLight:(a,b)=>O.blend_overlay(b,a),
    add:(a,b)=>I.low(1,O.blend_add(a,b)),subtract:(a,b)=>I.high(0,O.blend_subtract(a,b))};
  for(const key of ['multiply','screen','overlay','softLight','difference','exclusion'])
    blends[key]=O['blend_'+key];
  const white=[1,1,1],maxLayers=512,maxVisits=64e6;
  function mapValue(value, width, height) {
    if (Number.isFinite(value)) return () => value;
    const {data} = aligned(value, width, height, true);
    return i => data[i];
  }

  function tintValues(tint) {
    if (!Array.isArray(tint) || tint.length !== 3 || !Array.from(tint).every(n => Number.isFinite(n) && n >= 0 && n <= 1))
      throw new TypeError('Raster tint needs three RGB multipliers from 0 to 1');
    return tint;
  }

  function prepareLayer(layer, ordering, index) {
    const {source, x = 0, y = 0, mode = 'normal', opacity = 1, mask, maskOptions, tint = white} = layer ?? {};
    if (![x, y].every(Number.isSafeInteger) || !Object.hasOwn(blends, mode) || !Number.isFinite(opacity) || opacity < 0 || opacity > 1)
      throw new RangeError('Raster layer needs integer offsets, a known blend and opacity from 0 to 1');
    const raster = view(source), {width, height} = raster;
    const level = ordering === 'stack' ? null : mapValue(layer[ordering] ?? 0, width, height);
    return {raster, x, y, index, blend: blends[mode], opacity, level, tint: tintValues(tint),
      mask: mask === undefined ? null : coverage(mask, width, height, maskOptions)};
  }

  function composite(state, {layer, at, alpha}, front) {
    const oldAlpha = state[3];
    for (let c = 0; c < 3; c++) {
      const source = I.tint(readColor(layer.raster,at,c),layer.tint[c]);
      const blended = oldAlpha ? layer.blend(state[c] / oldAlpha, source) : source;
      state[c] = I.over(state[c],source,blended,oldAlpha,alpha,front);
    }
    state[3] = I.opacity(oldAlpha,alpha);
  }

  function compositeStack({width, height, layers, ordering = 'stack', softness = 0, bias = 0} = {}, spriteOptions) {
    dimensions(width, height);
    if (!['stack', 'depth', 'height'].includes(ordering) || !Array.isArray(layers) || layers.length > maxLayers ||
        !Number.isFinite(softness) || softness < 0 || !Number.isFinite(bias))
      throw new RangeError('Invalid raster stack layers, ordering or height blend options');
    const pixels = width * height;
    if (pixels * layers.length > maxVisits) throw new RangeError('Raster stack exceeds its layer visit budget');
    const ordered = Array.from(layers, (layer, i) => prepareLayer(layer, ordering, i));
    const budget = spriteOptions && budgetService().evaluate(ordered.map(({x, y, raster, opacity}, index) => ({
      id: layers[index].id, priority: layers[index].priority, top: y,
      bottom: opacity && x < width && x + raster.width > 0 ? y + raster.height : y
    })), {height, ...spriteOptions});
    const color = new Uint8Array(pixels * 4), scalar = ordering === 'stack' ? null : new Float64Array(pixels);
    const hits = [], entries = ordered.map(layer => ({layer, at: 0, alpha: 0, level: 0}));
    const state = new Float64Array(4);
    for (let y = 0, i = 0; y < height; y++) for (let x = 0; x < width; x++, i++) {
      hits.length = 0;
      state.fill(0);
      let level = 0;
      for (const entry of entries) {
        const {layer} = entry, u = x - layer.x, v = y - layer.y;
        const raster = layer.raster;
        if (!layer.opacity || u < 0 || v < 0 || u >= raster.width || v >= raster.height ||
            budget && !budget.allows(layer.index, y)) continue;
        const pixel = v * raster.width + u, at = pixel * raster.channels;
        const alpha = I.layerAlpha(readAlpha(raster,at),layer.opacity,layer.mask?layer.mask(pixel):1);
        if (!alpha) continue;
        entry.at = at;
        entry.alpha = alpha;
        entry.level = layer.level ? layer.level(pixel) : 0;
        hits.push(entry);
      }
      if (ordering === 'depth') hits.sort((a, b) => b.level - a.level || a.layer.index - b.layer.index);
      for (const hit of hits) {
        const oldAlpha = state[3];
        let front = 1;
        if (ordering === 'height' && oldAlpha) front = RasterHeightWeight(hit.level - level + bias, softness);
        composite(state, hit, front);
        if (ordering === 'height') {
          level=I.level(level,hit.level,hit.alpha,oldAlpha,front,state[3]);
        }
        if (ordering === 'depth') level = hit.level;
      }
      const alpha = state[3], offset = i * 4;
      color[offset + 3] = byte(alpha * 255);
      if (color[offset + 3]) {
        for (let c = 0; c < 3; c++) color[offset + c] = I.straight(state[c],alpha);
        if (scalar) scalar[i] = level;
      }
    }
    return {value: image(width, height, 4, color), ...(scalar && {[ordering]: image(width, height, 1, scalar)}),
      ...(budget && {report: budget.report})};
  }

  function stack(options) {
    return compositeStack(options);
  }

  function spriteLayer({width, height, sprites, budget = false, frame, time} = {}) {
    const result = compositeStack({width, height, layers: sprites}, budget === false ? null : {budget, frame, time});
    return {report: {enabled: budget !== false, ...result.report}, value: result.value};
  }

  function blend(background, foreground, options = {}) {
    const {width, height, pivot} = view(background);
    const {value} = stack({width, height, layers: [{source: background}, {...options, source: foreground}]});
    return pivot ? {...value, pivot: pivot.slice()} : value;
  }

  function mix(source, edited, mask, {amount=1,maskMode='alpha',invert=false,keepTransparentRGB=false,channels=15}={}) {
    const value=R.rgba(source), {width,height,data}=value;
    aligned(edited,width,height);
    if (!Number.isFinite(amount) || amount<0 || amount>1 || !['alpha','mean'].includes(maskMode) ||
        typeof invert!=='boolean' || typeof keepTransparentRGB!=='boolean' ||
        !Number.isSafeInteger(channels) || channels<0 || channels>15)
      throw new RangeError('Invalid raster mix amount, channel selection or mask mode');
    const next=R.rgba(edited).data;
    let gate;
    if (mask!=null) {
      aligned(mask,width,height);
      gate=R.rgba(mask).data;
    }
    for (let i=0;i<data.length;i+=4) {
      let weight=1;
      if (gate) {
        weight=I.gate(gate[i],gate[i+1],gate[i+2],gate[i+3],maskMode==='mean',invert);
      }
      const fromAlpha=data[i+3], toAlpha=next[i+3];
      for (let c=0;c<4;c++) {
        if (!(channels&(1<<c))) continue;
        if (c<3 && keepTransparentRGB && !toAlpha) continue;
        data[i+c]=c<3 && keepTransparentRGB && !fromAlpha ? next[i+c] :
          I.mix(data[i+c],next[i+c],weight,amount);
      }
    }
    return value;
  }

  function rotated(source, angle) {
    const input = view(R.rgba(source)), {width, height} = input;
    const pivot = input.pivot ?? [width / 2, height / 2];
    if (!angle) return {...input, pivot};
    const c=I.cosine(angle),s=I.sine(angle);
    const w=I.extent(c,width,s,height),h=I.extent(s,width,c,height);
    dimensions(w, h);
    const dx = pivot[0] - width / 2, dy = pivot[1] - height / 2;
    return remap(input, w, h, (x, y) => {
      const dx = x + .5 - w / 2, dy = y + .5 - h / 2;
      const u = Math.floor(I.rotate(dx,dy,c,s,width)), v = Math.floor(I.rotate(dx,dy,-s,c,height));
      return u >= 0 && v >= 0 && u < width && v < height ? v * width + u : -1;
    }, [I.rotate(dx,dy,c,-s,w),I.rotate(dx,dy,s,c,h)]);
  }

  function spriteStack(source, {count = 1, shift = [0, -1], angle = 0, size, position, anchor = 'first',
    tint = white, endOpacity = 1} = {}) {
    const input = Array.isArray(source) ? source : [source];
    if (!input.length || input.length > maxLayers || !Number.isSafeInteger(count) || count < 1 || input.length * count > maxLayers ||
        !pair(shift) || !Number.isFinite(angle) || size !== undefined && !pair(size, Number.isSafeInteger) ||
        position !== undefined && (!size || !pair(position)) || !['first', 'last'].includes(anchor) ||
        !Number.isFinite(endOpacity) || endOpacity < 0 || endOpacity > 1)
      throw new RangeError('Invalid sprite stack count, placement, anchor or opacity');
    tintValues(tint);
    const unique = new Map();
    let slicePixels = 0;
    const images = Array.from(input, source => {
      if (!unique.has(source)) {
        const raster = view(source);
        slicePixels += raster.width * raster.height;
        if (slicePixels > 4e6) throw new RangeError('Sprite stack exceeds its source pixel budget');
        const slice = rotated(source, angle);
        slicePixels += slice.width * slice.height;
        if (slicePixels > 8e6) throw new RangeError('Sprite stack exceeds its rotated pixel budget');
        unique.set(source, slice);
      }
      return unique.get(source);
    });
    const [ox, oy] = position ?? (size ? [size[0] / 2, size[1] / 2] : [0, 0]);
    const length = images.length * count, center = anchor === 'last' ? length - 1 : 0;
    const layers = Array.from({length}, (_, i) => {
      const source = images[i % images.length], t = length === 1 ? 0 : i / (length - 1);
      return {source, x: I.spriteAxis(ox,i,center,shift[0],source.pivot[0]),
        y: I.spriteAxis(oy,i,center,shift[1],source.pivot[1]),
        tint: tint.map(n => I.fade(n,1,t)), opacity: I.fade(1,endOpacity,t)};
    });
    if (size) return {...stack({width: size[0], height: size[1], layers}).value, pivot: [ox, oy]};
    const x = Math.min(...layers.map(layer => layer.x)), y = Math.min(...layers.map(layer => layer.y));
    const width = Math.max(...layers.map(layer => layer.x + layer.source.width)) - x;
    const height = Math.max(...layers.map(layer => layer.y + layer.source.height)) - y;
    const {value} = stack({width, height, layers: layers.map(layer => ({...layer, x: layer.x - x, y: layer.y - y}))});
    return {...value, pivot: [-x, -y]};
  }

  if(A)Object.assign(R,atlas(A,R,{dimensions,image,pair,offset:I.offset}));
  return Object.assign(R,{blend,mix,stack,spriteLayer,spriteStack});
}

export function installRaster({ink,provide,original}){
  const A=ink('portfield_atlas');
  const R=raster(ink('portfield_raster'),ink('portfield_ops'),()=>original('KIT.sprite.scanlineBudget'),A);
  installAtlas(A,R,provide);
  const prefix='KIT.procedural.raster.';
  const run={
    canvas:p=>R.canvas(p),channels:p=>R.channels(p.planes),math:p=>R.math(p.a,p.b,p.op),
    mask:p=>R.mask(p.source,p.mask,p.options),blend:p=>R.blend(p.background,p.foreground,p.options),
    mix:p=>R.mix(p.source,p.edited,p.mask,p.options)
  };
  for(const [name,fn] of Object.entries(R)){
    provide(prefix+name,fn,{partial:name==='spriteLayer'});
    if(['rgbaReader','stack','spriteLayer','pack','planPack'].includes(name))continue;
    const action=run[name]??(({source,options})=>fn(source,options));
    provide(prefix+'operations.raster%2E'+name+'.run',p=>({value:action(p)}));
  }
  for(const ordering of ['stack','depth','height'])
    provide(prefix+'operations.raster%2E'+ordering+'.run',({width,height,layers,options})=>
      R.stack({...options,width,height,layers,ordering}));
  provide(prefix+'operations.raster%2EspriteLayer.run',({width,height,sprites,options},{time})=>
    R.spriteLayer({time,...options,width,height,sprites}),{partial:true});
  return R;
}
