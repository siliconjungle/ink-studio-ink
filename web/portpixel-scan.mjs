import {numberValue as num} from './numeric-values.mjs';
const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const record=v=>v!==null&&typeof v==='object'&&[null,Object.prototype].includes(Object.getPrototypeOf(v));

export function installScan({ink,provide},{view,size,tuple,bounded,sample,raster}){
  const I=ink('portpixel_scan');
  function prepare(keys, height) {
    if (!Array.isArray(keys) || keys.length > 4096) throw new TypeError('Scanline deformation needs a bounded key list');
    let previous = -1;
    const curve = Array.from(keys, key => {
      if (!record(key) || Object.keys(key).some(name => !['row', 'offset', 'scale'].includes(name)))
        throw new TypeError('Invalid scanline deformation key');
      const { row, offset = [0, 0], scale = 1 } = key;
      if (!int(row, 0, height) || row <= previous || !tuple(offset, 2, n => bounded(n) && Math.abs(n) <= 8192) ||
          !Number.isFinite(scale) || scale < 1 / 16 || scale > 16)
        throw new RangeError('Scanline keys need increasing source rows, bounded XY offsets and positive scale');
      previous = row;
      return I.key(row,...offset,scale);
    });
    const keysOut=I.curve(curve,height);
    if(!keysOut.length)throw new RangeError('Scanline vertical offsets must keep the destination rows strictly increasing');
    return keysOut;
  }

  function scanlines(source, { rows = [], wave = {}, pivot, pin = false, padding = [0, 0, 0, 0],
    horizontal = 'linear', filter = 'nearest', time = 0, anchors = {}, maps = {} } = {}) {
    const { width: w, height: h } = view(source);
    const center = pivot ?? source.pivot ?? I.center(w,h);
    if (!tuple(center, 2, bounded) || !tuple(padding, 4, n => int(n, 0, 8192)) || typeof pin !== 'boolean' ||
        !['linear', 'step'].includes(horizontal) || !bounded(time) || !['nearest', 'linear'].includes(filter) ||
        !record(wave) || Object.keys(wave).some(key => !['amplitude', 'period', 'rate', 'phase'].includes(key)))
      throw new TypeError('Invalid scanline deformation registration, filter, clock or wave');
    const { amplitude = 0, period = 32, rate = 0, phase = 0 } = wave;
    if (!bounded(amplitude) || Math.abs(amplitude) > 8192 || !bounded(period) || period < 1 / 256 ||
        !bounded(rate) || !bounded(phase)) throw new RangeError('Scanline wave needs finite controls and a positive row period');
    const {width,height}=size(...I.padded(w,h,...padding));
    if (!record(anchors) || Object.keys(anchors).length > 8192 || !Object.entries(anchors).every(([name, point]) =>
      name.trim() && tuple(point, 2, bounded)) || !record(maps) || Object.keys(maps).length > 8 ||
      width * height * (1 + Object.keys(maps).length) > 8e6)
      throw new RangeError('Scanline deformation needs bounded named anchors and aligned maps');
    const planes = Object.entries(maps).map(([name, input]) => {
      const read = view(input);
      if (read.width !== w || read.height !== h) throw new RangeError('Registered scanline map must match the source: ' + name);
      return [name, read];
    });

    const curve=prepare(rows,h),mode=I.wave(amplitude,period,phase,rate,time,horizontal==='step',center[0]);
    const shift=I.shift(curve,mode,center[1],padding[0],padding[1],pin);
    const output=point=>I.output(curve,mode,shift,...point).map(num);
    const outputPivot=output(center);
    const registered=Object.fromEntries(Object.entries(anchors).map(([name,p])=>[name,output(p)]));
    const field=raster(width,height,3,new Float32Array(width*height*3));
    for(let y=0;y<height;y++){
      const block=I.row(I.address(curve,mode,shift,y),width,w,h,center[0],shift.x).map(num);
      if(!block.every(bounded))throw new RangeError('UV field produced a nonfinite or out-of-range coordinate');
      field.data.set(block,y*width*3);
    }
    const value = { ...sample(source, field, { filter, edge: 'transparent' }), pivot: outputPivot };
    const remapped = Object.fromEntries(planes.map(([name, input]) => {
      const { data, channels } = input;
      const Type = data instanceof Uint8Array ? Uint8Array : ArrayBuffer.isView(data) ? data.constructor : Float64Array;
      const samples = new Type(width * height * channels);
      for (let i = 0, to = 0; i < field.data.length; i += 3, to += channels) {
        const index=I.source_pixel(field.data[i],field.data[i+1],field.data[i+2],w,h);
        if(index<0)continue;
        const from=index*channels;
        for (let c = 0; c < channels; c++) samples[to + c] = data[from + c];
      }
      return [name, { width, height, channels, data: samples, pivot: outputPivot.slice() }];
    }));
    return { value, field, anchors: registered, maps: remapped };
  }

  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'scanlines',scanlines);
  provide(prefix+'operations.warp%2Escanlines.run',({source,anchors,maps,options},{time})=>
    scanlines(source,{time,...options,anchors,maps}));
}
