// Typed array and metadata adapters derived from Studio splat-provenance.js and curve-lod.js.
export function installProvenance({load,provide},I){
  const guards=new WeakMap(),compiled=new WeakSet();
  const guardKey=(object,part,transition)=>JSON.stringify([object,part??null,transition]);
  function protection(guard){
    if(guard===undefined||guard===false)return;
    if(compiled.has(guard))return guard;
    if(guards.has(guard))return guards.get(guard);
    if(guard?.format!=='ink-studio/protected-lod-guard'||guard.version!==1||!Array.isArray(guard.holds)||guard.holds.length>512)
      throw new TypeError('Expected a version 1 protected LOD guard with up to 512 holds');
    const holds=new Map(),name=load('TargetSelectors.name');
    for(const row of guard.holds){
      if(!name(row?.object)||!(row.part===null||name(row.part))||typeof row.transition!=='string'||
        !Array.isArray(row.features)||!I.guard(row.transition,row.features.length)||!Array.from(row.features).every(name))
        throw new TypeError('Invalid protected LOD hold');
      const key=guardKey(row.object,row.part,row.transition);
      if(holds.has(key))throw new RangeError('Duplicate protected LOD hold for '+key);
      const {first}=I.dictionary(row.features.map(value=>JSON.stringify(value)));
      holds.set(key,Object.freeze(Array.from(first,i=>row.features[i])));
    }
    const result=Object.freeze({features:(...args)=>holds.get(guardKey(...args))});
    compiled.add(result);
    guards.set(guard,result);
    return result;
  }
  provide('KIT.protectedLOD.prepare',protection);
  provide('KIT.protectedLOD.active',(world,setting)=>protection(setting??world.protectedLOD));
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const number = (value, lo, hi) => typeof value==='number'&&I.range(value,lo,hi);
  function check(ok, message) {
    if (!ok) throw new RangeError('Curve LOD: ' + message);
  }
  function range(value, name) {
    check(Array.isArray(value) && value.length === 2 && number(value[0], 0, 16) &&
      number(value[1], 0, 16) && value[0] < value[1], name + ' needs two increasing art-pixel thresholds in [0, 16]');
    return value.slice();
  }
  function prepare(value) {
    if (value === undefined || value === false) return;
    if (value === true) value = { simplify: [.16, .38] };
    check(record(value) && Object.keys(value).every(key => key === 'simplify' || key === 'aggregate'),
      'expected simplify or aggregate settings');
    const simplify = value.simplify === false || value.simplify === undefined ? undefined : range(value.simplify, 'simplification');
    const aggregate = value.aggregate;
    if (aggregate === undefined || aggregate === false) return simplify ? { simplify } : undefined;
    check(record(aggregate) && Object.keys(aggregate).every(key =>
      ['transition', 'pitch', 'width', 'color', 'opacity', 'samples', 'coverage'].includes(key)), 'invalid aggregate settings');
    const { pitch, width, color, opacity, samples = 24, transition = [.48, 1.35] } = aggregate;
    check((pitch === undefined || number(pitch, 1e-6, 1e5)) &&
      (width === undefined || number(width, 2e-6, 200)) &&
      (opacity === undefined || number(opacity, 0, 1)) && Number.isSafeInteger(samples) && samples >= 4 && samples <= 64,
    'invalid aggregate pitch, width, opacity or sample count');
    let coverage;
    if (aggregate.coverage !== undefined) {
      const value = aggregate.coverage === true ? {} : aggregate.coverage;
      check(record(value) && Object.keys(value).every(key => key === 'width' || key === 'spacing') &&
        pitch === undefined && aggregate.transition === undefined,
      'coverage needs width and spacing ranges instead of an aggregate pitch or transition');
      coverage = { width: range(value.width ?? [.45,.85], 'strand width'),
        spacing: range(value.spacing ?? [.42,.85], 'strand spacing') };
    }
    return { simplify, aggregate: { pitch, width, color, opacity, samples, coverage,
      transition: range(transition, 'aggregate transition') } };
  }

  function remap(records, indexAt) {
    if (!records?.length) return [];
    function span([first, end]) {
      const start = indexAt(first);
      if (start === undefined) return;
      for (let i = first + 1; i < end; i++) if (!I.contiguous(indexAt(i)??NaN,start,i,first)) return;
      return [start, I.spanEnd(start,end,first)];
    }
    return records.flatMap(({ simplify, runs, aggregate, shadow }) => {
      const kept = runs.map(span).filter(Boolean);
      function remapGroup(group) {
        if (!group) return;
        const proxy = span(group.proxy), detail = group.detail.map(span);
        if (proxy && detail.every(Boolean)) return { ...group, proxy, detail };
      }
      const coarse = remapGroup(aggregate), caster = remapGroup(shadow);
      return kept.length || coarse || caster ? [{ simplify, runs: kept, aggregate: coarse, shadow: caster }] : [];
    });
  }

  const tables = [['objectIds', 'objects'], ['materialIds', 'materials'], ['targetIds', 'targets']];
  const channels = [['normals', 3, Float32Array], ['shadingNormals',3,Float32Array], ['paintedEmission',3,Float32Array],
    ['inkControls',4,Float32Array], ['muteEmission', 1, Uint8Array], ['paintFinish', 13, Float32Array]];
  function remapSpills(sources, to) {
    return sources.flatMap(source => {
      const rows = [];
      for (let k = 0; k < source.rows.length; k += 2) {
        const index = to(source.rows[k]);
        if (index !== undefined) rows.push(index, source.rows[k + 1]);
      }
      return rows.length ? [{ ...source, rows }] : [];
    });
  }
  const identityCache = new WeakMap();
  const curveLod=remap;
  const perSplat = [['data', 16, Float32Array], ['attr', 4, Float32Array], ['fine', 12, Float32Array],
    ['pix', 8, Float32Array], ['surfaceData', 8, Float32Array], ['materialAlbedo', 1, Uint32Array],
    ['opticalSplats', 12, Float32Array], ['curveClips', 12, Float32Array], ['curveMaterials', 4, Float32Array],
    ['curveLighting', 7, Float32Array], ['curveTiming', 8, Float64Array], ['curvePattern', 16, Float64Array], ['curveShadows', 1, Uint8Array],
    ['curveStations', 7, Float64Array], ['curveRest',16,Float32Array], ['curveShadowOptics', 1, Float32Array], ['materialPixelStyles', 4, Float32Array],
    ['shadowLod', 6, Float32Array], ['splatLodProtected', 1, Uint8Array]];
  function targetKey(target) {
    const labels = [target.entity, target.surface, target.prefabs, target.tags, target.medium, target.mediumKind];
    const flags=I.flags(target.mark!==undefined,target.markLayer!==undefined,target.part!==undefined,target.castsShadow!==undefined);
    if(flags&1)labels.push(target.mark,target.markLayer);
    if(flags&2)labels.push(target.part);
    if(flags&4)labels.push(target.castsShadow);
    return JSON.stringify(labels);
  }

  const validId = value => typeof value === 'string' && I.valid(value.length,value.trim().length);
  function restData(world) {
    const base = world.anim?.base;
    return world.rest ?? (base instanceof Float32Array && I.baseFits(base.length,world.count) ? base : world.data);
  }

  function identities(world, { fresh = false } = {}) {
    const rest = restData(world);
    const authored = world.splatIds, metadata = world.renderMetadata, count = world.count;
    const prior = identityCache.get(rest);
    if (!fresh && prior && prior.authored === authored && prior.metadata === metadata && prior.count === count) return prior.index;
    const selectors=load('TargetSelectors');
    const { row } = selectors.index(world);
    const ids = new Array(count), rows = new Map();
    for (let i = 0; i < count; i++) {
      const target = row(i), owner = target.entity ?? target.object;
      const offset = i*16;
      const x = rest[offset], y = rest[offset+1], z = rest[offset+2];
      const id = validId(authored?.[i]) ? authored[i] :
        owner != null && I.finite(x,y,z)
          ? 'rest:' + JSON.stringify([owner,target.part ?? null,x,y,z]) : undefined;
      if (!validId(id)) continue;
      ids[i] = id;
      rows.set(id,I.duplicate(rows.has(id),i));
    }
    const index = Object.freeze({
      idAt: i => rows.get(ids[i]) === i ? ids[i] : undefined,
      ambiguous: i => rows.get(ids[i]) === -1,
      rowOf: id => rows.get(id) ?? -1
    });
    identityCache.set(rest,{ authored, metadata, count, index });
    return index;
  }

  function keyEncoder() {
    const identities=new Map();
    return value=>{
      if(typeof value==='string')return JSON.stringify(value);
      if(typeof value==='number')return 'n'+value;
      if(!identities.has(value))identities.set(value,identities.size);
      return 'o'+identities.get(value);
    };
  }

  function mergeTables(parts,read,encode){
    const groups=parts.map(read),values=groups.flat();
    const keys=values.map((value,i)=>encode(value,i));
    const {first,ids}=I.dictionary(keys);
    const slices=I.spans(groups.map(group=>group.length));
    return {values:Array.from(first,i=>values[i]),
      tables:slices.map(({dest,end})=>ids.slice(dest,dest+end))};
  }

  // Preserve SameValueZero and object identity on the host. Ink assigns dense
  // one-based slots and records the first occurrence of each canonical key.
  function fromRecords(records){
    const result={normals:new Float32Array(records.length*3)};
    const objects=[],materials=[],targets=[],encode=keyEncoder();
    const key=value=>value==null||value===''?'':encode(value);
    for(let i=0;i<records.length;i++){
      const {owner,material,surface,target,normal}=records[i];
      objects.push(owner);
      materials.push(material);
      targets.push(surface||target?{...(surface&&{surface}),...target}:null);
      if(normal)result.normals.set(normal,i*3);
    }
    for(const [ids,names,values] of [['objectIds','objects',objects],['materialIds','materials',materials],['targetIds','targets',targets]]){
      const slots=I.dictionary(values.map(v=>values===targets?(v?targetKey(v):''):key(v)));
      if(!slots.first.length)continue;
      result[ids]=Uint32Array.from(slots.ids);
      result[names]=[null,...Array.from(slots.first,i=>values[i])];
    }
    return result;
  }

  function combineMetadata(parts, count) {
    if (!parts.some(part => part.renderMetadata)) return undefined;
    const result = {};
    for (const [rows, names] of tables) {
      if (!parts.some(part => part.renderMetadata?.[rows])) continue;
      const key=names==='targets'?targetKey:keyEncoder();
      const table=mergeTables(parts,part=>part.renderMetadata?.[rows]?
        Array.from(part.renderMetadata[names]??[]).slice(1):[],(name,i)=>name==null?'a'+i:key(name));
      const out=new Uint32Array(count);
      for(const [i,{dest,end}] of I.spans(parts.map(p=>p.count)).entries()){
        const source=parts[i].renderMetadata?.[rows];
        if(source)out.set(I.remap(Array.from(source.slice(0,end)),[0,...table.tables[i]]),dest);
      }
      result[rows]=out;
      result[names]=[null,...table.values.map(v=>v??null)];
    }
    for (const [key, stride, Type] of channels) {
      if (!parts.some(part => part.renderMetadata?.[key])) continue;
      const out = new Type(count * stride);
      let offset = 0;
      for (const part of parts) {
        const input = part.renderMetadata?.[key];
        if (input) out.set(input.subarray(0, part.count * stride), offset * stride);
        offset += part.count;
      }
      result[key] = out;
    }
    const spills = [];
    let offset = 0;
    for (const part of parts) {
      if (part.renderMetadata?.paintSpills)
        spills.push(...remapSpills(part.renderMetadata.paintSpills, index => index + offset));
      offset += part.count;
    }
    if (spills.length) result.paintSpills = spills;
    return result;
  }

  function join(parts, options = {}) {
    if (!Array.isArray(parts) || parts.some(part => !Number.isSafeInteger(part?.count) || part.count < 0 ||
        !(part.data instanceof Float32Array) || part.data.length < part.count * 16 || part.anim || part.rest ||
        part.pixAnchors || part.effectParticles?.length || part.sortRanges?.length))
      throw new TypeError('Expected native splat chunks without external per-splat animation or draw ranges');
    const { pal = parts.find(part => part.pal)?.pal, ...meta } = options;
    if (pal && parts.some(part => part.pal && (part.pal.length !== pal.length || part.pal.some((color, i) => color !== pal[i]))))
      throw new RangeError('Joined splat chunks must share a palette');
    const count = parts.reduce((n, part) => n + part.count, 0);
    const result = { ...meta, ...(pal && { pal }), count };
    if (parts.some(part => part.curveSplats)) result.curveSplats = true;
    const footprintAPI = load('SplatFootprints');
    const footprints = footprintAPI.join(parts);
    if (footprints) result.splatFootprints = footprints;
    const copies=I.spans(parts.map(part=>part.count));
    if(parts.some(part=>part.engraving)){
      const api=load('Engraving'),layouts=parts.map(part=>api.validate(part));
      const table=mergeTables(layouts,b=>b?.styles??[],s=>JSON.stringify(s));
      if(table.values.length>16)throw new RangeError('Engraving: exceeds 16 joined styles');
      const ids=new Uint16Array(count),anchors=new Float32Array(count*3),frames=new Float32Array(count*6);
      for(const [i,{dest}] of copies.entries()){
        const b=layouts[i];
        if(!b)continue;
        const remap=[0,...table.tables[i]];
        for(let j=0;j<b.indices.length;j+=4096)
          ids.set(I.remap(Array.from(b.indices.subarray(j,j+4096)),remap),dest+j);
        anchors.set(b.anchors,dest*3);
        frames.set(b.restFrames,dest*6);
      }
      result.engraving=api.layout(count,table.values,ids,anchors,frames);
    }
    for (const [key, stride, Type] of perSplat) {
      if (key !== 'data' && !parts.some(part => part[key])) continue;
      const out = result[key] = new Type(count * stride);
      for (const [i,{end,dest}] of copies.entries()) {
        const input=parts[i][key];
        if(input)out.set(input.subarray(0,end*stride),dest*stride);
      }
    }

    const moving=[],back=[],splatIds=[],surfaces=[],paintRows=[],paintDecals=[];
    const withIds=parts.some(part=>part.splatIds??part.ids);
    const palette=mergeTables(parts,p=>(p.ramps??[]).map((v,i)=>[p.rampOff?.[i]??false,v]),v=>JSON.stringify(v));
    const patterns=mergeTables(parts,p=>p.pats??[],keyEncoder());
    const ramps=palette.values.map(v=>v[1]),rampOff=palette.values.map(v=>v[0]),pats=patterns.values;
    let offset = 0, curveGroups = 0;
    const curvePrograms = [
      ['curveTiming', 'curveTimePrograms', 8, []],
      ['curvePattern', 'curvePatternPrograms', 16, []],
      ['curveStations', 'curveStrands', 7, []]
    ];
    const curveDetail = [];
    const curveAPI = result.curveSplats && load('KIT.curveSplats.renderKernel');
    for (const [partIndex,part] of parts.entries()) {
      if (part.curveLod) curveDetail.push(...curveLod(part.curveLod, i => offset + i));
      if (curveAPI && part.curveSplats) curveAPI.joinGroups(result.data, offset, part.count, () => ++curveGroups);
      for (const [rows, name, stride, programs] of curvePrograms) {
        if (!part[rows]?.length || !part[name]?.length) continue;
        const first = programs.length;
        for (const program of part[name]) programs.push(program);
        for(let i=0;i<part.count;i+=4096){
          const batch=Array.from({length:Math.min(4096,part.count-i)},(_,k)=>result[rows][(offset+i+k)*stride]);
          I.shift(batch,first).forEach((value,k)=>{if(batch[k])result[rows][(offset+i+k)*stride]=value;});
        }
      }
      const base = surfaces.length;
      for (const surface of part.surfaces ?? []) surfaces.push(surface);
      const remapRamps=palette.tables[partIndex],remapPatterns=patterns.tables[partIndex];
      if(result.pix||result.surfaceData||result.shadowLod)for(let i=0;i<part.count;i+=2048){
        const batch=Array.from({length:Math.min(2048,part.count-i)},(_,k)=>{
          const q=(offset+i+k)*8;
          return {surface:result.surfaceData?.[q]??0,ramp:result.pix?.[q]??0,
            pattern:result.pix?.[q+2]??0,shadow:result.shadowLod?.[(offset+i+k)*6+3]??0};
        });
        I.bindings(batch,base,remapRamps??[],remapPatterns??[]).forEach((slots,k)=>{
          const q=(offset+i+k)*8;
          if(batch[k].shadow)result.shadowLod[(offset+i+k)*6+3]=slots.shadow;
          if(batch[k].surface)result.surfaceData[q]=slots.surface;
          if(batch[k].ramp){result.pix[q]=slots.ramp;result.pix[q+2]=slots.pattern;}
        });
      }
      if(withIds)for(let i=0;i<part.count;i++)splatIds.push((part.splatIds??part.ids)?.[i]??null);
      for (const i of I.offsetRows(Array.from(part.moving??[]),offset)) moving.push(i);
      for (const i of I.offsetRows(Array.from(part.back??[]),offset)) back.push(i);
      for (const row of part.paintDecals ?? []) paintDecals.push({ ...row, index: offset + row.index });
      for (const row of part.paintCorrections?.rows ?? []) paintRows.push({ ...row, index: offset + row.index });
      offset += part.count;
    }
    for (const [, name, , programs] of curvePrograms) if (programs.length) result[name] = programs;
    if (curveDetail.length) result.curveLod = curveDetail;
    if (result.surfaceData) result.surfaces = surfaces;
    if (result.pix) Object.assign(result, { ramps, rampOff, pats });
    if (withIds) result.splatIds = Object.freeze(splatIds);
    if (paintDecals.length) result.paintDecals = paintDecals;
    if (paintRows.length) result.paintCorrections = bindPaint(paintRows);
    return Object.assign(result, { renderMetadata: combineMetadata(parts, count),
      moving: Int32Array.from(moving), back: Int32Array.from(back) });
  }

  function harmonicRows(input,count,transfer) {
    const {degree,dc,sh,linear,normals,available}=input, terms=I.terms(degree);
    return {...input,count,dc:transfer(dc,3,Float32Array),sh:transfer(sh,terms*3,Float32Array),
      ...(available&&{available:transfer(available,1,Uint8Array)}),
      ...(linear&&{linear:transfer(linear,1,Uint8Array)}),...(normals&&{normals:transfer(normals,3,Int8Array)})};
  }

  function subset(world, selection) {
    const indices = Array.from(selection);
    if (indices.some(i=>!Number.isSafeInteger(i))||!I.validSelection(indices,world.count))
      throw new RangeError('A splat subset needs distinct indices from the world');
    const result = { ...world, count: indices.length };
    if (world.splatFootprints) {
      const api = load('SplatFootprints');
      result.splatFootprints = api.subset(world,indices);
    }
    if(world.engraving){const api=load('Engraving');result.engraving=api.subset(world,indices);}
    if ((result.renderSdfs || result.referenceSdfs) && (indices.length !== world.count || indices.some((index,i)=>index !== i))) {
      delete result.renderSdfs;
      delete result.referenceSdfs;
    }
    const remap = new Map(indices.map((source, i) => [source, i]));
    if (world.curveLod) result.curveLod = curveLod(world.curveLod, i => remap.get(i));
    if (world.splatBakedEmission) {
      result.splatBakedEmission = new Map();
      for (const [source, linear] of world.splatBakedEmission)
        if (remap.has(source)) result.splatBakedEmission.set(remap.get(source), linear);
    }
    const copies=I.gather(indices);
    function take(source, stride, Type) {
      const out = new Type(indices.length * stride);
      for(const {first,end,dest} of copies)out.set(source.subarray(first*stride,end*stride),dest*stride);
      return out;
    }
    for (const [key, stride, Type] of perSplat) if (world[key]) result[key] = take(world[key], stride, Type);
    if (world.rest instanceof Float32Array) result.rest = take(world.rest,16,Float32Array);
    if (world.gaussianHarmonics) result.gaussianHarmonics=harmonicRows(world.gaussianHarmonics,indices.length,take);
    if (world.renderMetadata) {
      const source = world.renderMetadata, meta = result.renderMetadata = { ...source };
      for (const [key, stride, Type] of channels) if (source[key]) meta[key] = take(source[key], stride, Type);
      if (source.paintSpills) meta.paintSpills = remapSpills(source.paintSpills, index => remap.get(index));
      for (const [key] of tables) if (source[key]) meta[key] = take(source[key], 1, Uint32Array);
    }
    for(const key of ['moving','back']){
      const source=Array.from(world[key]??[]).filter(i=>Number.isInteger(i)&&i>=0&&i<world.count);
      result[key]=Int32Array.from(I.retained(indices,source));
    }
    if (world.splatIds) result.splatIds = Object.freeze(indices.map(i => world.splatIds[i]));
    if (world.paintDecals) result.paintDecals = world.paintDecals.filter(row => remap.has(row.index))
      .map(row => ({ ...row, index: remap.get(row.index) }));
    if (world.paintCorrections) {
      const paintRows = world.paintCorrections.rows.filter(row => remap.has(row.index))
        .map(row => ({ ...row, index: remap.get(row.index) }));
      result.paintCorrections = bindPaint(paintRows);
    }
    return result;
  }

  // Append static rows without changing existing row addresses or slot numbers.
  // Each clone refers to an earlier row, including rows added in the same batch.
  function appendStatic(world, additions) {
    if (!(world?.data instanceof Float32Array) || !Number.isSafeInteger(world.count) || world.count<0 ||
        world.data.length<world.count*16 || !Array.isArray(additions) || world.count+additions.length>0xffffff)
      throw new RangeError('Appending splats needs a packed world and an array of additions');
    const count=world.count+additions.length;
    for (const [i,row] of additions.entries()) {
      if (!validId(row?.id) || !Array.isArray(row.position) || row.position.length!==3 ||
          !Array.from(row.position).every(Number.isFinite) ||
          (row.from===undefined ? !(row.data instanceof Float32Array) || row.data.length!==16 :
            !Number.isSafeInteger(row.from) || !I.source(row.from,world.count+i)))
        throw new RangeError('A splat addition needs an ID, position, and packed row or earlier source index');
    }
    const copies=I.additions(world.count,additions.map(row=>row.from??-1));
    function extend(source,stride,Type) {
      const out=new Type(count*stride);
      if (source) out.set(source.subarray(0,world.count*stride));
      for(const {first,end,dest} of copies)out.copyWithin(dest*stride,first*stride,end*stride);
      return out;
    }
    const patch={count};
    for (const [key,stride,Type] of perSplat) if (world[key]) patch[key]=extend(world[key],stride,Type);
    patch.rest=extend(restData(world),16,Float32Array);
    patch.splatIds=Object.freeze([...Array.from({length:world.count},(_,i)=>world.splatIds?.[i]??null),
      ...additions.map(row=>row.id)]);
    const renderMetadata=patch.renderMetadata={...world.renderMetadata};
    for (const [key,stride,Type] of channels) if (renderMetadata[key])
      renderMetadata[key]=extend(renderMetadata[key],stride,Type);
    for (const [key,table] of tables) {
      const label = table==='objects' ? 'object' : table==='materials' ? 'material' : 'target';
      if (!renderMetadata[key] && !additions.some(row=>row[label]!==undefined)) continue;
      const names=[...(renderMetadata[table]??[null])];
      const keyOf=label==='target'?targetKey:keyEncoder();
      const keys=names.slice(1).map(v=>v==null?'':keyOf(v));
      const indices=extend(renderMetadata[key],1,Uint32Array);
      const slots=I.extendSlots(keys.concat(additions.map(row=>row.from!==undefined||row[label]===undefined?'':keyOf(row[label]))),
        keys.length,additions.map(row=>row.from??-1),additions.map(row=>indices[row.from]??0),world.count);
      indices.set(slots.ids,world.count);
      for(const i of slots.added)names.push(additions[i][label]);
      renderMetadata[key]=indices;
      renderMetadata[table]=names;
    }
    for (const [i,row] of additions.entries()) for (const data of [patch.data,patch.rest]) {
      const offset=(world.count+i)*16;
      if (row.data) data.set(row.data,offset);
      else data.copyWithin(offset,row.from*16,(row.from+1)*16);
      data.set(row.position,offset);
    }
    if (patch.materialAlbedo) for (const [i,{pigment}] of additions.entries())
      if (pigment!==undefined) patch.materialAlbedo[world.count+i]=pigment+1;
    if (world.gaussianHarmonics) {
      const input=world.gaussianHarmonics;
      const harm=patch.gaussianHarmonics=harmonicRows({...input,available:input.available??new Uint8Array(world.count).fill(1)},
        count,extend);
      for (const [i,{from,scan}] of additions.entries()) {
        const row=world.count+i;
        if (scan) {
          harm.dc.set(scan.dc,row*3);
          harm.sh.set(scan.sh,row*scan.sh.length);
          if (harm.linear) harm.linear[row]=Number(scan.linear);
          if (scan.normal) harm.normals.set(scan.normal,row*3);
        } else if (from===undefined) {
          const color=patch.data[row*16+7];
          const {x,y,z}=I.dc(color);
          harm.dc.set([x,y,z],row*3);
        }
      }
    }
    const F=load('SplatFootprints');
    const footprint=F.validate(world);
    if (footprint) patch.splatFootprints=F.layout(count,footprint.styles,extend(footprint.indices,1,Uint16Array),
      footprint.frames && extend(footprint.frames,6,Float32Array));
    const E=load('Engraving');
    const engraving=E.validate(world);
    if (engraving) patch.engraving=E.layout(count,engraving.styles,extend(engraving.indices,1,Uint16Array),
      extend(engraving.anchors,3,Float32Array),extend(engraving.restFrames,6,Float32Array));
    return patch;
  }

  function bindPaint(rows) {
    const api = load('PaintCorrections');
    return api.bind(rows);
  }


  for(const [key,fn] of Object.entries({prepare,remap}))provide('KIT.curveSplats.strandLod.'+key,fn);
  for(const [key,fn] of Object.entries({join,subset,appendStatic,fromRecords,targetKey,validId,identities,restData})){
    for(const prefix of ['SplatProvenance','KIT.procedural.splatProvenance'])
      provide(prefix+'.'+key,fn);
  }
}
