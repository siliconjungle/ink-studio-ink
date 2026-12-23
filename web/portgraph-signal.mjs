// Generated from kit/par-animate-signal-loss.js by scripts/raising/portgraph.mjs.
import {numberValue} from './numeric-values.mjs';

export function signalSession(K,load,settings){
  const P=load('KIT.procedural');
  const display = P.graphTypes.validator('displayRaster'), record = P.graphTypes.validator('record');
  const fields = ['loseBelow', 'lockAbove', 'lossFrames', 'lockFrames', 'blendSeconds', 'trackId'];
  const unit = n => Number.isFinite(n) && n >= 0 && n <= 1;
  const count = n => Number.isSafeInteger(n) && n >= 1 && n <= 120;

  function checkImage(image) {
    if (image != null && (!display(image) || image.width > 8192 || image.height > 8192 ||
        image.width * image.height > 1048576))
      throw new RangeError('Signal recovery needs bounded display rasters');
  }

  function crossfade(held, live, mix) {
    const data = new Uint8Array(live.data.length);
    // Keep ABI buffers bounded even on a full-size signal.
    for(let i=0;i<data.length;i+=16384){
      const chunk=image=>Array.from(image.data.subarray(i,i+16384));
      data.set(K.fade(chunk(held),chunk(live),mix),i);
    }
    return { ...live, data };
  }

  function create(options = {}) {
    if (!record(options) || Object.keys(options).some(key => !fields.includes(key)))
      throw new TypeError('Invalid signal recovery settings');
    const { loseBelow = .4, lockAbove = .65, lossFrames = 2, lockFrames = 3, blendSeconds = .2, trackId } = options;
    if (!unit(loseBelow) || !unit(lockAbove) || lockAbove < loseBelow || !count(lossFrames) || !count(lockFrames) ||
        !Number.isFinite(blendSeconds) || blendSeconds < 0 || blendSeconds > 60 ||
        (trackId !== undefined && (!Number.isSafeInteger(trackId) || trackId < 1 || trackId > 0xffffffff)))
      throw new RangeError('Invalid signal thresholds, frame counts, blend duration or track ID');
    let prior;

    function snapshot({ image, status, events }) {
      return {
        value: image && { ...image, data: image.data.slice(), ...(image.pivot && { pivot: image.pivot.slice() }) },
        status, events
      };
    }

    function sample(source, time, { available = true, quality = 1, tracks = [], fallback = null, reset = false } = {}) {
      if (!Number.isFinite(time) || typeof available !== 'boolean' || !unit(quality) || typeof reset !== 'boolean' ||
          !Array.isArray(tracks) || tracks.length > 128)
        throw new TypeError('Signal recovery needs finite time, unit quality, boolean flags and up to 128 tracks');
      checkImage(source);
      checkImage(fallback);
      if (source != null && fallback != null && (source.width !== fallback.width || source.height !== fallback.height))
        throw new RangeError('Signal fallback must match the source dimensions');
      const track = trackId === undefined ? undefined : tracks.find(item => item?.id === trackId);
      if (track && !unit(track.confidence)) throw new RangeError('Tracked signal confidence must be in [0, 1]');
      const grid=source??fallback;
      const changedGrid=!!(grid&&prior?.width&&(grid.width!==prior.width||grid.height!==prior.height));
      const mode=K.signalHistory(reset,time<prior?.time,changedGrid,time===prior?.time);
      if(mode===2)return snapshot(prior);
      const previous=mode===1?prior:undefined,stream=previous;
      const width = grid?.width ?? stream?.width, height = grid?.height ?? stream?.height;
      const start=previous?.blendAt??time,from=previous?.status.stage;
      const state=K.signal({from:from??'',source:source!=null,available,tracked:trackId===undefined||track!==undefined,
        good:previous?.good!=null,fallback:fallback!=null,grid:!!width,quality,track:track?.confidence??1,
        lose:loseBelow,lock:lockAbove,loss:lossFrames,stable:lockFrames,misses:previous?.status.misses??0,
        confirmations:previous?.status.confirmations??0,duration:blendSeconds,time,start,since:previous?.status.since??time});
      const {stage,misses,confirmations,changed,hasSignal}=state,blendAt=state.blending?start:undefined;
      const mix=numberValue(state.mix),confidence=numberValue(state.quality),since=numberValue(state.since);
      let good=previous?.good??null,lastUsableTime=previous?.status.lastUsableTime??null,image=null;
      const rgba=img=>load('KIT.procedural.raster.rgba')(img);
      switch(state.surface){
        case 'live':image=good=rgba(source);lastUsableTime=time;break;
        case 'held':image=good;break;
        case 'fallback':image=rgba(fallback);break;
        case 'canvas':image=load('KIT.procedural.raster.canvas')({width,height});break;
      }
      if(state.fade)image=crossfade(image,rgba(source),mix);

      const status = Object.freeze({ stage, since, quality: confidence, hasSignal, misses, confirmations, mix, lastUsableTime,
        ...(trackId !== undefined && { trackId }) });
      const events = Object.freeze(changed ? [Object.freeze({ type: stage, from: from ?? null, time })] : []);
      prior = { time, width, height, good, image, status, events, blendAt };
      return snapshot(prior);
    }

    return Object.freeze({ sample, clear() { prior = undefined; } });
  }
  return create(settings);
}
