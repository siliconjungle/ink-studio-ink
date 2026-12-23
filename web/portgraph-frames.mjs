import {all,integer,record as object} from './portgraph-abi.mjs';
import {mouthCels} from './portgraph-mouth.mjs';
const record=v=>object(v)&&[null,Object.prototype].includes(Object.getPrototypeOf(v));
const tuple=(v,n,test=Number.isFinite)=>Array.isArray(v)&&v.length===n&&all(v,test);
const byte=v=>v instanceof Uint8Array||v instanceof Uint8ClampedArray;
const coordinate=v=>integer(v,-2147483648,2147483647);
// Retain the pinned asset ABI, including snapshot isolation and symbol identity.
// Resolve exact take times and optional fragment clocks after the linker runs.
export function layeredAssets(K, bind, load, validRaster, tvStatic) {
  function view(source){
    if(!validRaster(source)||source.width>8192||source.height>8192||source.width*source.height>4e6)
      throw new RangeError('Pixel effects need a bounded raster of at most four million pixels');
    const {data,width,height}=source;
    return {data:ArrayBuffer.isView(data)?data:Float64Array.from(data),width,height,
      channels:source.channels??K.channels(data.length,width,height)};
  }
  function checkPivot(source){
    if(source.pivot!==undefined&&!tuple(source.pivot,2))throw new TypeError('Raster pivot needs two finite coordinates');
  }
  function substitute({source,banks={},options:{blocks=[],mask,maskChannel='luma',maskThreshold=128}}){
    const base=view(source),{width,height,data,channels}=base;
    checkPivot(source);
    if(!record(banks)||!Array.isArray(blocks)||blocks.length>4096||!Number.isFinite(maskThreshold))
      throw new RangeError('Block substitutions need named banks, up to 4096 blocks, and a finite mask threshold');
    let gate,lane=0;
    if(mask!==undefined){
      if(mask?.width!==width||mask?.height!==height)throw new RangeError('Block substitution mask must align to the source');
      gate=view(mask);
      checkPivot(mask);
      const n=gate.channels,key=maskChannel??([2,4].includes(n)?'alpha':'luma');
      const index=Number.isInteger(key)&&key>=0&&key<n?key:-1;
      if(index<0&&!['alpha','r','g','b','luma'].includes(key))throw new RangeError('Unknown or unavailable raster channel '+key);
      lane=K.maskLane(n,String(key),index);
    }
    let visits=0,bytes=byte(data);
    const donors=new Map([[undefined,base]]),placements=[];
    for(const block of blocks){
      if(!record(block)||!tuple(block.rect,4,coordinate))throw new TypeError('Block substitution needs an integer rectangle');
      const {rect,from=rect.slice(0,2),bank}=block;
      if(!tuple(from,2,coordinate)||rect[2]<=0||rect[3]<=0)
        throw new RangeError('Block substitution needs a positive size and integer source origin');
      if(!donors.has(bank)){
        if(!bank||typeof bank!=='string'||!Object.hasOwn(banks,bank))throw new RangeError('Unknown block substitution bank '+String(bank));
        const donor=view(banks[bank]);
        if(donor.channels!==channels)throw new RangeError('Block substitution bank needs matching channel counts');
        donors.set(bank,donor);
      }
      const donor=donors.get(bank),clip=K.clipRect(rect,from,width,height,donor.width,donor.height);
      if(!clip.visits)continue;
      visits+=clip.visits;
      if(visits>64e6)throw new RangeError('Block substitution exceeds its pixel visit budget');
      bytes&&=byte(donor.data);
      placements.push({donor,clip});
    }
    const result=bytes?Uint8Array.from(data):Float64Array.from(data),replaced=new Uint8Array(width*height);
    for(const {donor,clip:{top,bottom,left,right,dx,dy}} of placements){
      const stride=gate?.channels??0;
      for(let y=top;y<bottom;y++){
        const row=gate?gate.data.subarray((y*width+left)*stride,(y*width+right)*stride):[];
        for(const {start,stop,source:at} of K.transfers(width,donor.width,y,left,right,dx,dy,row,stride,lane,maskThreshold)){
          result.set(donor.data.subarray(at*channels,(at+stop-start)*channels),start*channels);
          replaced.fill(255,start,stop);
        }
      }
    }
    return {value:{width,height,channels,data:result,...(source.pivot!==undefined&&{pivot:[...source.pivot]})},
      mask:{width,height,channels:1,data:replaced}};
  }
  bind('operations.fx%2EblockSubstitute.run',({source,banks,options})=>substitute({source,banks,options:{...options}}));
  function scanlines(source,{edits=[]}={}){
    const {width,height,data,channels}=view(source);
    checkPivot(source);
    if(!Array.isArray(edits)||edits.length>4096)throw new TypeError('Scanline edits need an array of up to 4096 ranges');
    const ranges=Array.from(edits,edit=>{
      if(!edit||Object.getPrototypeOf(edit)!==Object.prototype||
        Object.keys(edit).some(k=>!['mode','start','count','source'].includes(k)))throw new TypeError('Invalid scanline edit');
      const {mode,start,count=1,source}=edit;
      if(!['repeat','skip','blank'].includes(mode)||!integer(start,0,65536)||!integer(count,1,65536)||
        source!==undefined&&(mode!=='repeat'||!integer(source,0,65536)))
        throw new RangeError('Scanline edit needs a valid mode, start, count and optional repeat source');
      return {mode,start,count,source:source??-1};
    });
    const addresses=Int32Array.from(K.scanlines(ranges,height)),stride=width*channels;
    const result=byte(data)?new Uint8Array(data.length):new Float64Array(data.length);
    for(const [row,from] of addresses.entries())if(from>=0)
      result.set(data.subarray(from*stride,(from+1)*stride),row*stride);
    return {value:{width,height,channels,data:result,...(source.pivot!==undefined&&{pivot:[...source.pivot]})},
      addresses:{width:1,height,channels:1,data:addresses}};
  }
  bind('operations.fx%2EscanlineRemap.run',({source,options})=>scanlines(source,options));
  bind('operations.fx%2EtvStatic.run',({source,options},{seed,time})=>{
    const {width,height,data,channels}=view(source);
    checkPivot(source);
    const noise=tvStatic({seed,time,...options,width,height}).data;
    const result=new Uint8Array(noise.length),stride=width*channels;
    for(let y=0;y<height;y++){
      const offset=y*width*4;
      const row=K.tileRow(data.subarray(y*stride,(y+1)*stride),channels);
      result.set(K.overlay(row,noise.subarray(offset,offset+row.length)),offset);
    }
    return {value:{width,height,channels:4,data:result,...(source.pivot&&{pivot:source.pivot.slice()})}};
  });
  function trackSequence(frames){
    if(!Array.isArray(frames)||!integer(frames.length,1,8192))throw new RangeError('Region tracking needs 1 to 8192 frames');
    const {width,height}=frames[0]??{};
    if(width*height*frames.length>64e6||!all(frames,f=>f&&f.width===width&&f.height===height))
      throw new RangeError('Region tracking needs same-size frames within its sequence pixel budget');
  }
  const frameIndex=(...args)=>load('KIT.procedural.animationGraph.frameIndex')(...args);
  const makeTracker=settings=>load('KIT.procedural.pixelEffects.createRegionTracker')(settings);
  function observations(frames,{fps=12,contours=false,...settings}={}){
    if(typeof contours!=='boolean')throw new TypeError('Region observation contours must be a boolean');
    trackSequence(frames);
    frameIndex(frames.length,0,{fps});
    const tracker=makeTracker(settings);
    let count=0,vertices=0;
    const rows=K.observations(0,frames.length,Number(fps)).map(({frame,time})=>{
      const {value}=tracker.update(frames[frame],time);
      count+=value.length;
      if(count>262144)throw new RangeError('Region observations exceed the tracking record budget');
      return {time,regions:value.map(({id,center,bounds,confidence,contours:outline})=>{
        if(contours){
          for(const ring of outline)vertices+=ring.points.length;
          if(vertices>262144)throw new RangeError('Region observations exceed the contour vertex budget');
        }
        return {id,center,bounds,confidence,...(contours&&{contours:outline})};
      })};
    });
    return load('KIT.procedural.data.freeze')(rows);
  }
  bind('operations.fx%2EregionObservations.run',({frames,options})=>({value:observations(frames,options)}),true);
  bind('operations.fx%2EtrackRegions.instantiate',()=>{
    let tracker,priorFrames,priorOptions,last=-1,result;
    const run=({frames,options},{time})=>{
      const {fps=12,time:localTime=time,mode,...settings}=options;
      const {index}=frameIndex(frames.length,localTime,{fps,mode});
      if(K.trackingReset(frames!==priorFrames||options!==priorOptions,index,last)){
        trackSequence(frames);
        tracker=makeTracker(settings);
        priorFrames=frames;
        priorOptions=options;
        last=-1;
      }
      for(const {frame,time} of K.observations(last+1,index+1,Number(fps))){
        result={...tracker.update(frames[frame],time),frame};
        last=frame;
      }
      return result;
    };
    run.clear=()=>{tracker=priorFrames=priorOptions=result=undefined;last=-1;};
    return run;
  },true);
  const rasterBrand = Symbol.for('ink-studio.layered-raster');
  const axis = (value, length) => Array.isArray(value) && value.length === length && value.every(Number.isFinite);
  function raster(source = {}) {
    if (source?.[rasterBrand]) return source;
    const { width, height, layers, tags = {}, fps = 12, pivot } = source;
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0 && n <= 4096) ||
        !layers || typeof layers !== 'object' || !Object.keys(layers).length ||
        !Number.isFinite(fps) || fps <= 0 || fps > 240)
      throw new RangeError('Raster assets need finite dimensions, named layers and a positive frame rate');
    function copyPivot(value) {
      if (value === undefined) return;
      if (!axis(value, 2) || !Array.from(value).every(Number.isFinite))
        throw new TypeError('Raster pivot needs two finite pixel coordinates');
      return value.slice();
    }
    const origin = copyPivot(pivot), planes = new Map();
    let budget=K.layerBudget(width,height,0,0,0);
    const {size}=budget;
    for (const [name, definition] of Object.entries(layers)) {
      const { frames, opacity = 1, parent, material, pivot } = definition || {};
      if (!name || !Number.isFinite(opacity) || opacity < 0 || opacity > 1 ||
          !Array.isArray(frames) || !frames.length || frames.length > 512)
        throw new RangeError('Invalid raster layer or pixel budget exceeded: ' + name);
      budget=K.layerBudget(width,height,frames.length,budget.written,budget.frames);
      if(budget.written>64e6)throw new RangeError('Invalid raster layer or pixel budget exceeded: ' + name);
      if ([parent, material].some(value => value !== undefined && (typeof value !== 'string' || !value)))
        throw new TypeError('Raster parent and material references need names: ' + name);
      const images = frames.map(frame => {
        const raw = frame?.data || frame;
        if ((!Array.isArray(raw) && !ArrayBuffer.isView(raw)) || raw.length !== size)
          throw new RangeError('Raster layer frames need matching RGBA data');
        if (!(raw instanceof Uint8Array || raw instanceof Uint8ClampedArray) &&
            !Array.from(raw).every(value => Number.isSafeInteger(value) && value >= 0 && value <= 255))
          throw new RangeError('Raster RGBA channels must be bytes');
        return { data: Uint8Array.from(raw), pivot: copyPivot(frame?.pivot) };
      });
      planes.set(name, { opacity, images, parent, material, pivot: copyPivot(pivot) });
    }
    const frameCount=budget.frames,keys=[...planes.keys()];
    const slots=new Map(keys.map((key,i)=>[key,i+1]));
    const bad=K.invalidLayer(Array.from(planes.values(),({parent})=>parent===undefined?0:slots.get(parent)??keys.length+1));
    if(bad)throw new RangeError('Invalid raster layer hierarchy: '+keys[bad-1]);
    const clips = new Map([['all', { start: 0, end: frameCount, fps, loop: true }]]);
    for (const [name, item] of Object.entries(tags)) {
      const { start, end, fps: rate = fps, loop = true } = item || {};
      if (!name || name === 'all' || !Number.isSafeInteger(start) || !Number.isSafeInteger(end) ||
          start < 0 || end <= start || end > frameCount || !Number.isFinite(rate) || rate <= 0 || typeof loop !== 'boolean')
        throw new RangeError('Raster tag requires an in-range half-open frame range: ' + name);
      clips.set(name, { start, end, fps: rate, loop });
    }
    function getClip(tag) {
      const clip = clips.get(tag);
      if (!clip) throw new RangeError('Unknown raster tag ' + tag);
      return clip;
    }
    function clipInfo(tag = 'all') { return { ...getClip(tag) }; }
    function frameTick(time, clip) {
      if (!Number.isFinite(time)) throw new RangeError('Raster time must be finite');
      return K.frameTick(time, clip.fps);
    }
    function frameAt(time, tag = 'all') {
      const clip = getClip(tag);
      return K.clipFrame(frameTick(time, clip), clip.start, clip.end, clip.loop);
    }
    function layer(name, time = 0, tag = 'all') {
      return layerFrame(name, frameAt(time, tag));
    }
    function layerFrame(name, frame) {
      if (!planes.has(name)) throw new RangeError('Unknown raster layer ' + name);
      const { opacity, images, parent, material, pivot } = planes.get(name);
      const image = images[K.last(frame, images.length)], data = image.data.slice(), at = image.pivot ?? pivot ?? origin;
      if (opacity < 1) for (let i = 0; i < size; i += 65536)
        data.set(K.opacity(data.subarray(i, i + 65536), opacity), i);
      return { width, height, frame, data, ...(at && { pivot: at.slice() }),
        ...(parent !== undefined && { parent }), ...(material !== undefined && { material }) };
    }
    function composite(time = 0, { tag = 'all', layers: names = [...planes.keys()] } = {}) {
      return compositeFrames(frameAt(time, tag), names);
    }
    function compositeFrames(frame, names, partFrames) {
      const data = new Uint8Array(size), sources = [], opacity = [];
      for (const name of names) {
        if (!planes.has(name)) throw new RangeError('Unknown raster layer ' + name);
        const plane = planes.get(name);
        sources.push(plane.images[K.last(partFrames?.get(name) ?? frame, plane.images.length)].data);
        opacity.push(plane.opacity);
      }
      // Bound each transfer to roughly 64K samples, retaining whole pixels.
      const block = Math.max(1, Math.floor(16384 / Math.max(1, sources.length))) * 4;
      for (let start = 0; start < size; start += block) {
        const stop = Math.min(size, start + block);
        const rows = sources.map(bytes => bytes.subarray(start, stop));
        data.set(K.composite(rows, opacity, (stop - start) / 4), start);
      }
      return { width, height, frame, data };
    }
    function spriteDesync({ time = 0, tag = 'all', layers: names = [...planes.keys()], parts = {}, strips = [] } = {}, exact) {
      if (!Array.isArray(names) || !Array.from(names).every(name => planes.has(name)) ||
          !record(parts) || !Array.isArray(strips) || strips.length > 64)
        throw new TypeError('Sprite desync needs named layers and up to 64 strips');
      const clip = getClip(tag), length = K.span(clip.start, clip.end);
      const tick = frameTick(time, clip);
      if (!Number.isSafeInteger(tick) || tick > Number.MAX_SAFE_INTEGER - 2147483647)
        throw new RangeError('Sprite desync time exceeds its frame range');
      const select = position => K.clipFrame(position, clip.start, clip.end, clip.loop);
      let cueCount = 0;
      function timed({ offset, hold, clock }) {
        if (clock !== undefined) {
          if (offset !== undefined || hold !== undefined || !record(clock) ||
              Object.keys(clock).some(key => !['rate', 'phase', 'cues', 'delay', 'reverse', 'mode'].includes(key)))
            throw new TypeError('Sprite fragment clock needs playback settings without a frame hold or offset');
          cueCount += Array.isArray(clock.cues) ? clock.cues.length : 0;
          if (cueCount > 32768) throw new RangeError('Sprite desync exceeds its layer clock cue budget');
          const { phase = 0, mode = clip.loop ? 'loop' : 'hold', ...settings } = clock;
          return K.add(clip.start, load('KIT.procedural.animationGraph.frameIndex')(
            length, time, { ...settings, phase, mode, fps: clip.fps }, exact).index);
        }
        if ((offset !== undefined && (!Number.isSafeInteger(offset) || Math.abs(offset) > 2147483647)) ||
            (hold !== undefined && (offset !== undefined || !Number.isSafeInteger(hold) || hold < 0 || hold >= length)))
          throw new RangeError('Sprite fragment needs a signed frame offset or an in-tag hold frame');
        return K.fragmentTime(tick,clip.start,clip.loop,hold??-1,offset??0,clip.end);
      }
      const base = select(tick), partFrames = new Map();
      for (const [name, part] of Object.entries(parts)) {
        if (!planes.has(name) || !record(part) || Object.keys(part).some(key => !['hold', 'offset', 'clock'].includes(key)))
          throw new TypeError('Invalid sprite fragment ' + name);
        partFrames.set(name, timed(part));
      }
      const stripFrames = [], rects=[];
      for (const strip of strips) {
        if (!record(strip) || Object.keys(strip).some(key => !['rect', 'hold', 'offset', 'clock'].includes(key)) ||
            !Array.isArray(strip.rect) || strip.rect.length !== 4 ||
            !Array.from(strip.rect).every(n => Number.isSafeInteger(n) && n >= -2147483648 && n <= 2147483647) ||
            strip.rect[2] <= 0 || strip.rect[3] <= 0)
          throw new TypeError('Sprite strips need an integer rectangle with positive dimensions');
        const frame = timed(strip);
        stripFrames.push(frame);
        rects.push(strip.rect);
      }
      const {frames:distinct,indices}=K.banks(stripFrames,frameCount);
      if (!K.visitBudget(width,height,names.length,distinct.length))
        throw new RangeError('Sprite desync exceeds its composition visit budget');
      const { data } = compositeFrames(base, names, partFrames);
      let value = { width, height, channels: 4, data, ...(origin && { pivot: origin.slice() }) };
      if (rects.length) {
        const blocks=rects.map((rect,i)=>({rect,bank:String(indices[i])}));
        const banks = Object.fromEntries(distinct.map(frame => [frame, compositeFrames(frame, names)]));
        value = substitute({source:value, banks, options:{blocks}}).value;
      }
      return { value, frames: { base,
        parts: Object.fromEntries(names.map(name => [
          name, K.last(partFrames.get(name) ?? base, planes.get(name).images.length)
        ])),
        strips: stripFrames
      } };
    }
    function snapshot() {
      return {
        width, height, fps, ...(origin && { pivot: origin.slice() }),
        tags: Object.fromEntries([...clips].slice(1).map(([name, clip]) => [name, { ...clip }])),
        layers: Object.fromEntries([...planes].map(([name, { opacity, parent, material, pivot, images }]) => [name, {
          opacity, ...(parent !== undefined && { parent }), ...(material !== undefined && { material }),
          ...(pivot && { pivot: pivot.slice() }),
          frames: images.map(image => ({ data: image.data.slice(), ...(image.pivot && { pivot: image.pivot.slice() }) }))
        }]))
      };
    }
    return Object.freeze({ [rasterBrand]: true, width, height, frameCount, layers: [...planes.keys()], tags: [...clips.keys()],
      clipInfo, frameAt, layer, composite, spriteDesync, snapshot });
  }
  bind('raster', raster);
  bind('operations.raster%2EmouthCels.instantiate',mouthCels(K,load));
  bind('operations.anim%2EspriteDesync.instantiate', () => {
    let previous, asset;
    return ({source, options}, {time, take}) => {
      if (!asset || previous !== source) {
        asset = raster(source);
        previous = source;
      }
      const settings = {...options, time: options.time ?? time};
      const exact = take !== undefined && options.time == null
        ? load('KIT.procedural.takeTime.requireFrame')(take).start : undefined;
      return asset.spriteDesync(settings, exact);
    };
  });
}
