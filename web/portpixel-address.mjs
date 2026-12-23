import {numberValue as num} from './numeric-values.mjs';

export function installAddress({ink,provide},{size,tuple,bounded,raster}){
  const I=ink('portpixel_address');
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const unit = n => n > 0 && n <= 4096 && Number.isFinite(n);
  function check(spec, keys) {
    if (!record(spec) || Object.keys(spec).some(key => key !== 'type' && !keys.includes(key)))
      throw new TypeError('Invalid texture transform settings');
  }

  function rotate(spec, width, height, time) {
    check(spec, ['turns', 'rate', 'pivot']);
    const { turns = 0, rate = 0, pivot = [.5, .5] } = spec;
    if (!bounded(turns) || !bounded(rate) || !tuple(pivot, 2, bounded)) throw new RangeError('Invalid texture rotation');
    return I.rotation(...pivot,turns,rate,time);
  }

  function zoom(spec) {
    check(spec, ['scale', 'pivot']);
    const { scale = 1, pivot = [.5, .5] } = spec;
    const factor = Array.isArray(scale) ? scale : [scale, scale];
    if (!tuple(factor, 2, unit) || !tuple(pivot, 2, bounded)) throw new RangeError('Invalid texture zoom');
    return I.zoom(...pivot,...factor);
  }

  function tunnel(spec, width, height, time) {
    check(spec, ['center', 'depth', 'inner', 'outer', 'turns', 'spinRate', 'scroll', 'travelRate', 'clockwise']);
    const { center = [.5, .5], depth = .25, inner = .02, outer = Infinity, turns = 0, spinRate = 0,
      scroll = 0, travelRate = 0, clockwise = true } = spec;
    if (!tuple(center, 2, bounded) || !unit(depth) || !unit(inner) ||
        (spec.outer !== undefined && !unit(outer)) || outer <= inner ||
        ![turns, spinRate, scroll, travelRate].every(bounded) || typeof clockwise !== 'boolean')
      throw new RangeError('Invalid polar tunnel mapping');
    return I.tunnel(...center,depth,inner,outer,turns,spinRate,scroll,travelRate,clockwise,time);
  }

  function rows(spec, width, height, time) {
    check(spec, ['schedule']);
    const { schedule = [] } = spec;
    const entries=typeof schedule==='function'?schedule({width,height,time})??[]:schedule;
    const changes=registerChanges(entries);
    return I.rows(I.registers(changes,height));
  }
  const types = { rotate, zoom, tunnel, rows };
  function addressField({ width, height, transforms = [], time = 0 } = {}) {
    size(width, height);
    if (!Array.isArray(transforms) || transforms.length > 32 || width * height * transforms.length > 32e6 || !bounded(time))
      throw new RangeError('Texture transform program exceeds its work budget or time range');
    const steps = Array.from(transforms, spec => {
      if (!Object.hasOwn(types, spec?.type)) throw new TypeError('Unknown texture transform: ' + spec?.type);
      return types[spec.type](spec, width, height, time);
    });
    const data=new Float32Array(width*height*3);
    for(let p=0;p<width*height;p+=4096){
      const block=I.batch(steps,width,height,p,Math.min(4096,width*height-p)).map(num);
      if(!block.every(bounded))throw new RangeError('UV field produced a nonfinite or out-of-range coordinate');
      data.set(block,3*p);
    }
    return raster(width,height,3,data);
  }
  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'addressField',addressField);
  provide(prefix+'operations.warp%2Eaddress.run',({width,height,transforms,options},{time})=>
    ({value:addressField({width,height,transforms,time:options.time??time})}));
}

export function registerChanges(entries,paletteSize=0,color){
  const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
  const pair = (value, min, max) => Array.isArray(value) && value.length === 2 &&
    Array.from(value).every(n => integer(n, min, max));
    if (!Array.isArray(entries) || entries.length > 1024)
      throw new TypeError('Raster schedule needs an array of up to 1024 entries');
    let previous = -1;
    const changes=Array.from(entries, entry => {
      if (!entry || Object.getPrototypeOf(entry) !== Object.prototype ||
          Object.keys(entry).some(key => !['row', 'offset', 'pixelScale', 'palette'].includes(key)))
        throw new TypeError('Invalid raster schedule entry');
      const { row, offset, pixelScale, palette: writes } = entry;
      if (!integer(row, 0, 65536) || row <= previous || offset === undefined && pixelScale === undefined && writes === undefined)
        throw new RangeError('Raster schedule needs strictly increasing nonnegative rows with register writes');
      if (offset !== undefined && !pair(offset, -65536, 65536) ||
          pixelScale !== undefined && !pair(pixelScale, 1, 1024))
        throw new RangeError('Raster schedule needs integer XY offsets and positive XY pixel sizes');
      previous = row;
      if(writes!==undefined&&(!paletteSize||!Array.isArray(writes)||!writes.length||writes.length>paletteSize))
        throw new RangeError('Raster schedule palette writes need an indexed palette and a list of slots');
      const seen=new Set();
      const edits=Array.from(writes??[],write=>{
        if(!Array.isArray(write)||write.length!==2||!integer(write[0],0,paletteSize-1)||seen.has(write[0]))
          throw new RangeError('Raster schedule palette writes need distinct in-range slots');
        seen.add(write[0]);
        return {slot:write[0],color:color(write[1])};
      });
      return {row,offset:offset?.slice()??[],scale:pixelScale?.slice()??[],writes:edits};
    });
    return changes;
}
