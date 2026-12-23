import {axes,point} from './geometry-values.mjs';
export function rasterGraph(I,load){
  function pack(Type,mode,data,channels,confidence,validity,threshold=0){
    const pixels=data.length/channels,output=new Type(pixels*4);
    const slice=(source,start,end)=>source?.subarray?.(start,end)??source?.slice(start,end)??[];
    for(let p=0;p<pixels;p+=4096){
      const end=p+4096;
      output.set(I.pack(mode,slice(data,p*channels,end*channels),channels,
        slice(confidence,p,end),slice(validity,p,end),threshold),p*4);
    }
    return output;
  }
  function motionRaster(node, sources, width, height) {
    const { name, confidence, valid, minConfidence } = node.motion;
    function read(key) {
      if (key === undefined) return null;
      if (!sources || !Object.hasOwn(sources, key)) throw new RangeError('Missing render graph raster slot: ' + key);
      return sources[key];
    }
    return raw(read(name), { width, height, confidence: read(confidence), valid: read(valid), minConfidence });
  }

  function addressRaster(node, sources, width, height) {
    const name = node.addressSlot;
    if (!sources || !Object.hasOwn(sources, name)) throw new RangeError('Missing render graph raster slot: ' + name);
    return address(sources[name], width, height);
  }

  function indexedSchedule(node, sources, packet) {
    const name = node.indices;
    if (!sources || !Object.hasOwn(sources, name)) throw new RangeError('Missing render graph raster slot: ' + name);
    return indexed(sources[name], packet.paletteSize);
  }

  function plane(source, width, height, channels, min, max, label) {
    const data = source?.data;
    if (source?.width !== width || source.height !== height || (source.channels ?? channels) !== channels ||
        (!Array.isArray(data) && !ArrayBuffer.isView(data)) || data.length !== width * height * channels)
      throw new RangeError(label + ' needs ' + channels + ' aligned channel(s)');
    for (let i = 0; i < data.length; i++) {
      const n = data[i];
      if (!Number.isFinite(n) || n < min || n > max)
        throw new RangeError(label + ' needs finite samples in [' + min + ', ' + max + ']');
    }
    return data;
  }

  function raw(source, { width, height, confidence, valid, minConfidence = 0 }) {
    if (source == null) return null;
    if (width * height > 1048576) throw new RangeError('Raw motion exceeds its pixel budget');
    const vectors = plane(source, width, height, 2, -16384, 16384, 'Raw motion');
    const likelihood = confidence == null ? null : plane(confidence, width, height, 1, 0, 1, 'Motion confidence');
    const validity = valid == null ? null : plane(valid, width, height, 1, 0, 255, 'Motion validity');
    const packed = pack(Float32Array,0,vectors,2,likelihood,validity,minConfidence);
    return packed;
  }

  function address(source, width, height) {
    const data = source?.data, channels = source?.channels ?? (data?.length / (width * height));
    if (source?.width !== width || source.height !== height || width * height > 1048576 ||
        ![2, 3].includes(channels) || (!Array.isArray(data) && !ArrayBuffer.isView(data)) ||
        data.length !== width * height * channels)
      throw new RangeError('Texture address field needs 2 or 3 aligned channels within its pixel budget');
    for (let from = 0; from < data.length; from += channels) {
      const u = data[from], v = data[from + 1], coverage = channels === 3 ? data[from + 2] : 1;
      if (!Number.isFinite(u) || Math.abs(u) > 16384 || !Number.isFinite(v) || Math.abs(v) > 16384 ||
          !Number.isFinite(coverage) || coverage < 0 || coverage > 1)
        throw new RangeError('Invalid texture address coordinate or coverage');
    }
    return pack(Float32Array,1,data,channels);
  }

  const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
  const pair = (value, min, max) => Array.isArray(value) && value.length === 2 &&
    Array.from(value).every(n => integer(n, min, max));
  function color(value) {
    if (typeof value !== 'string') throw new TypeError('Raster schedule colors need hex RGB or RGBA');
    if(!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value))
      throw new TypeError('Drawing color must be #rrggbb or #rrggbbaa');
    const rgba=value.slice(1).match(/../g).map(pair=>parseInt(pair,16));
    return rgba.length===3?[...rgba,255]:rgba;
  }

  function entries(schedule, paletteSize) {
    if (!Array.isArray(schedule) || schedule.length > 1024)
      throw new TypeError('Raster schedule needs an array of up to 1024 entries');
    let previous = -1, paletteRow = 0;
    return Array.from(schedule, entry => {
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
      let edits;
      if (writes !== undefined) {
        if (!paletteSize || !Array.isArray(writes) || writes.length < 1 || writes.length > paletteSize)
          throw new RangeError('Raster schedule palette writes need an indexed palette and a list of slots');
        const seen = new Set();
        edits = Array.from(writes, write => {
          if (!Array.isArray(write) || write.length !== 2 || !integer(write[0], 0, paletteSize - 1) || seen.has(write[0]))
            throw new RangeError('Raster schedule palette writes need distinct in-range slots');
          seen.add(write[0]);
          return [write[0] * 4, color(write[1])];
        });
        paletteRow++;
      }
      return { row, offset: offset?.slice(), pixelScale: pixelScale?.slice(), paletteRow, edits };
    });
  }

  function palettes(rows, base, groups, time) {
    if (!base) return new Uint8Array(0);
    const step = base.length, data = new Uint8Array(step * ((rows.at(-1)?.paletteRow ?? 0) + 1));
    data.set(base);
    for(const {indices,period,direction,phase} of groups){
      const rotated=I.cycle(indices,period,direction,phase,time);
      rotated.forEach((source,i)=>data.set(base.subarray(source*4,source*4+4),indices[i]*4));
    }
    for (const { paletteRow, edits } of rows) if (edits) {
      const at = paletteRow * step;
      data.copyWithin(at, at - step, at);
      for (const [offset, rgba] of edits) data.set(rgba, at + offset);
    }
    return data;
  }

  function scheduleTable(plan, width, height, time = 0) {
    const { program, base, paletteSize, groups, staticColors } = plan;
    const rows = typeof program === 'function' ? entries(program({ width, height, time }) ?? [], paletteSize) : program;
    const paletteData = staticColors ?? palettes(rows, base, groups, time);
    const registers=Float32Array.from(I.registers(rows.map(row=>({row:row.row,offset:row.offset??[],
      scale:row.pixelScale??[],bank:row.paletteRow})),height));
    return { registers, paletteSize, paletteData };
  }

  function indexed(source, slots) {
    const { width: w, height: h, data, channels = data?.length / (w * h) } = source ?? {};
    if (!integer(w, 1, 8192) || !integer(h, 1, 8192) || w * h > 1048576 ||
        ![1, 2].includes(channels) || (!Array.isArray(data) && !ArrayBuffer.isView(data)) ||
        data.length !== w * h * channels)
      throw new RangeError('Raster schedule indices need a bounded one- or two-channel raster');
    for (let p = 0, from = 0; p < w * h; p++, from += channels) {
      const index = data[from], alpha = channels === 2 ? data[from + 1] : 255;
      if (!integer(index, -1, slots - 1) || !integer(alpha, 0, 255))
        throw new RangeError('Raster schedule indices or coverage are out of range');
    }
    const packed=pack(Uint8Array,2,data,channels);
    return { w, h, data: packed };
  }

  const finite = Number.isFinite;
  const xy = at => Array.isArray(at) && at.length === 2 && finite(at[0]) && finite(at[1]);
  function windowFrame(window, context) {
    const { camera, width, height, time, world } = context;
    const resolve=load('KIT.annotations.anchor');
    const cues=Array.from(window.cues),slot=I.cue(cues.map(pair=>pair[0]),Number(time));
    const source=slot?cues[slot-1][1]:window.source;
    let matrix,offset;
    function project(at){
      if(!camera || !at || at.length!==3 || !Array.from(at).every(finite))return null;
      const {view:v,tangent,aspect,ortho,clipNear=.4,clipFar=400}=camera;
      if(!matrix){
        if(!(v?.length===16 && finite(tangent) && tangent>0 && finite(aspect) && aspect>0 &&
          finite(clipNear) && clipNear>0 && clipFar>clipNear))throw new TypeError('World drawing needs a renderer camera');
        matrix=axes([v[0],v[4],v[8],v[1],v[5],v[9],v[2],v[6],v[10]]);
        offset=point([v[12],v[13],v[14]]);
      }
      const screen=I.project(matrix,offset,point(at),width,height,tangent,aspect,clipNear,clipFar,!!ortho);
      return screen.length?screen:null;
    }
    const ctx = { world, time, sceneTime: context.sceneTime ?? world?.lookSnapshot?.time ?? time,
      width, height, camera, source, project };
    function locate(value) {
      const at = typeof value === 'function' ? value(ctx) : value;
      if (xy(at)) return at;
      return project(at && typeof at === 'object' && !Array.isArray(at) && !ArrayBuffer.isView(at) ?
        resolve?.(at, ctx) : at);
    }
    const pin = locate(window.at);
    if (!pin) return null;
    function place({ at, offset, size }) {
      const center = at === undefined ? pin : locate(at);
      if (!center) return null;
      return I.place(center,offset,size,!!window.linear);
    }
    const crop = place(window.crop), dest = place(window.place);
    if (!crop || !dest) return null;
    const line=I.line(pin,dest,!!window.linear);
    const leader=I.leader(line,window.ink?.leaderWidth??0);
    return { source, crop, dest, line, leader, ink: window.ink, linear: window.linear };
  }

  return {motionRaster,addressRaster,indexedSchedule,scheduleTable,windowFrame};
}
