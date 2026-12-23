// Host records retain callbacks and immutable snapshots. Ink computes live passes,
// last-use indices, history slots and the ordering of edited passes.
export function pipeline(I,load,hostPrepare){
  function bankSettings(value){
    const maxRegions = 8, maxPeriod = 4096;
    const name = value => typeof value === 'string' && value.trim() && !(value in Object.prototype);
    const int = (value, lo, hi) => Number.isSafeInteger(value) && value >= lo && value <= hi;
    const mod = (value, period) => (value % period + period) % period;
    const record = value => value && [Object.prototype, null].includes(Object.getPrototypeOf(value));
    function check(value, fields, label) {
      if (!record(value) || Object.keys(value).some(key => !fields.includes(key)))
        throw new TypeError('Invalid frame bank ' + label);
    }
    function period(every, phase) {
      if (!int(every, 1, maxPeriod) || !int(phase, 0, every - 1))
        throw new RangeError('Frame bank cadence needs 1 to 4096 ticks and a phase within that period');
    }

    function prepare(settings = {}) {
      check(settings, ['fps', 'tiles', 'regions', 'refresh'], 'settings');
      const { fps = 12, tiles, regions = [], refresh } = settings;
      if (!Number.isFinite(fps) || fps < 1 || fps > 120 || !Array.isArray(regions) || regions.length > maxRegions ||
          (refresh !== undefined && !name(refresh)) || (tiles === undefined && !regions.length && refresh === undefined))
        throw new RangeError('Frame bank needs a capture rate from 1 to 120 and tiles, up to eight regions or a refresh mask');
      let grid;
      if (tiles !== undefined) {
        check(tiles, ['size', 'every', 'phase', 'step'], 'tiles');
        const { size, every = 4, phase = 0, step = every === 1 ? 0 : 1 } = tiles;
        period(every, phase);
        if (!Array.isArray(size) || size.length !== 2 || !Array.from(size).every(n => int(n, 1, 32768)) ||
            !int(step, 0, every - 1)) throw new RangeError('Frame bank tiles need a pixel size and a step within the period');
        grid = Object.freeze({ size: Object.freeze(size.slice()), every, phase, step });
      }
      const rules = Object.freeze(Array.from(regions, rule => {
        check(rule, ['rect', 'mask', 'every', 'phase'], 'region');
        const { rect, mask, every = 1, phase = 0 } = rule;
        period(every, phase);
        if (mask !== undefined && !name(mask)) throw new TypeError('Frame bank region mask needs a name');
        if (rect !== undefined && (!Array.isArray(rect) || rect.length !== 4 ||
            !Array.from(rect).every(n => Number.isFinite(n) && Math.abs(n) <= 32768) || rect[2] <= 0 || rect[3] <= 0))
          throw new RangeError('Frame bank region needs a rectangle with positive dimensions');
        return Object.freeze({ every, phase, mask, rect: rect && Object.freeze(rect.slice()) });
      }));
      const masks = Object.freeze([...new Set([refresh, ...rules.map(rule => rule.mask)].filter(Boolean))]);
      return Object.freeze({ fps, grid, rules, refresh, masks });
    }

    return prepare(value);
  }
  const effects=load('KIT.renderGraph.effects');
  const operations = Object.freeze({
    mask: 1,
    grade: 2,
    reflection: 3,
    distortion: 4,
    composite: 5,
    history: 6,
    feedback: 7,
    bloom: 8,
    halation: 9,
    outline: 10,
    chromatic: 11,
    blocks: 12,
    pixelSort: 13,
    frameAge: 14,
    motionSmear: 15,
    frameBank: 16,
    rasterSchedule: 17,
    textureAddress: 18,
    trackedWindow: 19
  });
  const fields = {
    mask: ['rect', 'feather', 'invert', 'volume', 'raster'],
    grade: ['stack', 'cubeSize'],
    reflection: ['source', 'axis', 'line'],
    distortion: ['source', 'offset', 'amplitude', 'period', 'rate', 'phase', 'rows', 'rowEdits', 'depthThreshold', 'blend', 'wrap'],
    composite: ['source', 'layer', 'blend', 'isolated', 'projection'],
    rasterSchedule: ['source', 'indices', 'schedule', 'palette', 'cycles', 'blend', 'wrap'],
    textureAddress: ['source', 'field', 'filter', 'edge', 'edgeU', 'edgeV', 'blend'],
    trackedWindow: ['source', 'switches', 'at', 'crop', 'place', 'sourceMask', 'filter', 'chrome'],
    history: ['mode', 'halfLife', 'cameraMotion'],
    frameAge: ['fps', 'regions', 'source', 'cameraMotion'],
    frameBank: ['fps', 'tiles', 'regions', 'refresh', 'source', 'cameraMotion'],
    motionSmear: ['field', 'motion', 'fieldScale', 'velocity', 'blockSize', 'halfLife', 'refresh', 'hold', 'blockMemory', 'cameraMotion'],
    ...Object.fromEntries(
      effects.types.map(type => [type, [...effects.fields[type], 'maskMode', 'depthThreshold', 'protectObjects']])
    ),
    feedback: [
      'displayMask',
      'source',
      'layer',
      'halfLife',
      'cameraMotion',
      'gain',
      'threshold',
      'filter',
      'blend',
      'warp'
    ]
  };
  const editorSnapshot = Symbol.for('ink-studio.renderGraph.snapshot');
  const compiled = new WeakMap();
  const maxHistoryPasses = 4,
    maxHistoryPixels = 8388608;
  const retainedTypes = ['history', 'feedback', 'frameAge', 'motionSmear', 'frameBank'];
  const plain = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const tuple = (value, len) =>
    Array.isArray(value) && value.length === len && Array.from(value).every(Number.isFinite);

  function record(value, keys, name) {
    if (!plain(value) || Object.keys(value).some(key => !keys.includes(key))) throw new TypeError('Invalid ' + name);
  }
  function finite(value, field) {
    if (!Number.isFinite(value)) throw new RangeError(field + ' must be finite');
    return value;
  }

  function prepareFrameAge(pass, reference, input, select) {
    const { fps = 12, regions, cameraMotion = 'reset' } = pass;
    if (!Number.isFinite(fps) || fps < 1 || fps > 120 || !['reset', 'keep'].includes(cameraMotion) ||
        !Array.isArray(regions) || regions.length < 1 || regions.length > 8)
      throw new RangeError('Frame age needs 1 to 8 regions, a capture rate in [1, 120], and a camera policy');
    const pins = new Set();
    let lag = 0;
    const timed = Array.from(regions, region => {
      const mode = region?.mode;
      if (!['delay', 'hold', 'replay'].includes(mode)) throw new TypeError('Invalid frame age mode');
      record(region, ['mask', 'mode', ...(mode !== 'delay' ? ['start'] : []), ...(mode !== 'hold' ? ['frames'] : [])],
        'frame age region');
      const { start = 0, frames = 1 } = region;
      if (!Number.isInteger(start) || start < 0 || start > 1e6 ||
          !Number.isInteger(frames) || frames < 1 || frames > 64)
        throw new RangeError('Frame age needs a start tick in [0, 1000000] and a length in [1, 64]');
      if (mode === 'delay') lag = Math.max(lag, frames);
      else for(const pin of I.pins(start,frames))pins.add(pin);
      const mask = region.mask === undefined ? undefined : reference(region.mask, 'mask');
      return { mode, start, frames, mask };
    });
    const slots=I.slots(pins.size,lag);
    if (slots > 128) throw new RangeError('Frame age exceeds 128 retained frame slots');
    const source = reference(pass.source ?? input, 'image');
    return {
      fps, regions: timed, cameraMotion, source, lag, pins: [...pins], slots,
      budget: load('KIT.renderGraph.effects.budget')({ maxPixels: 262144, filter: 'nearest', ...pass.budget }),
      needsCamera: cameraMotion === 'reset',
      historyKey: JSON.stringify([
        'frameAge', source, cameraMotion, select && Object.entries(select).sort(), fps, lag, [...pins].sort((a, b) => a - b)
      ])
    };
  }

  function rowValues(row, keys) {
    record(row, keys, 'distortion row');
    const { offset = [0, 0], scale = [1, 1], tint = [0, 0, 0] } = row;
    if (
      !tuple(offset, 2) ||
      !tuple(scale, 2) ||
      !tuple(tint, 3) ||
      [...offset, ...scale].some(n => !Number.isFinite(Math.fround(n))) ||
      tint.some(n => n < -255 || n > 255)
    )
      throw new RangeError('A distortion row needs finite XY offset and scale and RGB tint in [-255, 255]');
    return [...offset, ...scale, ...tint, 0];
  }

  function prepareRows(rows) {
    if (rows === undefined || typeof rows === 'function') return rows;
    if (!Array.isArray(rows) || !rows.length || rows.length > 4096)
      throw new TypeError('Distortion rows need a sampler or 1 to 4096 row keys');
    let previous = -1;
    return Array.from(rows, row => {
      const values = rowValues(row, ['at', 'offset', 'scale', 'tint']);
      const { at } = row;
      if (!Number.isFinite(at) || at < 0 || at > 1 || at <= previous)
        throw new RangeError('Distortion row keys need strictly increasing positions in [0, 1]');
      previous = at;
      return { at, values };
    });
  }

  function prepareRowEdits(edits = []) {
    if (!Array.isArray(edits) || edits.length > 4096)
      throw new TypeError('Scanline edits need an array of up to 4096 ranges');
    const coordinate = n => Number.isSafeInteger(n) && n >= 0 && n <= 65536;
    return Array.from(edits, edit => {
      record(edit, ['mode', 'start', 'count', 'source'], 'scanline edit');
      const {mode, start, count = 1, source} = edit;
      if (!['repeat', 'skip', 'blank'].includes(mode) || !coordinate(start) ||
          !coordinate(count) || count === 0 || source !== undefined && (mode !== 'repeat' || !coordinate(source)))
        throw new RangeError('Scanline edit needs a valid mode, start, count and optional repeat source');
      return {mode, start, count, source: mode === 'repeat' ? source ?? Math.max(0, start - 1) : undefined};
    });
  }

  function prepare(value, capture = []) {
    if (!Array.isArray(capture) || capture.length > 33 || new Set(capture).size !== capture.length ||
        !Array.from(capture).every(id => typeof id === 'string' && id.trim()))
      throw new TypeError('Render graph captures need a list of distinct pass IDs');
    const readSnapshot = value?.[editorSnapshot];
    if (readSnapshot) value = readSnapshot();
    if (value === undefined || value === false) {
      if (capture.length) throw new RangeError('Cannot capture passes without a render graph');
      return null;
    }
    if (!capture.length && compiled.has(value)) return compiled.get(value);
    record(value, ['passes', 'output', 'budget'], 'render graph');
    if (!Array.isArray(value.passes) || value.passes.length > 32)
      throw new RangeError('A render graph needs up to 32 passes');
    // The specialized render packets and composite-layer settings have private host compilers.
    if(value.passes.some(p=>['motionSmear','rasterSchedule','textureAddress','trackedWindow'].includes(p?.type) ||
        p?.layer!==undefined || p?.raster!==undefined || p?.projection!==undefined)){
      const packet=hostPrepare(value,capture);
      if(readSnapshot&&!capture.length) compiled.set(value,packet);
      return packet;
    }
    const outputs = new Map([['scene', 'image']]),
      nodes = [];
    let current = 'scene';
    function reference(id, type) {
      if (outputs.get(id) !== type) throw new TypeError('Expected an earlier ' + type + ' output: ' + id);
      return id;
    }
    for (const pass of value.passes) {
      if (!Object.hasOwn(fields, pass?.type)) throw new TypeError('Unknown render graph pass: ' + pass?.type);
      const { id, type, enabled = true, opacity = 1 } = pass;
      record(
        pass,
        [
          'id',
          'type',
          'enabled',
          'opacity',
          'select',
          'mask',
          'depth',
          ...([...retainedTypes, ...effects.types].includes(type) ? ['budget'] : []),
          ...(type === 'mask' ? [] : ['input']),
          ...fields[type]
        ],
        'render graph ' + type + ' pass'
      );
      if (typeof id !== 'string' || !id.trim() || outputs.has(id))
        throw new TypeError('Render graph pass IDs must be distinct and nonempty');
      if (typeof enabled !== 'boolean' || !Number.isFinite(opacity) || opacity < 0 || opacity > 1)
        throw new RangeError('A pass needs a boolean enabled flag and opacity in [0, 1]');
      const mask = pass.mask === undefined ? undefined : reference(pass.mask, 'mask');
      const select = pass.select === undefined ? undefined : load('TargetSelectors.prepare')(pass.select);
      const input = type === 'mask' ? undefined : reference(pass.input ?? current, 'image');
      const node = {
        depth: load('KIT.renderGraph.effects.depth')(pass.depth),
        ...(pass.budget !== undefined && { budget: load('KIT.renderGraph.effects.budget')(pass.budget) }),
        id,
        type,
        operation: operations[type],
        enabled,
        opacity,
        select,
        mask,
        input
      };
      if (effects.types.includes(type)) Object.assign(node, load('KIT.renderGraph.effects.settings')(pass));
      switch (type) {
        case 'mask': {
          const { rect, feather = 0, invert = false, volume, raster } = pass;
          if (
            (rect !== undefined && (!tuple(rect, 4) || rect[2] <= 0 || rect[3] <= 0)) ||
            !Number.isFinite(feather) ||
            feather < 0 ||
            typeof invert !== 'boolean'
          )
            throw new TypeError('A mask needs a positive rectangle, nonnegative feather and boolean invert');
          Object.assign(node, { rect: rect?.slice(), feather, invert });
          if (volume !== undefined) {
            record(volume, ['at', 'extent', 'feather'], 'world reveal volume');
            const { at, extent, feather = 0.25 } = volume;
            if (
              !tuple(at, 3) ||
              !tuple(extent, 3) ||
              extent.some(radius => radius <= 0) ||
              !Number.isFinite(feather) ||
              feather < 0 ||
              feather > 1
            )
              throw new RangeError('A world reveal needs a finite center, positive XYZ radii and a feather in [0, 1]');
            node.volume = { at: at.slice(), extent: extent.slice(), feather };
            node.needsCamera = true;
          }
          break;
        }
        case 'grade': {
          const { stack, cubeSize = 33 } = pass;
          if (!Number.isInteger(cubeSize) || cubeSize < 2 || cubeSize > 65)
            throw new RangeError('Grade cubeSize must be an integer in [2, 65]');
          if (!load('ColorStack.prepare')(stack)) throw new TypeError('A grade pass needs an RGB color stack');
          Object.assign(node, { stack, cubeSize });
          break;
        }
        case 'reflection': {
          const { axis = 'y', line } = pass;
          if (axis !== 'x' && axis !== 'y') throw new TypeError('Reflection axis must be x or y');
          if (line !== undefined) finite(line, 'Reflection line');
          Object.assign(node, { axis, line, source: reference(pass.source ?? input, 'image') });
          break;
        }
        case 'distortion': {
          const {
            offset = [0, 0],
            amplitude = [0, 0],
            period = 32,
            rate = 0,
            phase = 0,
            rows,
            rowEdits,
            depthThreshold,
            blend = 'replace',
            wrap = false
          } = pass;
          if (!tuple(offset, 2) || !tuple(amplitude, 2) || !Number.isFinite(period) || period <= 0)
            throw new RangeError('Distortion needs finite XY offset and amplitude and a positive period');
          if (
            !['replace', 'over'].includes(blend) ||
            typeof wrap !== 'boolean' ||
            (depthThreshold !== undefined && (!Number.isFinite(depthThreshold) || depthThreshold < 0))
          )
            throw new RangeError(
              'Distortion needs replace or over blending, boolean wrap and a nonnegative depth threshold'
            );
          Object.assign(node, {
            offset: offset.slice(),
            amplitude: amplitude.slice(),
            period,
            rate: finite(rate, 'Distortion rate'),
            phase: finite(phase, 'Distortion phase'),
            source: reference(pass.source ?? input, 'image'),
            rows: prepareRows(rows),
            rowEdits: typeof rowEdits === 'function' ? rowEdits : prepareRowEdits(rowEdits),
            depthThreshold,
            blend,
            wrap
          });
          break;
        }
        case 'history': {
          const { mode = 'persistence', halfLife = 0.45, cameraMotion = 'reset' } = pass;
          if (
            !select ||
            !['hold', 'persistence'].includes(mode) ||
            !['reset', 'keep'].includes(cameraMotion) ||
            !Number.isFinite(halfLife) ||
            halfLife <= 0
          )
            throw new TypeError(
              'Screen history needs a target selector, hold or persistence, a positive halfLife and a camera policy'
            );
          Object.assign(node, {
            mode,
            halfLife,
            cameraMotion,
            needsCamera: cameraMotion === 'reset',
            historyKey: JSON.stringify([input, mask, Object.entries(select).sort(), mode, cameraMotion])
          });
          break;
        }
        case 'frameAge':
          Object.assign(node, prepareFrameAge(pass, reference, input, select));
          break;
        case 'frameBank': {
          const { fps, tiles, regions, refresh, cameraMotion = 'reset' } = pass;
          const bank = bankSettings({ fps, tiles, regions, refresh });
          for (const mask of bank.masks) reference(mask, 'mask');
          if (cameraMotion !== 'reset' && cameraMotion !== 'keep') throw new RangeError('Invalid frame bank camera policy');
          const source = reference(pass.source ?? input, 'image');
          Object.assign(node, { bank, source, cameraMotion, needsCamera: cameraMotion === 'reset',
            budget: load('KIT.renderGraph.effects.budget')({ maxPixels: 262144, filter: 'nearest', ...pass.budget }),
            historyKey: JSON.stringify([type, source, cameraMotion, bank.fps]) });
          break;
        }
        case 'feedback': {
          const {
            halfLife = 0.55,
            cameraMotion = 'reset',
            gain = 1,
            threshold,
            filter = 'linear',
            blend = 'add',
            warp = {}
          } = pass;
          if (
            !(Number.isFinite(halfLife) && halfLife > 0) ||
            !['reset', 'keep'].includes(cameraMotion) ||
            !Number.isFinite(gain) ||
            gain < 0 ||
            gain > 1 ||
            !['nearest', 'linear'].includes(filter) ||
            !['over', 'add'].includes(blend) ||
            (threshold !== undefined &&
              (!tuple(threshold, 2) || threshold[0] < 0 || threshold[1] > 1 || threshold[0] >= threshold[1]))
          )
            throw new RangeError(
              'Feedback needs a positive halfLife, valid gain, threshold, blend, filter and camera policy'
            );
          const source=reference(pass.source??input,'image');
          if (pass.displayMask !== undefined && typeof pass.displayMask !== 'boolean')
            throw new TypeError('Feedback displayMask must be boolean');
          Object.assign(node, {
            displayMask: pass.displayMask ?? false,
            halfLife,
            cameraMotion,
            gain,
            threshold: threshold?.slice(),
            filter,
            blend,
            source,
            warp: feedbackWarp(warp),
            needsCamera: Boolean(node.needsCamera || cameraMotion === 'reset'),
            historyKey: JSON.stringify([
              type,
              input,
              source,
              mask,
              select && Object.entries(select).sort(),
              cameraMotion
            ])
          });
          break;
        }
        case 'composite': {
          if ((pass.layer === undefined) === (pass.source === undefined))
            throw new TypeError('A composite pass needs a previous image source or one mixed-resolution layer');
          if (pass.isolated !== undefined && typeof pass.isolated !== 'boolean')
            throw new TypeError('Composite isolated must be boolean');
          node.isolated = pass.isolated === true;
          const {blend='over'}=pass;
          if(blend!=='over'&&blend!=='add')throw new TypeError('Composite blend must be over or add');
          Object.assign(node,{source:reference(pass.source,'image'),blend});
          break;
        }
      }
      node.dependencies = [
        ...new Set(
          node.enabled
            ? [node.isolated ? undefined : input, mask, node.source, node.field, node.refresh, node.hold,
                node.window?.source, node.window?.sourceMask, ...(node.window?.cues.map(([, source]) => source) ?? []),
                ...(node.regions?.map(region => region.mask) ?? []), ...(node.bank?.masks ?? [])].filter(Boolean)
            : [input].filter(Boolean)
        )
      ];
      outputs.set(id, type === 'mask' ? 'mask' : 'image');
      if (type !== 'mask') current = id;
      nodes.push(node);
    }
    const output = reference(value.output ?? current, 'image');
    const captures = new Map(capture.map(id => {
      if (!outputs.has(id)) throw new RangeError('Unknown render graph capture: ' + id);
      return [id, outputs.get(id)];
    }));
    const names=Array.from(outputs.keys()),indices=new Map(names.map((key,i)=>[key,i]));
    const live=I.plan(nodes.map(node=>({
      deps:node.dependencies.map(key=>indices.get(key)),enabled:node.enabled,history:retainedTypes.includes(node.type),
      depth:!!(node.volume||node.depth||node.layerDepth||node.depthThreshold!==undefined),
      owner:!!(node.select||node.effect||node.depth||node.layerDepth),camera:!!node.needsCamera
    })),[output,...captures.keys()].map(key=>indices.get(key)));
    const passes=live.passes.map(i=>nodes[i]),historyPasses=live.history.map(i=>nodes[i]),lastUse=new Map();
    for(const node of passes) for(const key of node.dependencies)
      lastUse.set(key,live.last[indices.get(key)]-1);
    if (historyPasses.length > maxHistoryPasses)
      throw new RangeError('A graph supports up to four live screen history passes');
    const plan = {
      passes,
      output,
      captures,
      lastUse,
      historyPasses,
      budget: graphBudget(value.budget),
      needsDepth:live.depth,needsOwner:live.owner,needsCamera:live.camera
    };
    if (readSnapshot && !capture.length) compiled.set(value, plan);
    return plan;
  }

  function graphBudget(value = {}) {
    record(value, ['maxTransientPixels', 'maxHistoryPixels', 'maxWork'], 'render graph budget');
    const result = { maxTransientPixels: 67108864, maxHistoryPixels, maxWork: 268435456, ...value };
    for (const [key, number] of Object.entries(result))
      if (!Number.isSafeInteger(number) || number < 1) throw new RangeError('Invalid render graph ' + key);
    return result;
  }

  function snapshot(value) {
    if (Array.isArray(value)) return Object.freeze(value.map(snapshot));
    if (plain(value))
      return Object.freeze(Object.fromEntries(Object.entries(value).map(([key, child]) => [key, snapshot(child)])));
    return value;
  }

  function create(value) {
    let definition;
    function save(value) {
      const next = snapshot(value),
        plan = prepare(next);
      if (!plan) throw new TypeError('An editable render graph needs a definition');
      compiled.set(next, plan);
      definition = next;
    }
    const position = id => {
      const index = definition.passes.findIndex(pass => pass.id === id);
      if (index < 0) throw new RangeError('Unknown render graph pass: ' + id);
      return index;
    };
    function edit(remove,insert,added){
      const before=definition.passes;
      const passes=I.edit(before.length,remove,insert).map(i=>i===before.length?added:before[i]);
      save({...definition,passes});
    }
    save(value);
    const current = () => definition;
    return Object.freeze({
      [editorSnapshot]: current,
      snapshot: current,
      replace: save,
      update(id, changes) {
        const i=position(id),passes=definition.passes.slice();
        passes[i]={...passes[i],...changes};
        save({...definition,passes});
      },
      move(id, index) {
        if (!Number.isInteger(index) || index < 0 || index >= definition.passes.length)
          throw new RangeError('Invalid pass position');
        edit(position(id),index);
      },
      insert(pass, index = definition.passes.length) {
        if (!Number.isInteger(index) || index < 0 || index > definition.passes.length)
          throw new RangeError('Invalid pass position');
        edit(definition.passes.length,index,pass);
      },
      remove(id) {
        edit(position(id),definition.passes.length+1);
      }
    });
  }

  function feedbackWarp(value) {
    record(
      value,
      ['velocity', 'rotation', 'zoom', 'wave', 'period', 'rate', 'phase', 'blockSize', 'center'],
      'feedback warp'
    );
    const {
      velocity = [0, 0],
      rotation = 0,
      zoom = 1,
      wave = [0, 0],
      period = 32,
      rate = 0,
      phase = 0,
      blockSize = 0,
      center = [0.5, 0.5]
    } = value;
    if (
      !tuple(velocity, 2) ||
      !tuple(wave, 2) ||
      !tuple(center, 2) ||
      !center.every(n => n >= 0 && n <= 1) ||
      ![...velocity, ...wave, rotation, rate].every(n => Math.abs(n) <= 1e6) ||
      ![rotation, zoom, period, rate, phase, blockSize].every(Number.isFinite) ||
      zoom < 0.01 ||
      zoom > 100 ||
      period < 0.01 ||
      blockSize < 0
    )
      throw new RangeError('Feedback warp needs finite controls, positive zoom and period, and a normalized center');
    return {
      velocity: velocity.slice(),
      rotation,
      zoom,
      wave: wave.slice(),
      period,
      rate,
      phase,
      blockSize,
      center: center.slice()
    };
  }

  return {create,prepare};
}
