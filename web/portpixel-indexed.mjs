// Studio graph schemas, validation and typed storage stay at the host boundary.
export function installIndexed({ink,load,original,provide}) {
  const I=ink('portpixel_indexed');
  const validator=original('KIT.procedural.graphTypes.validator');
  const valid=validator('raster'),validPalette=validator('palette');
  const finite=Number.isFinite;
  const int = (n,min,max) => Number.isSafeInteger(n) && n>=min && n<=max;
  const tuple = (value,n,check=finite) => Array.isArray(value) && value.length===n && Array.from(value).every(check);
  const plane = (width,height,data) => ({width,height,channels:1,data});
  function view(source) {
    if (!valid(source) || source.width>8192 || source.height>8192 || source.width*source.height>4e6)
      throw new RangeError('Pixel effects need a bounded raster of at most four million pixels');
    return source;
  }

  function channel(source,name) {
    const {width,height,data}=view(source), count=source.channels ?? data.length/(width*height);
    return load('KIT.procedural.raster.channel')(source,{channel:name ?? (count===2 || count===4 ? 'alpha' : 'luma')}).data;
  }

  function prepare(cycles, slot, roles) {
    if (!cycles || Object.getPrototypeOf(cycles) !== Object.prototype)
      throw new TypeError('Palette cycles must be named in an object');
    const claimed = new Set();
    return Object.entries(cycles).map(([name, cycle]) => {
      if (!name.trim() || !cycle || Object.getPrototypeOf(cycle) !== Object.prototype ||
          Object.keys(cycle).some(key => !['role', 'slots', 'range', 'period', 'direction', 'phase'].includes(key)))
        throw new TypeError('Each palette cycle needs a name and cycle settings');
      const { role, slots, range, period, direction = 'forward', phase = 0 } = cycle;
      if (role !== undefined && roles === undefined)
        throw new TypeError('Palette cycles with a local palette need explicit slots or ranges');
      if ([role, slots, range].filter(value => value !== undefined).length !== 1)
        throw new TypeError('Palette cycle ' + name + ' needs one role, list of slots or inclusive range');
      let order = slots;
      if (role !== undefined) order = typeof role === 'string' && Object.hasOwn(roles, role) && roles[role];
      if (range !== undefined) {
        if (!Array.isArray(range) || range.length !== 2 || !Array.from(range).every(Number.isSafeInteger) ||
            range[0] < 0 || range[1] <= range[0] || range[1] - range[0] >= 256)
          throw new RangeError('Palette cycle ' + name + ' needs an increasing range of up to 256 slots');
        order = Array.from({ length: range[1] - range[0] + 1 }, (_, i) => range[0] + i);
      }
      if (!Array.isArray(order) || order.length < 2 || !Number.isFinite(period) || period <= 0 ||
          !['forward', 'reverse'].includes(direction) || !Number.isFinite(phase))
        throw new RangeError('Palette cycle ' + name + ' needs two or more slots, a positive period and valid direction and phase');
      const indices = Array.from(order, slot);
      for (const index of indices) {
        if (claimed.has(index)) throw new RangeError('Palette cycles cannot share a slot within one raster');
        claimed.add(index);
      }
      return { indices, period, direction, phase };
    });
  }

  function samples(source, label, min, max, shape) {
    const {width, height, data} = view(source);
    if ((source.channels ?? data.length / (width * height)) !== 1 ||
        (shape && (width !== shape.width || height !== shape.height)))
      throw new RangeError(label + ' needs one channel on the source grid');
    for (const sample of data) {
      if (!int(sample, min, max)) throw new RangeError(label + ' has an invalid sample');
    }
    return data;
  }

  function paletteBytes(palette, label) {
    if (!validPalette(palette)) throw new TypeError(label + ' needs an indexed palette');
    return Array.from(palette.palette ?? palette, color =>
      load('KIT.procedural.materials.perceptual.parse')(color).map(value=>I.byte(value)));
  }

  function editIndices(source, swatches, {alpha, mask, maskChannel = 'luma', maskThreshold = 128}, label, remap) {
    const original = samples(source, label + ' indices', -1, swatches.length - 1);
    const {width, height, pivot} = source;
    if (pivot !== undefined && !tuple(pivot, 2)) throw new TypeError('Raster pivot needs two finite coordinates');
    const coverage = alpha === undefined ? null : samples(alpha, label + ' alpha', 0, 255, source);
    if (!Number.isFinite(maskThreshold)) throw new RangeError(label + ' mask threshold must be finite');
    if (mask !== undefined && (mask?.width !== width || mask?.height !== height))
      throw new RangeError(label + ' mask must align to the source');
    const gate = mask === undefined ? null : channel(mask, maskChannel);
    const indices = Int16Array.from(original);
    const rgba = new Uint8Array(indices.length * 4);
    for (let i = 0; i < indices.length; i++) {
      const index = original[i];
      if (index < 0) continue;
      const opacity = coverage?.[i] ?? 255;
      indices[i]=I.edit(index,opacity,gate?gate[i]:1,gate?maskThreshold:0,remap(index,i),swatches.length);
      const offset = i * 4;
      rgba.set(swatches[indices[i]], offset);
      rgba[offset + 3] = opacity;
    }
    const geometry = pivot === undefined ? {} : {pivot: [...pivot]};
    return {
      value: {width, height, channels: 4, data: rgba, ...geometry},
      indices: {...plane(width, height, indices), ...geometry}
    };
  }

  function bitplane(source, palette, options = {}) {
    const {bit = 0, mode = 'flip', bank, bankBit = bit} = options;
    if (!['flip', 'clear', 'borrow'].includes(mode) || !int(bit, 0, 7) || !int(bankBit, 0, 7))
      throw new RangeError('Invalid bitplane settings');
    if (mode === 'borrow' && !bank) throw new TypeError('Borrowing a bitplane needs a donor bank');
    const swatches = paletteBytes(palette, 'Bitplane effect');
    const donor = mode === 'borrow' ? samples(bank, 'Bitplane bank', -1, 255, source) : null;
    return editIndices(source,swatches,options,'Bitplane',
      (index,i)=>I.bitplane(index,bit,mode,donor?.[i]??-1,bankBit));
  }

  function paletteFault(source, palette, options = {}) {
    const {swaps = [], stuck} = options;
    const swatches = paletteBytes(palette, 'Palette fault');
    const validSlot = slot => int(slot, 0, swatches.length - 1);
    const destinations = Uint8Array.from({length: swatches.length}, (_, slot) => slot);
    const assigned = new Set();
    function assign(from, to) {
      if (assigned.has(from)) throw new RangeError('Palette fault rules overlap at source slot ' + from);
      assigned.add(from);
      destinations[from] = to;
    }
    if (!Array.isArray(swaps)) throw new TypeError('Palette fault swaps need pairs of palette slots');
    for (const pair of swaps) {
      if (!tuple(pair, 2, validSlot) || pair[0] === pair[1])
        throw new RangeError('Palette fault swap needs two distinct palette slots');
      const [a, b] = pair;
      assign(a, b);
      assign(b, a);
    }
    if (stuck !== undefined) {
      if (!validator('record')(stuck) || !validSlot(stuck.to) ||
          (stuck.from !== undefined && (!Array.isArray(stuck.from) || stuck.from.length > swatches.length ||
            !Array.from(stuck.from).every(validSlot))))
        throw new RangeError('Palette fault stuck rule needs valid from and to slots');
      const from = stuck.from ?? Array.from(destinations.keys());
      for (const slot of from) assign(slot, stuck.to);
    }
    return editIndices(source, swatches, options, 'Palette fault', index => destinations[index]);
  }

  function paletteCycle(source, palette, {cycles = {}, time = 0, alpha} = {}) {
    if (!Number.isFinite(time)) throw new RangeError('Palette cycle time must be finite');
    const label = 'Palette cycle', swatches = paletteBytes(palette, label);
    const groups = prepare(cycles, index => {
      if (!int(index, 0, swatches.length - 1)) throw new RangeError('Palette cycle slot is out of range');
      return index;
    }, palette.roles ?? undefined);
    const active = swatches.slice();
    for(const {indices,period,direction,phase} of groups){
      const shift=I.offset(time,period,phase,indices.length,direction==='forward');
      indices.forEach((slot,i)=>{ active[slot]=swatches[indices[I.donor(i,shift,indices.length)]]; });
    }
    const result = editIndices(source, active, {alpha: alpha ?? undefined}, label, index => index);
    return { ...result, palette: active.map(color => '#' + color.map(byte => byte.toString(16).padStart(2, '0')).join('')) };
  }


  const prefix='KIT.procedural.pixelEffects.';
  const runs={
    bitplane:({source,palette,bank,options})=>bitplane(source,palette,{...options,bank:bank??options.bank}),
    paletteFault:({source,palette,options})=>paletteFault(source,palette,options),
    paletteCycle:({source,palette,cycles,alpha,options},{time})=>
      paletteCycle(source,palette,{time,...options,cycles,alpha:alpha??options.alpha})
  };
  for(const [name,fn] of Object.entries({bitplane,paletteFault,paletteCycle})){
    provide(prefix+name,fn,{partial:true});
    provide(prefix+'operations.fx%2E'+name+'.run',runs[name],{partial:true});
  }
}
