import {point,xyz} from './geometry-values.mjs';

export function installGrid({ink,original,provide,load}){
  const I=ink('porttype_grid'),source=original('KIT.glyphGrid.rules');
  const metadata=new WeakMap(),kernels=new WeakMap();
  // Cellular graphs and domains key their private rule metadata by identity.
  // Keep their callable for external use and dispatch grid steps to Ink.
  function local(rule,spec,kind,parameter=0,charge={threshold:1,gain:1,leak:0,refractory:0,recovery:0},birth=[],survive=[]){
    if(spec)metadata.set(rule,spec);
    kernels.set(rule,{kind,parameter,states:spec?.states??2,charge,birth,survive});
    return rule;
  }
  function elementary(code){
    return local(source.elementary(code),{states:2,line:true},0,code);
  }
  function cyclic({states=8,threshold=1}={}){
    return local(source.cyclic({states,threshold}),{states},1,threshold);
  }
  function briansBrain({birth=2}={}){
    return local(source.briansBrain({birth}),{states:3},2,birth);
  }
  function excitable({threshold=1,gain=1,leak=1,refractory=8,recovery=0}={}){
    const p={threshold,gain,leak,refractory,recovery},rule=source.excitable(p);
    return local(rule,{states:I.alphabet(p)},3,0,p);
  }
  function margolus(table){
    if(!(Array.isArray(table)||ArrayBuffer.isView(table))||table.length!==16||
       !Array.from(table).every(n=>integer(n,0,15)))
      throw new RangeError('A reversible block rule needs a permutation of the 16 binary block states');
    const forward=Object.freeze(Array.from(table)),backward=Object.freeze(I.inverse(forward));
    if(backward.includes(-1))throw new RangeError('A reversible block rule needs a permutation of the 16 binary block states');
    const rule=Object.freeze({type:'margolus',table:forward,inverse:backward});
    metadata.set(rule,{states:2,block:true,forward,backward});
    return rule;
  }
  function blockRotate(turns=1){
    if(!integer(turns,1,3))throw new RangeError('Block rotation needs 1–3 clockwise quarter turns');
    return margolus(Array.from({length:16},(_,i)=>I.rotate(i,turns)));
  }
  function blockGas(){return margolus(Array.from({length:16},(_,i)=>I.gas(i)));}
  function life({birth=[3],survive=[2,3]}={}){
    for(const list of [birth,survive])
      check(Array.isArray(list)&&Array.from(list).every(n=>integer(n,0,32)),'invalid life rule');
    const a=birth.slice(),b=survive.slice();
    return local(({state,neighbors})=>I.life(+!!state,Array.from(neighbors,v=>+(v!==0)),a,b),null,4,0,undefined,a,b);
  }
  const rules={life,elementary,cyclic,briansBrain,excitable,rule30:()=>elementary(30),rule90:()=>elementary(90),
    rule110:()=>elementary(110),margolus,blockRotate,blockGas};
  for(const [key,fn] of Object.entries(rules))
    provide('KIT.glyphGrid.rules.'+key,fn,{partial:![life,margolus,blockRotate,blockGas].includes(fn)});
  const hash=(text,seed)=>I.scope(Array.from(text,c=>c.charCodeAt(0)),seed);
  const dice=seed=>load('KIT.grow.dice')(seed);
  const finite = Number.isFinite;
  const integer = (value, min, max) => Number.isSafeInteger(value) && value >= min && value <= max;
  const unit = value => finite(value) && value >= 0 && value <= 1;
  const record = value => value != null && Object.getPrototypeOf(value) === Object.prototype;
  const sequence = value => Array.isArray(value) || ArrayBuffer.isView(value) && Number.isSafeInteger(value.length);
  const check = (ok, message) => { if (!ok) throw new RangeError('Glyph grid: ' + message); };
  const cardinal = [[0, -1], [1, 0], [0, 1], [-1, 0]];
  const moore = [[-1, -1], [0, -1], [1, -1], [-1, 0], [1, 0], [-1, 1], [0, 1], [1, 1]];
  const axial = [[1, 0], [1, -1], [0, -1], [-1, 0], [-1, 1], [0, 1]], line = [[-1, 0], [1, 0]];
  const voxelNames = ['faces', 'edges', 'corners'], voxel = [[], [], []];
  for (let z = -1; z <= 1; z++) for (let y = -1; y <= 1; y++) for (let x = -1; x <= 1; x++) {
    const length = Math.abs(x) + Math.abs(y) + Math.abs(z);
    if (!length) continue;
    for (let level = length; level <= 3; level++) voxel[level - 1].push([x, y, z]);
  }
  const maxCells = 65536, maxWork = 32000000;
  const shuffle = (values, random) => {
    for (let i = values.length - 1; i > 0; i--) {
      const j = I.pick(random(),i);
      [values[i], values[j]] = [values[j], values[i]];
    }
    return values;
  };
  function dimensions(width, height, states, depth = 1) {
    check(integer(width, 1, 1024) && integer(height, 1, 1024) && integer(depth, 1, 1024) && width * height * depth <= maxCells &&
      integer(states, 2, 256), 'expected bounded dimensions and 2–256 states');
  }

  function packed(values, size, states) {
    check(sequence(values) && values.length === size, 'expected one state per cell');
    return Uint8Array.from(values, value => {
      check(integer(value, 0, states - 1), 'cell state is outside the alphabet');
      return value;
    });
  }

  function offsetsFor(neighborhood, lattice) {
    if (neighborhood === undefined) {
      if (lattice === 'voxel') return voxel[2];
      if (lattice === 'hex') return axial;
      return lattice === 'line' ? line : moore;
    }
    if (lattice === 'voxel' && voxelNames.includes(neighborhood)) return voxel[voxelNames.indexOf(neighborhood)];
    if (lattice !== 'voxel' && neighborhood === 'moore') return moore;
    if (lattice !== 'voxel' && neighborhood === 'cardinal') return cardinal;
    if (lattice !== 'voxel' && neighborhood === 'line') return line;
    if (lattice !== 'voxel' && neighborhood === 'hex') return axial;
    const arity = lattice === 'voxel' ? 3 : 2;
    check(Array.isArray(neighborhood) && integer(neighborhood.length, 1, 32) &&
      Array.from(neighborhood).every(point => Array.isArray(point) && point.length === arity &&
        Array.from(point).every(n => integer(n, -16, 16)) && point.some(Boolean)) &&
      new Set(neighborhood.map(point => point.join(','))).size === neighborhood.length,
    'expected distinct nonzero neighborhood offsets for the lattice');
    return neighborhood.map(point => point.slice());
  }

  function create({ width, height, depth = 1, lattice, states, initial = 0, seed = 0, rule,
    neighborhood, boundary = 'empty', patterns = [] } = {}) {
    const info = metadata.get(rule);
    lattice ??= depth > 1 ? 'voxel' : info?.line ? 'line' : 'square';
    height ??= lattice === 'line' ? 1 : undefined;
    states ??= info?.states ?? 2;
    dimensions(width, height, states, depth);
    check(['square', 'line', 'hex', 'voxel'].includes(lattice) && (lattice === 'voxel' || depth === 1) &&
      (lattice !== 'line' || height === 1), 'expected valid line, square, hex or voxel dimensions');
    check(Number.isSafeInteger(seed) && ['empty', 'wrap'].includes(boundary),
      'expected a seed and valid boundary');
    const plane = width * height, size = plane * depth, offsets = offsetsFor(neighborhood, lattice),
      volume = lattice === 'voxel', legacy = lattice === 'square';
    const state = value => integer(value, 0, states - 1);
    const randomAt = (scope, index) => dice(I.seed(scope,index));
    const at = (x, y, z) => integer(x, 0, width - 1) && integer(y, 0, height - 1) && integer(z, 0, depth - 1);
    const index = (x, y, z) => z * plane + y * width + x;
    const coords = i => xyz(I.coords(i,width,height));
    const context = (x, y, z) => volume ? { x, y, z } : { x, y };
    const seedInitial = hash('glyph-grid/initial', seed);
    function checkRule(update) {
      const spec = metadata.get(update);
      check(typeof update === 'function' || spec?.block, 'step needs a synchronous neighborhood or reversible block rule');
      check(!spec || spec.states === states, 'rule alphabet must match grid states');
      if (spec?.line) check(!volume && height === 1 && offsets.length === 2 &&
        offsets[0][0] === -1 && offsets[0][1] === 0 && offsets[1][0] === 1 && offsets[1][1] === 0,
      'elementary rules need one row with left and right neighbors in order');
      if (spec?.block) check(lattice === 'square' && width >= 2 && height >= 2 && !(width % 2 || height % 2),
        'reversible blocks need an even square-lattice grid');
      return spec;
    }
    if (rule !== undefined) checkRule(rule);
    let start;
    if (typeof initial === 'function') {
      start = packed(Array.from({ length: size }, (_, i) =>
        initial({ ...context(...coords(i)), random: randomAt(seedInitial, i) })), size, states);
    } else if (sequence(initial)) start = packed(initial, size, states);
    else {
      check(state(initial), 'initial state is outside the alphabet');
      start = new Uint8Array(size).fill(initial);
    }

    let cells = start.slice(), locked = new Uint8Array(size), blocked = new Uint8Array(size),
      memories = [], tick = 0, revision = 0, busy = false;
    const available = () => check(!busy, 'cannot edit the grid during a rule or recall');
    function remember(items) {
      check(Array.isArray(items) && items.length <= 32 && items.length * size <= (1 << 20),
        'pattern memory exceeds its budget');
      return Array.from(items, entry => {
        const { cells, weight = 1 } = sequence(entry) ? { cells: entry } : entry ?? {};
        check(unit(weight), 'pattern weight must be in [0, 1]');
        return { cells: packed(cells, size, states), weight };
      });
    }
    memories = remember(patterns);

    function learn(items) {
      available();
      memories = remember(items);
      revision++;
    }

    function edit(changes) {
      available();
      check(Array.isArray(changes) && changes.length <= maxCells, 'expected a bounded edit list');
      const edits = Array.from(changes, item => {
        check(record(item) && at(item.x, item.y, item.z ?? 0) && Object.keys(item).every(key =>
          (['x', 'y', 'state', 'locked', 'blocked'].includes(key) || volume && key === 'z')) &&
          (item.state !== undefined || item.locked !== undefined || item.blocked !== undefined) &&
          (item.state === undefined || state(item.state)) && (item.locked === undefined || typeof item.locked === 'boolean') &&
          (item.blocked === undefined || typeof item.blocked === 'boolean'),
        'each edit needs valid coordinates and a state, lock or obstacle');
        return { ...item, i: index(item.x, item.y, item.z ?? 0) };
      });
      for (const change of edits) {
        if (change.blocked !== undefined) blocked[change.i] = Number(change.blocked);
        if (blocked[change.i]) cells[change.i] = 0;
        else if (change.state !== undefined) cells[change.i] = change.state;
        if (change.locked !== undefined) locked[change.i] = Number(change.locked);
      }
      if (edits.length) revision++;
    }

    function advance(steps, work, evolve, direction = 1) {
      available();
      check(integer(steps, 1, 10000) && steps * work <= maxWork, 'updates exceed the step budget');
      const end = tick + direction * steps;
      check(integer(end, 0, Number.MAX_SAFE_INTEGER), 'updates would rewind before tick zero or exceed the tick range');
      busy = true;
      try {
        let next = cells.slice();
        for (let j = 1; j <= steps; j++) next = evolve(next, tick + direction * j);
        cells = next;
        tick = end;
        revision++;
      } finally {
        busy = false;
      }
      return tick;
    }

    let lookup;
    function links(){
      const vectors=offsets.map(([x,y,z=0])=>({x,y,z}));
      return I.links(size,vectors,width,height,depth,boundary==='wrap');
    }
    function blockStep(current,phase,table){
      const grid={w:width,h:height,phase,periodic:boundary==='wrap'};
      return Uint8Array.from(I.block(Array.from(current),Array.from(locked),Array.from(blocked),table,grid));
    }

    function step(steps = 1, update = rule) {
      const spec = checkRule(update);
      if (spec?.block) return advance(steps, size, (current, tick) => blockStep(current, (tick - 1) % 2, spec.forward));
      return advance(steps, size * (offsets.length + 1), (current, tick) => {
        lookup ??= links();
        const kernel=kernels.get(update);
        if(kernel)return Uint8Array.from(I.step(Array.from(current),Array.from(locked),Array.from(blocked),
          lookup,offsets.length,kernel));
        const next = current.slice(), scope = hash('glyph-grid/rule/' + tick, seed);
        for (let i = 0; i < size; i++) {
          if (locked[i] || blocked[i]) continue;
          const offset = i * offsets.length, neighbors = offsets.map((_, j) => current[lookup[offset + j]] ?? 0);
          const value = update({ ...context(...coords(i)), state: current[i], tick, random: randomAt(scope, i), neighbors });
          check(state(value), 'a rule must return a valid cell state');
          next[i] = value;
        }
        return next;
      });
    }

    function back(steps = 1, update = rule) {
      const spec = checkRule(update);
      check(spec?.block, 'rewind needs a reversible block rule');
      return advance(steps, size, (current, tick) => blockStep(current, tick % 2, spec.backward), -1);
    }

    // The overlap excludes the cell being updated, so locks provide evidence instead of self-coupling.
    function recall(steps = 1, { fraction = 1, temperature = 0 } = {}) {
      check(memories.length > 0 && unit(temperature) && unit(fraction) && fraction > 0,
        'recall needs learned patterns, a positive fraction and temperature in [0, 1]');
      return advance(steps, size * (memories.length + 1) + Math.ceil(size * fraction) * (states + memories.length),
        (current, tick) => {
          const random = dice(hash('glyph-grid/recall/' + tick, seed));
          const active = Array.from({ length: size }, (_, i) => i).filter(i => !blocked[i]);
          const order = shuffle(active.filter(i => !locked[i]), random);
          const overlaps = memories.map(pattern => active.reduce((sum, i) => sum + Number(current[i] === pattern.cells[i]), 0));
          const scores = new Float64Array(states);
          const count = Math.ceil(order.length * fraction);
          for (let n = 0; n < count; n++) {
            const i = order[n], previous = current[i];
            scores.fill(0);
            for (let j = 0; j < memories.length; j++) {
              const pattern = memories[j], target = pattern.cells[i];
              scores[target]+=I.score(pattern.weight,overlaps[j],previous===target,active.length,states,memories.length);
            }
            const noise=temperature?Array.from({length:states},()=>random()):[];
            const best=I.best(Array.from(scores),previous,temperature,noise);
            if (best === previous) continue;
            for (let j = 0; j < memories.length; j++) {
              const target = memories[j].cells[i];
              overlaps[j] += Number(best === target) - Number(previous === target);
            }
            current[i] = best;
          }
          return current;
        });
    }

    function frame(from, to, extra = {}) {
      const obstacles = blocked.subarray(from, to);
      return Object.freeze({ width, height, states, tick, cells: cells.slice(from, to), locked: locked.slice(from, to),
        ...(obstacles.includes(1) && { blocked: obstacles.slice() }), ...extra });
    }
    return Object.freeze({
      width, height, depth, lattice, states, edit, learn, step, back, recall,
      get tick() { return tick; },
      get revision() { return revision; },
      get(x, y = 0, z = 0) {
        check(at(x, y, z), 'cell coordinates are out of bounds');
        return cells[index(x, y, z)];
      },
      position(x, y = 0, z = 0) {
        check(at(x, y, z), 'cell coordinates are out of bounds');
        return lattice === 'hex' ? xyz(I.hex(x,y)) : [x, y, z];
      },
      slice(z = 0) {
        check(integer(z, 0, depth - 1), 'slice coordinate is out of bounds');
        return frame(z * plane, (z + 1) * plane);
      },
      snapshot() { return frame(0, size, legacy ? {} : { lattice, depth }); },
      restore(snapshot) {
        available();
        check(snapshot?.width === width && snapshot.height === height && snapshot.states === states &&
          (snapshot.lattice ?? 'square') === lattice && (snapshot.depth ?? 1) === depth &&
          integer(snapshot.tick, 0, Number.MAX_SAFE_INTEGER), 'snapshot is incompatible');
        const next = packed(snapshot.cells, size, states), pins = packed(snapshot.locked, size, 2);
        const obstacles = snapshot.blocked === undefined ? new Uint8Array(size) : packed(snapshot.blocked, size, 2);
        check(next.every((value, i) => !obstacles[i] || value === 0), 'snapshot has state in a blocked cell');
        cells = next;
        locked = pins;
        blocked = obstacles;
        tick = snapshot.tick;
        revision++;
      },
      reset() {
        available();
        cells = start.slice();
        locked = new Uint8Array(size);
        blocked = new Uint8Array(size);
        tick = 0;
        revision++;
      }
    });
  }

  function paint({ mode = 'glyph', tiles, glyphs } = {}) {
    check(['glyph', 'pixel'].includes(mode) && Array.isArray(tiles) && integer(tiles.length, 2, 256) &&
      (glyphs === undefined || record(glyphs) && Object.keys(glyphs).length <= 256),
    'paint needs a glyph or pixel mode and a tile for each state');
    const font = mode === 'glyph' ? fontMap(load('KIT.ascii.atlas')(),glyphs) : null;
    const cellW = font ? 6 : 1, cellH = font ? 8 : 1;
    const parsed = Array.from(tiles, tile => {
      if (tile === null) return null;
      check(record(tile) && Object.keys(tile).every(key => ['glyph', 'color', 'background'].includes(key)) &&
        (font ? typeof tile.glyph === 'string' && font.has(tile.glyph) : tile.glyph === undefined),
      'each tile needs a known glyph in glyph mode and a valid color');
      return { bits: font?.get(tile.glyph), fg: color(tile.color),
        bg: tile.background === undefined ? null : color(tile.background) };
    });
    function layout(frame) {
      dimensions(frame?.width, frame?.height, frame?.states);
      check(frame.states === parsed.length && sequence(frame.cells) && frame.cells.length === frame.width * frame.height &&
        (Array.isArray(frame.cells) ? Array.from(frame.cells) : frame.cells)
          .every(n => integer(n, 0, parsed.length - 1)), 'frame and tile alphabet must match');
      return { w: frame.width * cellW, h: frame.height * cellH };
    }
    const indices=parsed.map(tile=>{
      if(!tile)return null;
      const bits=tile.bits?Array.from(tile.bits):[1];
      const visible=background=>I.palettePixels(bits,background,!!tile.fg[3],!!tile.bg?.[3]);
      return [visible(false),visible(true)];
    });
    function pixels(frame,background,visit){
      for(let i=0;i<frame.cells.length;i++){
        const id=frame.cells[i],tile=parsed[id];
        if(!tile)continue;
        for(const code of indices[id][+background]){
          const {x,y,z}=I.mapPixel(i,frame.width,cellW,cellH,code);
          if(visit(x,y,z?tile.bg:tile.fg)===false)return false;
        }
      }
      return true;
    }
    function raster(frame, { scale = 1 } = {}) {
      const size = layout(frame), w = size.w * scale, h = size.h * scale;
      check(integer(scale, 1, 8) && w * h <= (1 << 22), 'raster exceeds its pixel budget');
      const rgba = new Uint8Array(w * h * 4);
      pixels(frame, true, (x, y, ink) => {
        for(const at of I.rasterOffsets(x,y,w,scale))rgba.set(ink,at);
      });
      return { w, h, rgba };
    }
    function emit(frame, draw, { origin = [0, 0, 0], across = [.05, 0, 0], down = [0, -.05, 0],
      width, density = 1, emissive = true, depth = true, background = false, maxSplats = 16384 } = {}) {
      const size = layout(frame);
      const vector = v => Array.isArray(v) && v.length === 3 && Array.from(v).every(finite);
      check([origin, across, down].every(vector) && I.area(point(across),point(down)) > 1e-12 &&
        xyz(I.paintPosition(point(origin),point(across),point(down),size.w-.5,size.h-.5)).every(finite) &&
        (width === undefined || finite(width) && width > 0) && finite(density) && density >= 0 &&
        typeof draw?.point === 'function' && [emissive, depth, background].every(value => typeof value === 'boolean') &&
        integer(maxSplats, 1, 100000), 'invalid splat draw settings');
      width ??= I.width(point(across),point(down));
      let emitted = 0;
      const complete = pixels(frame, background, (x, y, ink) => {
        if (!density) return;
        if (emitted === maxSplats) return false;
        const position = xyz(I.paintPosition(point(origin),point(across),point(down),x,y));
        if (draw.point(position, { width, rgb: xyz(I.color(...ink.slice(0,3))),
          density: I.opacity(density,ink[3]), emissive, depth }) === false) return false;
        emitted++;
      });
      return { emitted, truncated: !complete };
    }
    return Object.freeze({ raster, emit });
  }

  function color(value='#ffffff'){
    if(typeof value!=='string'||!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value))
      throw new TypeError('Drawing color must be #rrggbb or #rrggbbaa');
    const rgba=value.slice(1).match(/../g).map(hex=>parseInt(hex,16));
    return rgba.length===3?[...rgba,255]:rgba;
  }
  provide('KIT.glyphGrid.create',create,{partial:true});
  provide('KIT.glyphGrid.paint',paint,{partial:true});
}

  export function fontMap(atlas, custom = {}) {
    const glyphs = new Map();
    atlas.chars.forEach((ch, i) => {
      if (glyphs.has(ch)) return;
      const rows = new Uint8Array(48),
        x = (i % atlas.per) * 6,
        y = Math.floor(i / atlas.per) * 8;
      for (let v = 0; v < 8; v++)
        for (let u = 0; u < 6; u++) rows[v * 6 + u] = atlas.font.data[(y + v) * atlas.font.w + x + u];
      glyphs.set(ch, rows);
    });
    for (const [ch, rows] of Object.entries(custom)) {
      if (
        [...ch].length !== 1 ||
        !Array.isArray(rows) ||
        rows.length > 8 ||
        rows.some(row => typeof row !== 'string' || row.length > 6)
      )
        throw new TypeError('Custom inspection glyphs need up to eight rows of six pixels');
      const data = new Uint8Array(48);
      rows.forEach((row, y) =>
        [...row].forEach((v, x) => {
          data[y * 6 + x] = v === '#' ? 255 : 0;
        })
      );
      glyphs.set(ch, data);
    }
    return glyphs;
  }
