import {json as clone} from './portfield-data.mjs';
export function installLayout({ink,load,provide}){
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const I=ink('portfield_layout');
  const EPS = 1e-8,
    axes = ['x', 'y', 'z'],
    keyOK = key => typeof key === 'string' && key.length > 0 && key.length <= 120,
    number = x => Number.isFinite(x) && Math.abs(x) <= 1e6,
    count = (n, max) => Number.isSafeInteger(n) && n >= 1 && n <= max,
    vector = p => Array.isArray(p) && p.length === 3 && p.every(number);
  function fail(message) {
    throw new Error('Shape grammar: ' + message);
  }
  function axisOf(name) {
    const axis = axes.indexOf(name);
    if (axis < 0) fail('expected x, y, or z axis');
    return axis;
  }
  function interval(bounds, axis, lo, hi) {
    const min = bounds.min.slice(), max = bounds.max.slice();
    min[axis] = lo;
    max[axis] = hi;
    return { min, max };
  }
  function keys(entries) {
    if (!Array.isArray(entries) || entries.length < 1 || entries.length > 4096 ||
      entries.some(entry => !keyOK(entry?.key)) || new Set(entries.map(entry => entry.key)).size !== entries.length
    ) fail('operations need unique named entries');
    return entries;
  }
  function rootBounds(bounds) {
    if (!vector(bounds?.min) || !vector(bounds?.max) || bounds.min.some((v, i) => bounds.max[i] - v <= EPS))
      fail('scope requires positive finite XYZ bounds');
    return { min: bounds.min.slice(), max: bounds.max.slice() };
  }
  function expand(scope, rules, { seed = 0, pinSets = {}, maxSteps = 30000, maxParts = 12000, maxDepth = 40 } = {}) {
    if (
      !rules || typeof rules !== 'object' || Array.isArray(rules) ||
      !pinSets || typeof pinSets !== 'object' || Array.isArray(pinSets) ||
      !keyOK(scope?.id ?? 'scope') || !Number.isSafeInteger(seed) ||
      !count(maxSteps, 200000) || !count(maxParts, 40000) || !count(maxDepth, 96)
    ) fail('invalid rules, scope, seed, or work limits');
    const bounds = rootBounds(scope?.bounds),
      parts = [], sockets = [], outputKeys = new Set();
    let steps = 0;
    function output(path, label, value, list) {
      if (label !== undefined) {
        if (!keyOK(label)) fail('output keys must be nonempty names');
        path = [...path, label];
      }
      const key = JSON.stringify(path);
      if (outputKeys.has(key)) fail('duplicate output key ' + key);
      if (parts.length + sockets.length >= maxParts) fail('output exceeds its part budget');
      outputKeys.add(key);
      list.push({ key, path, ...value });
    }
    function split(node, box, path, depth) {
      const axis = axisOf(node.axis),
        lo = box.min[axis], hi = box.max[axis],
        entries = keys(node.parts),
        portions = entries.map(entry => ({
          size: entry.size ?? 0, weight: entry.weight ?? (entry.size === undefined ? 1 : 0)
        }));
      if (portions.some(({ size, weight }) => !number(size) || !number(weight) || size < 0 || weight < 0 || (!size && !weight)))
        fail('split sizes and weights must be nonnegative with a positive contribution');
      const plan=I.partition(lo,hi,portions);
      if(plan.error)fail('split dimensions do not fit the scope');
      for(const {id,low,high} of plan.slots){
        const entry=entries[id];
        visit(entry.use,interval(box,axis,low,high),[...path,entry.key],depth+1);
      }
    }
    function proportion(node, box, path, depth) {
      const { plane = ['x', 'y'], use = null, seam = null, ratio, depth: levels, axis, recurse, majorAt, gap,
        minSpan } = node;
      if (!Array.isArray(plane) || plane.length !== 2 || plane[0] === plane[1])
        fail('proportion needs two distinct axes');
      const dims = Array.from(plane, axisOf);
      const layout = load('KIT.procedural.proportions.subdivide')({
        min: dims.map(dim => box.min[dim]), max: dims.map(dim => box.max[dim])
      }, { ratio, depth: levels, axis, recurse, majorAt, gap, minSpan });
      steps += layout.nodes.length - 1;
      if (steps > maxSteps) fail('execution exceeds its step or depth budget');
      function place(region, production) {
        const min = box.min.slice(), max = box.max.slice();
        for (const [i, dim] of dims.entries()) {
          min[dim] = region.bounds.min[i];
          max[dim] = region.bounds.max[i];
        }
        visit(production, { min, max }, [...path, ...region.path], depth + region.depth + 1);
      }
      for (const leaf of layout.leaves) {
        const side = leaf.path.at(-1);
        place(leaf, side && Object.hasOwn(node, side) ? node[side] : use);
      }
      if (seam !== null) for (const cut of layout.seams) {
        const dim = cut.axis === 'u' ? 0 : 1;
        if (cut.bounds.max[dim] - cut.bounds.min[dim] > EPS) place(cut, seam);
      }
    }
    function repeat(node, box, path, depth) {
      const axis = axisOf(node.axis),
        pitch = node.pitch, gap = node.gap ?? 0,
        lo = box.min[axis], hi = box.max[axis];
      if (!number(pitch) || pitch <= EPS || !number(gap) || gap < 0) fail('repeat needs a positive pitch and nonnegative gap');
      if (node.pinSet !== undefined && (!keyOK(node.pinSet) || node.pins !== undefined)) fail('repeat needs either a named pin set or inline pins');
      const specified = node.pinSet === undefined ? node.pins ?? [] : (Object.hasOwn(pinSets, node.pinSet) ? pinSets[node.pinSet] : []);
      if (!Array.isArray(specified) || specified.length > 4096) fail('repeat pins must be a bounded list');
      const ids = new Set(),
        pins = specified.map(pin => {
          if (!keyOK(pin?.id) || ids.has(pin.id) || !number(pin.at) || !number(pin.span) || pin.span <= EPS)
            fail('repeat pins need unique IDs, positions and positive spans');
          ids.add(pin.id);
          return {at:pin.at,span:pin.span};
        });
      const plan=I.pins(lo,hi,pins);
      if(plan.error)fail('repeat pins overlap or leave the scope');
      function bays(a,b,left,right){
        const cells=I.bays(a,b,pitch,gap,maxSteps-steps,!left&&Boolean(right));
        if(cells.error===1)fail('repeat exceeds its step budget');
        if(cells.error===2)throw Error('Fitted courses need finite positive spans, units and a bounded budget');
        const namespace=JSON.stringify([left??null,right??null]);
        for(const {id,low,high} of cells.slots){
          if(high-low<=EPS)fail('repeat gap consumes a fitted cell');
          visit(node.use,interval(box,axis,low,high),[...path,'bay',namespace,id],depth+1);
        }
      }
      let at=lo,previous=null;
      for(const {id,low,high} of plan.slots){
        const pin=specified[id];
        bays(at,low,previous,pin.id);
        visit(pin.use??node.pinUse??node.use,interval(box,axis,low,high),[...path,'pin',pin.id],depth+1);
        at=high;
        previous=pin.id;
      }
      bays(at, hi, previous, null);
    }
    function visit(operation, box, path, depth) {
      if (++steps > maxSteps || depth > maxDepth) fail('execution exceeds its step or depth budget');
      if (operation === null) return;
      if (typeof operation === 'string') {
        if (!Object.hasOwn(rules, operation)) fail('unknown production ' + operation);
        visit(rules[operation], box, path, depth + 1);
        return;
      }
      if (!operation || typeof operation !== 'object' || Array.isArray(operation)) fail('invalid production');
      switch (operation.op) {
        case 'emit': {
          const { role, key, data = {} } = operation;
          if (!keyOK(role)) fail('emitted pieces need a role');
          const {center,half}=I.piece(box);
          output(path, key, { role, bounds: box, center, half, data: clone(data) }, parts);
          break;
        }
        case 'socket': {
          const { name, key = name, side = 'max', at = [0.5, 0.5, 0.5], axis: which = 'z', data = {} } = operation,
            axis = axisOf(which);
          if (!keyOK(name) || !['min', 'max'].includes(side) || !vector(at) || at.some(v => v < 0 || v > 1))
            fail('sockets need a name, a face and normalized XYZ offsets');
          const face=I.socket(box,axis,side==='max',at);
          output(path,key,{name,...face,data:clone(data)},sockets);
          break;
        }
        case 'group':
          for (const child of keys(operation.children)) visit(child.use, box, [...path, child.key], depth + 1);
          break;
        case 'split':
          split(operation, box, path, depth);
          break;
        case 'proportion':
          proportion(operation, box, path, depth);
          break;
        case 'repeat':
          repeat(operation, box, path, depth);
          break;
        case 'inset': {
          const margin = operation.margin ?? 0,
            both = number(margin) ? [margin, margin, margin] : margin,
            low = operation.min ?? both, high = operation.max ?? both;
          if (!vector(low) || !vector(high) || [...low, ...high].some(v => v < 0))
            fail('insets need nonnegative XYZ margins');
          const next=I.inset(box,low,high);
          if (next.min.some((v, i) => next.max[i] - v <= EPS)) {
            if (!operation.optional) fail('inset consumes its scope');
          } else visit(operation.use, next, path, depth + 1);
          break;
        }
        case 'choice': {
          const options = keys(operation.options),
            weights = options.map(option => option.weight ?? 1);
          if (weights.some(w => !number(w) || w <= 0)) fail('choices need positive weights');
          const chars=JSON.stringify(path).split('').map(c=>c.charCodeAt(0));
          const chosen=options[I.option(weights,chars,seed>>>0)];
          visit(chosen.use, box, [...path, chosen.key], depth + 1);
          break;
        }
        default:
          fail('unknown operation ' + operation.op);
      }
    }
    visit(scope.symbol, bounds, [scope.id ?? 'scope'], 0);
    return freeze({ parts, sockets, work: { steps } });
  }

  const indices={x:0,y:1,z:2};
  function symmetry(scope, rules, {
    mode = 'mirror', axis = mode === 'mirror' ? 'x' : 'y', count = mode === 'mirror' ? 2 : 3,
    origin = [0, 0, 0], copies = [], seed = 0, maxParts = 12000, ...options
  } = {}) {
    if (!['mirror', 'radial'].includes(mode) || !Object.hasOwn(indices, axis) ||
      !Number.isSafeInteger(count) || count < 2 || count > 64 || (mode === 'mirror' && count !== 2) ||
      !vector(origin) || !Number.isSafeInteger(seed) || !Array.isArray(copies) || copies.length > count ||
      !Number.isSafeInteger(maxParts) || maxParts < 1 || maxParts > 40000)
      throw new Error('Symmetric grammar needs a known axis, origin and bounded copies');
    const replacements = new Map();
    for (const item of copies) {
      const { index, symbol, offset = [0, 0, 0], turn = 0, scale = 1, seed } = item ?? {};
      if (!Number.isSafeInteger(index) || index < 0 || index >= count || replacements.has(index) ||
        (symbol !== undefined && (typeof symbol !== 'string' || !symbol || symbol.length > 120)) ||
        !vector(offset) || !Number.isFinite(turn) || !Number.isFinite(scale) || scale <= 0 || scale > 1000 ||
        (seed !== undefined && !Number.isSafeInteger(seed))) throw new Error('Invalid symmetric grammar copy');
      replacements.set(index, { symbol, offset, turn, scale, seed });
    }
    const A = indices[axis], parts = [], sockets = [],
      build = (symbol, chosenSeed) => load('KIT.procedural.grammar.expand')({ ...scope, symbol }, rules,
        { ...options, seed: chosenSeed, maxParts });
    let common, work = 0;
    for (let index = 0; index < count; index++) {
      const { symbol, offset = [0, 0, 0], scale = 1, turn = 0, seed: customSeed } = replacements.get(index) ?? {};
      const layout = symbol !== undefined || customSeed !== undefined
        ? build(symbol ?? scope.symbol, customSeed ?? seed)
        : common ?? (common = build(scope.symbol, seed));
      if (parts.length + sockets.length + layout.parts.length + layout.sockets.length > maxParts)
        throw new Error('Symmetric grammar exceeds its part budget');
      const copy=I.transform(A,mode==='radial',index,count,origin,offset,scale,turn,
        layout.parts.map(v=>v.bounds),layout.sockets.map(({point,normal})=>({point,normal})));
      const key = record => {
          const path = [record.path[0], 'copy:' + index, ...record.path.slice(1)];
          return { path, key: JSON.stringify(path), copy: index };
        };
      for(const [i,part] of layout.parts.entries())parts.push({...part,...key(part),
        center:copy.centers[i],half:copy.halves[i],axes:copy.axes,bounds:copy.parts[i],handedness:copy.mirror?-1:1});
      for(const [i,socket] of layout.sockets.entries())sockets.push({...socket,...key(socket),...copy.sockets[i]});
      work += layout.work.steps;
    }
    return freeze({ parts, sockets, work: { steps: work } });
  }

  // Production dispatch and the proportion service still live in the host.
  provide('KIT.procedural.grammar.expand',expand,{partial:true});
  provide('KIT.procedural.grammar.symmetry',symmetry,{partial:true});
}
