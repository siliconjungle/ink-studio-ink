import {integer} from './portgraph-abi.mjs';
import {plain as record} from './portgraph-tracks.mjs';

// Binary transport is the same portable little-endian format used by the
// capture service. No decoded storage is ever returned by reference.
export function visualSample(K,T,frameIndex) {
  const format='ink-studio/visual-sample',version=1,maxFrames=512,maxBytes=64*1024*1024;
  const rasterOf = (width, height, channels, data) => ({ width, height, channels, data });

  function frameRate(input) {
    const [n, d] = T.read(input).map(Number);
    if (!integer(n, 1, Number.MAX_SAFE_INTEGER) || !integer(d, 1, Number.MAX_SAFE_INTEGER) || T.seconds([n,d]) < .01 || T.seconds([n,d]) > 1000)
      throw new RangeError('Visual sample needs a portable frame rate from 0.01 to 1000');
    return Object.freeze({ numerator: n, denominator: d });
  }
  function size(width, height) {
    if (!integer(width, 1, 8192) || !integer(height, 1, 8192) || width * height > 1048576)
      throw new RangeError('Visual sample dimensions exceed the pixel budget');
  }
  function unpack(text, length) {
    if (typeof text !== 'string' || text.length !== 4 * Math.ceil(length / 3))
      throw new TypeError('Visual sample buffer has the wrong encoded length');
    const binary = atob(text);
    if (binary.length !== length) throw new TypeError('Visual sample buffer length does not match its grid');
    return Uint8Array.from(binary, char => char.charCodeAt(0));
  }
  function unpackNumbers(text, length) {
    const view = new DataView(unpack(text, length * 8).buffer);
    const numbers = new Float64Array(length);
    for (let i = 0; i < length; i++) {
      numbers[i] = view.getFloat64(i * 8, true);
      if (!Number.isFinite(numbers[i])) throw new TypeError('Visual sample contains a non-finite channel');
    }
    return numbers;
  }
  function compile(source) {
    const { format: kind, version: revision, width, height, fps, startFrame, origin, region, frames } = source ?? {};
    if (kind !== format || revision !== version || !integer(startFrame, 0, 1000000000) ||
        !Array.isArray(origin) || origin.length !== 2 || !Array.from(origin).every(n => integer(n, 0, 8191)) ||
        (region !== undefined && !integer(region, 1, 0xffffffff)) ||
        !Array.isArray(frames) || !integer(frames.length, 1, maxFrames) || K.sourceFrame(startFrame,frames.length-1)>1000000000)
      throw new TypeError('Expected an ink-studio/visual-sample version 1 with a bounded frame span');
    size(width, height);
    const rate = frameRate(fps), period = T.div(T.read(1), T.read(rate)), offset = origin.slice(), layout = K.visualLayout({width,height,first:startFrame,count:frames.length});
    const {pixels}=layout;
    let bytes = 0;
    const storage = Array.from(frames, frame => {
      if (!record(frame) || (frame.raw !== undefined && (!record(frame.raw) || !integer(frame.raw.channels, 1, 4) ||
          (frame.raw.colorSpace !== undefined && frame.raw.colorSpace !== 'srgb-linear'))) ||
          (frame.depth === undefined) !== (frame.depthValid === undefined) ||
          (frame.motion === undefined) !== (frame.motionValid === undefined))
        throw new TypeError('Visual sample has an invalid frame or auxiliary plane');
      bytes += K.measure(pixels, frame.raw?.channels ?? 0, frame.depth !== undefined, frame.motion !== undefined);
      if (bytes > maxBytes) throw new RangeError('Visual sample exceeds its byte budget');
      return frame;
    }).map(({ rgba, raw, depth, depthValid, motion, motionValid }) => ({
      rgba: unpack(rgba, layout.bytes),
      ...(raw && { raw: { channels: raw.channels, colorSpace: raw.colorSpace, data: unpackNumbers(raw.samples, pixels * raw.channels) } }),
      ...(depth !== undefined && { depth: unpackNumbers(depth, pixels), depthValid: unpack(depthValid, pixels) }),
      ...(motion !== undefined && { motion: unpackNumbers(motion, pixels * 2), motionValid: unpack(motionValid, pixels) })
    }));
    function sample(time, options = {}, take) {
      const { time: override, phase = 0, ...timing } = options;
      const exact = take !== undefined && override == null ? T.requireFrame(take).start : undefined;
      const { index, time: localTime } = frameIndex(storage.length, override ?? time,
        { ...timing, first: 0, end: storage.length, fps: rate, phase }, exact);
      const { rgba, raw, depth, depthValid, motion, motionValid } = storage[index];
      const read = (samples, channels) => samples ? rasterOf(width, height, channels, samples.slice()) : null;
      const value = read(rgba, 4), sourceFrame = K.sourceFrame(startFrame,index);
      const data = raw ? read(raw.data, raw.channels) : read(rgba, 4);
      if (raw?.colorSpace) data.colorSpace = raw.colorSpace;
      return { value, data,
        depth: read(depth, 1), depthValid: read(depthValid, 1), motion: read(motion, 2), motionValid: read(motionValid, 1),
        frame: index, info: { localTime, sourceFrame, sourceTime: T.seconds(T.mul(period, T.read(sourceFrame))),
          origin: offset.slice(), ...(region !== undefined && { region }) } };
    }
    return Object.freeze({ sample });
  }

  return function instantiate(){
    let prior,clip;
    return ({source,options},{time,take})=>{
      if(source!==prior){clip=compile(source);prior=source;}
      return clip.sample(time,options,take);
    };
  };
}
