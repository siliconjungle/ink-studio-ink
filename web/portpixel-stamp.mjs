import {stroke} from './portpixel-shape.mjs';

// Keep the pinned Studio argument checks at the dynamic object boundary.
export function installStamps({ink,provide,load}){
  const I=ink('portpixel_stamp'), C=ink('portpixel_clock'), G=ink('portpixel_grade');
  const nullable=slots=>slots.map(id=>id<0?null:id);
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const index = value => Number.isSafeInteger(value) && value >= 0 && value < 0xfffffe;
  const colorString = value => typeof value === 'string' && /^#[a-f\d]{6}$/i.test(value);
  const colorValue = value => index(value) || typeof value === 'string' && value.trim() &&
    (!value.startsWith('#') || colorString(value)) ||
    Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const maxCells = 2 ** 20;
  const id = value => typeof value === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(value);
  const coordinate = n => typeof n === 'number' && Number.isSafeInteger(n * 2) && Math.abs(n) <= 8192;
  const pair = (value, check) => Array.isArray(value) && value.length === 2 && Array.from(value).every(check);
  const signatures = { grid:['step'], axis:['axis'], pivot:[], registration:[] };

  function guides(guides = [], frames) {
    if (!Array.isArray(guides) || guides.length > 256)
      throw new TypeError('Pixel guides need a list of at most 256 entries');
    const names = new Set();
    for (const guide of guides) {
      if (!record(guide) || !Object.hasOwn(signatures,guide.kind) || !id(guide.id) || names.has(guide.id) ||
          guide.frame !== undefined && !frames?.has(guide.frame) ||
          guide.label !== undefined && (typeof guide.label !== 'string' || !guide.label.trim()) ||
          !Object.keys(guide).every(key => ['id','kind','frame','label','at',...signatures[guide.kind]].includes(key)))
        throw new TypeError('Pixel guides need unique IDs, known kinds, and an optional known frame');
      if (guide.kind === 'axis') {
        if (!['x','y'].includes(guide.axis) || !coordinate(guide.at))
          throw new TypeError('An axis guide needs x or y and a native coordinate');
      } else if (guide.kind === 'grid') {
        if (!pair(guide.at,n => coordinate(n) && Number.isInteger(n)) ||
            !pair(guide.step,n => Number.isSafeInteger(n) && n >= 1 && n <= 8192))
          throw new TypeError('A grid guide needs an integer origin and positive integer steps');
      } else if (!pair(guide.at,coordinate)) {
        throw new TypeError('Pivots and registration guides need a pair of native coordinates');
      }
      names.add(guide.id);
    }
    return guides;
  }

  const directions = ['forward','reverse','ping-pong','ping-pong-reverse'];
  const validId = value => typeof value === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(value);
  const fields = ['id','label','start','end','direction','loop','repeat'];
  const validRepeat = value=>Number.isInteger(value) && value >= 1 && value <= 65535;

  function resolve(frames,tags = []) {
    if (!Array.isArray(tags) || tags.length > 128) throw new RangeError('Use a list of up to 128 playback tags');
    if (!tags.length) return [];
    const frameIndex = new Map();
    frames.forEach(({ id },index)=>{
      if (id === undefined) return;
      if (!validId(id) || frameIndex.has(id)) throw new RangeError('Tagged animations need unique frame IDs');
      frameIndex.set(id,index);
    });
    const ids = new Set();
    return Array.from(tags,tag=>{
      if (!tag || Object.getPrototypeOf(tag) !== Object.prototype || Object.keys(tag).some(key=>!fields.includes(key)) ||
          !validId(tag.id) || ids.has(tag.id) ||
          tag.label !== undefined && (typeof tag.label !== 'string' || !tag.label.trim()) ||
          tag.direction !== undefined && !directions.includes(tag.direction) ||
          tag.loop !== undefined && typeof tag.loop !== 'boolean' ||
          tag.repeat !== undefined && (!validRepeat(tag.repeat) || tag.loop === true))
        throw new TypeError('Playback tags need unique IDs and valid labels, directions and repeat settings');
      const first = frameIndex.get(tag.start), last = frameIndex.get(tag.end);
      if (first === undefined || last === undefined || first > last)
        throw new RangeError('Playback tag '+tag.id+' needs known start and end frames in timeline order');
      ids.add(tag.id);
      return { ...tag,direction:tag.direction ?? 'forward',loop:tag.loop ?? (tag.repeat === undefined),first,last };
    });
  }

  function indices(width, height, { slots, rows, strokes } = {}) {
    const cells = width * height;
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || cells > maxCells)
      throw new RangeError('Pixel stamp dimensions exceed the art-pixel budget');
    if (slots !== undefined && (!Array.isArray(slots) || slots.length !== cells ||
        !Array.from(slots).every(slot => slot === null || index(slot))))
      throw new TypeError('Pixel stamp slots need a palette index or null at every texel');
    if (rows !== undefined && (slots !== undefined || !Array.isArray(rows) || rows.length !== height ||
        !Array.from(rows).every(row => typeof row === 'string' && row.length === width && /^[.\da-z]+$/i.test(row))))
      throw new TypeError('Pixel stamp rows need one palette character or dot at every texel');

    if (strokes !== undefined && (!Array.isArray(strokes) || strokes.length > 4096))
      throw new TypeError('Pixel stamp paint needs at most 4096 ordered strokes');
    const list=Array.from(strokes??[]);
    for(const item of list)
      if(!record(item)||!record(item.shape)||!(item.slot===null||index(item.slot)))
        throw new TypeError('Pixel stamp strokes need a shape and an integer palette slot or null');
    if(list.some(({shape})=>!['path','polygon','rect'].includes(shape.type)||shape.space!==undefined&&shape.space!=='screen'))
      throw new TypeError('Paint maps use pixel paths, polygons and rectangles');
    const result=I.paint(width,height,slots?.map(v=>v??-1)??[],rows??[],list.map(item=>stroke(I,item)));
    if(result.issue)throw new RangeError(result.issue);
    return result.slots;
  }
  const paint=(width,height,options)=>nullable(indices(width,height,options));
  function playbackPlan(spec,{ preserveHidden = false,tag } = {}) {
    if (!record(spec)) throw new TypeError('Pixel stamps need an indexed raster object');
    const { width, height, slots, rows, strokes, alpha, frames, fps = 12, playback = 'loop', phase = 0, palette } = spec;
    if (![width, height].every(n => Number.isSafeInteger(n) && n > 0) || width * height > maxCells ||
        (frames !== undefined && (!Array.isArray(frames) || !frames.length || frames.length > 2048 ||
          width * height * frames.length > maxCells || slots !== undefined || rows !== undefined || strokes !== undefined || alpha !== undefined)))
      throw new RangeError('Pixel stamp needs bounded dimensions and either a single cel or a frame list');
    if (frames === undefined && slots === undefined && rows === undefined && strokes === undefined)
      throw new TypeError('Pixel stamps need texels or paint strokes');
    if (!Number.isFinite(phase) || !Number.isFinite(fps) || fps <= 0 || !['once', 'loop'].includes(playback) ||
        (palette !== undefined && (!Array.isArray(palette) || !palette.length ||
          !Array.from(palette).every(colorValue))))
      throw new RangeError('Pixel stamp needs valid playback and palette swatches');
    const sharedGuides = guides(spec.guides);
    const entries = Array.from(frames ?? [{ slots, rows, strokes, alpha }], (entry, frame) => {
      if (!record(entry)) throw new TypeError('Pixel stamp frames need slots, strokes or an empty cel');
      const { duration = C.frame_duration(fps) } = entry;
      if (!Number.isFinite(duration) || duration <= 0) throw new RangeError('Pixel stamp frames need positive durations');
      let texels = indices(width, height, entry);
      if (palette && texels.some(slot => slot >= palette.length))
        throw new RangeError('Pixel stamp slots must be valid palette indices within its palette');
      const opacity = entry.alpha;
      if (opacity !== undefined) {
        if (!Array.isArray(opacity) || opacity.length !== texels.length ||
            !Array.from(opacity).every(value => index(value) && value <= 255))
          throw new TypeError('Pixel stamp alpha needs one byte per texel');
        if (!preserveHidden) texels=I.visible(texels,opacity);
      }
      const visibleGuides = entry.guides === undefined ? sharedGuides : guides([...sharedGuides,...guides(entry.guides)]);
      return { frame, duration, slots: nullable(texels), ...(opacity && { alpha:opacity.slice() }), ...(visibleGuides.length && { guides:visibleGuides }) };
    });
    const tags = resolve(frames ?? [{}],spec.tags);
    const range = tags.find(row=>row.id === tag);
    if (tag !== undefined && !range) throw new RangeError('Unknown pixel playback tag '+tag);

    const clock=C.plan(entries.map(e=>e.duration),range?.first??0,range?.last??entries.length-1,
      range?.direction??'forward',range?.repeat??0,range?.loop??(playback==='loop'),!!range);
    if(clock.issue)throw new RangeError(clock.issue);
    return {clock,art:{width,height,duration:clock.duration,entries,palette:palette?.slice(),...(range&&{range}),
      at:time=>C.at(clock,Number.isFinite(time)?time:0,phase)}};
  }
  const prepare=(spec,options)=>playbackPlan(spec,options).art;
  function layout(spec) {
    const { width, height, size = [1, 1], wrap = false, origin = 'bottom-left' } = spec;
    if (!Array.isArray(size) || size.length !== 2 || !Array.from(size).every(value => Number.isFinite(value) && value > 0) ||
        typeof wrap !== 'boolean' || !['top-left', 'bottom-left'].includes(origin))
      throw new TypeError('Indexed rasters need a valid origin and a positive size');
    const [spanU, spanV] = size;

    return (u,v)=>I.layout(+u,+v,spanU,spanV,+width,+height,wrap,origin==='top-left');
  }
  function paletteColor(value, scenePalette, roles) {
    const color=colorString(value)?Number.parseInt(value.slice(1),16):Array.isArray(value)?G.pack(...value):
      typeof value==='string'&&roles?load('PixelLook.roleColor')(value,scenePalette,roles):scenePalette?.[value];
    if (!Number.isInteger(color) || color < 0 || color > 0xffffff)
      throw new RangeError('Pixel stamp needs a known scene palette index or a #rrggbb swatch');
    return color;
  }

  function raster(width, height, { slots,alpha }, palette, scenePalette, paletteRoles, emissive, colors = new Map()) {

    const packed=slots.map(slot=>{
      if(slot===null)return -1;
      if(!colors.has(slot))colors.set(slot,paletteColor(palette?.[slot]??slot,scenePalette,paletteRoles));
      return colors.get(slot);
    });
    const rgba=new Uint8Array(I.rgba(packed,alpha??[]));
    const emission=emissive.size?new Uint8Array(I.rgba(packed.map((value,i)=>emissive.has(slots[i])?value:-1),alpha??[])):undefined;
    return {rgba,emission};
  }

  function image(spec, { time = 0, scenePalette, paletteRoles, preserveHidden = false,tag } = {}) {
    const { width, height, entries, palette, at } = prepare(spec,{ preserveHidden,tag });
    const { rgba } = raster(width, height, entries[at(time)], palette, scenePalette, paletteRoles, new Set());
    return { width, height, rgba };
  }

  function buildAtlas({ width, height, entries, palette },
      { scenePalette, paletteRoles, pivot, pivotGuide, unitsPerPixel = 1, emissionSlots = [], yaw = 0, pitch = 0, keepSwatches = false } = {}) {
    if (!Array.isArray(emissionSlots) || !Array.from(emissionSlots).every(slot => index(slot) && (!palette || slot < palette.length)))
      throw new RangeError('Pixel stamp emission slots must be valid palette indices');
    if (typeof keepSwatches !== 'boolean') throw new TypeError('Pixel stamp keepSwatches needs a boolean');
    if (pivotGuide !== undefined && (pivot !== undefined || pivotGuide !== true &&
        (typeof pivotGuide !== 'string' || !pivotGuide.trim())))
      throw new TypeError('Use a sprite pivot or a pivot guide ID (or true for the sole pivot)');
    if (width > 8192 || height > 8192) throw new RangeError('Pixel stamp frames do not fit the atlas dimensions');
    const {columns,width:w,height:h}=C.atlas(width,height,entries.length);
    if (w < 1 || h > 8192) throw new RangeError('Pixel stamp frames do not fit the atlas dimensions');
    const emissive = new Set(emissionSlots), known = new Map();
    const color = new Uint8Array(w * h * 4), emission = emissive.size ? new Uint8Array(color.length) : undefined;
    const frames = entries.map(({ frame, duration, slots, alpha, guides }) => {
      let anchor = pivot;
      if (pivotGuide !== undefined) {
        const options = guides?.filter(guide => guide.kind === 'pivot' && (pivotGuide === true || guide.id === pivotGuide)) ?? [];
        if (options.length !== 1) throw new RangeError('Expected one matching pivot guide on stamp frame ' + frame);
        const [x,y] = options[0].at;
        const center=C.pivot(x,y);
        anchor={x:center[0],y:center[1]};
      }
      const {x,y}=C.frame(frame,columns,width,height);
      const result = raster(width, height, { slots,alpha }, palette, scenePalette, paletteRoles, emissive, known);
      for (let row = 0; row < height; row++) {
        const from = row * width * 4, to = ((y + row) * w + x) * 4;
        color.set(result.rgba.subarray(from, from + width * 4), to);
        if (emission) emission.set(result.emission.subarray(from, from + width * 4), to);
      }
      return { frame, duration, rect: { x, y, width, height }, unitsPerPixel, pivot:anchor, yaw, pitch };
    });
    const outputPalette = keepSwatches && [...new Set(known.values())];
    return load('KIT.sprite.atlas')({ metadata: { width: w, height: h, frames, emissionMode: 'baked',
      ...(outputPalette?.length && {outputPalette}) },
      images: { color, ...(emission && { emission }) } });
  }

  function atlas(spec, options) {
    return buildAtlas(prepare(spec), options);
  }

  function cueClock(cue, duration) {
    if (!record(cue) || Object.keys(cue).some(key => !['start','period'].includes(key)))
      throw new TypeError('Pixel stamp cue needs a start and optional repeat period');
    const { start = 0, period } = cue;

    if(!Number.isFinite(start)||period!==undefined&&!Number.isFinite(period)||!C.period_ok(start,period??0,duration,period!==undefined))
      throw new RangeError('Pixel stamp cue needs a finite start and a period at least as long as its clip');
    return time=>C.age(Number.isFinite(time)?time:0,start,period??0,duration);
  }

  function pixelTrack(keys) {
    if (!Array.isArray(keys) || !keys.length || keys.length>256)
      throw new TypeError('Pixel stamp offsets need 1 to 256 [seconds, x, y] keys');
    let last=-1;
    const points=Array.from(keys,key=>{
      if (!Array.isArray(key) || key.length!==3 || !Number.isFinite(key[0]) || key[0]<0 || key[0]<=last ||
          ![key[1],key[2]].every(value=>Number.isInteger(value)&&Math.abs(value)<=65536))
        throw new RangeError('Pixel stamp offsets need ascending times and integer pixel positions');
      last=key[0];
      return key.slice();
    });
    return points;
  }

  function place(spec, { scenePalette, paletteRoles, pivot, pivotGuide, unitsPerPixel, emissionSlots, mode = 'card',
      pitch = 0, viewYaw = 0, phase = spec?.phase ?? 0,
      playback = spec?.playback ?? 'loop', tag, cue, offsets, keepSwatches, ...placement } = {}) {
    if (!Number.isFinite(phase)) throw new RangeError('Pixel stamp phase must be finite');
    const {art,clock:plan}=playbackPlan(spec,{tag});
    const age = cue === undefined ? null : cueClock(cue,art.duration);
    const offsetAt = offsets === undefined ? null : pixelTrack(offsets);
    const asset = buildAtlas(art, { scenePalette, paletteRoles, pivot, pivotGuide, unitsPerPixel, emissionSlots, yaw: viewYaw, pitch, keepSwatches });
    const clock=art.range?t=>C.at(plan,t,0):asset.playback(playback);
    const period=age||!(art.range?.loop??(playback!=='once'))?0:art.duration;
    const elapsed=time=>age?Math.max(0,age(time)):Number.isFinite(time)?time:0;
    return load('KIT.sprite.placeAtlas')({...placement,atlas:asset,mode,frame:time=>clock(C.shifted(elapsed(time),phase)),
      ...(age&&{visibleAt:time=>age(time)>=0}),
      ...(offsetAt&&{pixelOffset:time=>C.offsets(offsetAt,elapsed(time),period)})});
  }

  function placements(definitions, { scenePalette, paletteRoles } = {}) {
    if (!Array.isArray(definitions) || definitions.length > 128)
      throw new TypeError('Pixel stamps need a list of up to 128 placements');
    const expanded=[];
    for (const definition of definitions) {
      if (!record(definition) || (definition.stamp===undefined)===(definition.preset===undefined))
        throw new TypeError('Each pixel stamp placement needs an anchor and either art or a preset');
      if (definition.preset===undefined) expanded.push(definition);
      else {
        const {preset,...options}=definition;
        expanded.push(...load('KIT.pixelStamps.preset')(preset,options));
      }
      if (expanded.length>128) throw new RangeError('Pixel stamp presets expand to more than 128 placements');
    }
    return expanded.map(({stamp,...options})=>place(stamp,{...options,scenePalette,paletteRoles}));
  }

  for(const [name,fn] of Object.entries({paint,prepare,layout,image,atlas,place,placements}))
    provide('KIT.pixelStamps.'+name,fn,{partial:['atlas','place','placements'].includes(name)});
}
