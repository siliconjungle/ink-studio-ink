// LightCookies validation, WeakMap lifetime and typed array boundaries.
import {point,xyz} from './geometry-values.mjs';
export function cookies(I,P,legacy){
  const cache = new WeakMap(), geometricKey = Symbol.for('ink-studio.geometric-light-cookie');
  const check = (ok, s) => {
    if (!ok) throw new RangeError('Light cookie: ' + s);
  };
  const vector = v => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite);
  const cross=(a,b)=>xyz(I.cross(point(a),point(b)));
  const unit = v => {
    check(vector(v) && Math.hypot(...v) > 1e-8, 'orientation needs nonzero XYZ vectors');
    return xyz(I.unit(point(v)));
  };
  function raster(raw) {
    check(raw && typeof raw === 'object' && !Array.isArray(raw), 'expected a raster');
    const { width, height, mask, rgb, rgba, filter = 'nearest' } = raw;
    check(
      Number.isSafeInteger(width) &&
        Number.isSafeInteger(height) &&
        width > 0 &&
        height > 0 &&
        width * height <= 1048576 &&
        ['nearest', 'linear'].includes(filter),
      'invalid bounded dimensions or filter'
    );
    check([mask, rgb, rgba].filter(v => v !== undefined).length === 1, 'supply one mask, RGB or RGBA byte raster');
    const input = mask ?? rgb ?? rgba,
      channels = mask ? 1 : rgb ? 3 : 4;
    check(
      (Array.isArray(input) || ArrayBuffer.isView(input)) && input.length === width * height * channels,
      'incorrect byte raster length'
    );
    for (const b of input) check(Number.isInteger(b) && b >= 0 && b <= 255, 'raster needs bytes');
    const data = new Uint8Array(width * height * 4);
    for (let i = 0; i < width * height; i++) {
      const j=i*channels;
      const px=P.maskPixel({r:input[j],g:input[channels===1?j:j+1],b:input[channels===1?j:j+2],a:channels===4?input[j+3]:255});
      data.set([px.r,px.g,px.b,px.a],4*i);
    }
    return Object.freeze({ width, height, data, filter });
  }
  function prepare(raw, time = 0) {
    if (raw?.[geometricKey]) raw = raw[geometricKey].frame(time);
    const previous = cache.get(raw);
    if (previous?.revision === (raw.revision ?? 0)) return previous.image;
    const result = raster(raw);
    cache.set(raw, { revision: raw.revision ?? 0, image: result });
    return result;
  }
  function sample(image, u, v, out = [0, 0, 0]) {
    out.fill(0);
    if (u < 0 || v < 0 || u >= 1 || v >= 1) return out;
    const { width: w, height: h, data, filter } = image;
    for(const {index,weight} of I.taps(w,h,u,v,filter==='nearest')){
      for(let k=0;k<3;k++)out[k]=I.accumulate(out[k],data[index+k],weight);
    }
    return out;
  }
  function projection(raw, direction, outer, time = 0, evaluate = v => (typeof v === 'function' ? v(time) : v)) {
    const image = prepare(raw, time),
      normal = unit(direction),
      up = unit(raw.up ?? (Math.abs(normal[1]) > 0.95 ? [0, 0, 1] : [0, 1, 0])),
      right = unit(cross(normal, up)),
      vertical = cross(right, normal);
    const roll = evaluate(raw.roll ?? 0),
      angle = raw.angle ?? Math.min(outer, 89.9),
      offset = evaluate(raw.offset ?? [0, 0]),
      repeat = raw.repeat ?? [1, 1];
    check(
      Number.isFinite(roll) &&
        Number.isFinite(angle) &&
        angle >= 0.01 &&
        angle < 90 &&
        Array.isArray(offset) &&
        offset.length === 2 &&
        offset.every(Number.isFinite) &&
        Array.isArray(repeat) &&
        repeat.length === 2 &&
        repeat.every(n => Number.isFinite(n) && n > 0),
      'invalid angle, roll or UV transform'
    );
    const rotation=P.orientation({roll,angle});
    const uv=right.map((n,i)=>P.rotateUV(rotation,{width:image.width,height:image.height},n,vertical[i]));
    const u=uv.map(axis=>axis.u),v=uv.map(axis=>axis.v);
    return {
      image,
      animated: !!raw[geometricKey],
      u,
      v,
      wrap: !!raw.wrap,
      offset: offset.slice(),
      repeat: repeat.slice(),
      sample(toLight, forward, out = [0, 0, 0]) {
        if (forward <= 0) {
          out.fill(0);
          return out;
        }
        const q=I.project(point(toLight),point(u),point(v),forward,repeat[0],repeat[1],offset[0],offset[1],!!raw.wrap);
        if(!q.z){out.fill(0);return out;}
        return sample(image,q.x,q.y,out);
      }
    };
  }
  function pattern({
    width = 64,
    height = 64,
    pattern = 'stripes',
    color = '#ffffff',
    background = '#000000',
    frequency = 6,
    thickness = 0.4,
    phase = 0,
    colors,
    ...projection
  } = {}) {
    check(
      Number.isSafeInteger(width) &&
        Number.isSafeInteger(height) &&
        width > 0 &&
        height > 0 &&
        width * height <= 1048576 &&
        Number.isFinite(frequency) &&
        frequency > 0 &&
        Number.isFinite(thickness) &&
        thickness > 0 &&
        thickness < 1 &&
        Number.isFinite(phase),
      'invalid pattern dimensions or parameters'
    );
    const parse = s => {
      check(typeof s === 'string' && /^#[0-9a-f]{6}$/i.test(s), 'colors need #rrggbb');
      return [1, 3, 5].map(i => parseInt(s.slice(i, i + 2), 16));
    };
    const ink = parse(color),
      paper = parse(background),
      palette = colors?.map(parse),
      rgba = new Uint8Array(width * height * 4);
    const kind=['stripes','checker','rings','rosette','window','stainedGlass'].indexOf(pattern);
    check(kind>=0,'unknown pattern');
    const swatches=palette?.map(point)??[];
    for(let start=0;start<width*height;start+=256){
      rgba.set(I.pattern(kind,width,height,start,Math.min(256,width*height-start),frequency,thickness,phase,
        point(ink),point(paper),swatches),start*4);
    }
    const result = { ...projection, width, height, rgba };
    Object.defineProperty(result, 'toJSON', {
      value: () => ({ ...projection, width, height, rgba: Array.from(rgba) })
    });
    return result;
  }
  function invalidate(raw){
    cache.delete(raw);
    // Original renderer closures can have cached the same raster.
    legacy.invalidate(raw);
  }
  return {prepare,sample,projection,pattern,invalidate};
}
