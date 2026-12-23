import {point,xyz as unpack} from './geometry-values.mjs';
import {record} from './portmesh-subdivision.mjs';

const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
const xyz=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
export function randomEdits(I,C,T,freeze){
  const channels=['translation','rotation','scale'],axes=['x','y','z'];
  const methods=['nearest','floor','ceiling'];
  function axisRange(raw, channel, axis) {
    const name = channel + '.' + axis;
    if (!record(raw,['min','max','step','rounding'])) throw new TypeError('Invalid random transform axis ' + name);
    const { min,max,step,rounding:mode } = raw;
    if (![min,max,max-min].every(Number.isFinite) || max < min || channel === 'scale' && min <= 0)
      throw new RangeError('Random ' + name + ' needs finite ordered bounds, with positive scale factors');
    if (step === undefined) {
      if (mode !== undefined) throw new TypeError('Random ' + name + ' needs a step to use rounding');
      return {min,max};
    }
    const method = mode === undefined ? 'nearest' : mode;
    if (!Number.isFinite(step) || step <= 0 || typeof method !== 'string' || !methods.includes(method))
      throw new RangeError('Random ' + name + ' needs a positive step and nearest, floor or ceiling rounding');
    const {low:lo,high:hi}=I.stepRange(min,max,step);
    if (!Number.isSafeInteger(lo) || !Number.isSafeInteger(hi) || lo > hi)
      throw new RangeError('Random ' + name + ' has no representable step inside its bounds');
    return {min,max,step,rounding:method};
  }

  function parse(raw) {
    if (!record(raw,['kind','seed','mode',...channels]))
      throw new TypeError('Randomize needs a seed and optional per-axis translation, rotation and scale ranges');
    const { seed, mode = 'assembly' } = raw;
    if (!Number.isInteger(seed) || seed < 0 || seed > 0xffffffff || !['assembly','individual'].includes(mode))
      throw new RangeError('Randomize needs a 32-bit unsigned seed and assembly or individual mode');
    const paths = Object.fromEntries(channels.filter(key => raw[key] !== undefined).map(key => {
      if (!record(raw[key],axes) || !Object.keys(raw[key]).length)
        throw new TypeError('Random ' + key + ' needs at least one of x, y or z');
      return [key,Object.fromEntries(axes.filter(axis => Object.hasOwn(raw[key],axis))
        .map(axis => [axis,axisRange(raw[key][axis],key,axis)]))];
    }));
    if (!Object.keys(paths).length) throw new TypeError('Set at least one random transform axis');
    const ranges=channels.flatMap(channel=>axes.map(axis=>{
      const row=paths[channel]?.[axis];
      const fallback=channel==='scale'?1:0;
      return {name:units(channel+'/'+axis),lo:row?.min??fallback,hi:row?.max??fallback,
        step:row?.step??0,mode:methods.indexOf(row?.rounding??'nearest')};
    }));
    return {seed,mode,bounds:paths,ranges};
  }

  function plan(config,doc,selection,chosen,weights,positions,ordered,slots,basis,shared){
    const {seed,mode,ranges,bounds}=config;
    const assembly=mode==='assembly',picked=new Set(selection.ids);
    const joins=assembly||selection.domain==='vertices'?[]:doc[selection.domain].filter(row=>picked.has(row.id))
      .map(row=>row.vertices?.map(id=>slots.get(id))??row.corners.map(c=>slots.get(c.vertex)));
    const names=i=>ordered[i].id;
    const groups=C.motionGroups(chosen,weights,joins,assembly).map(ids=>({ids,
      key:units(JSON.stringify(['mesh-randomize-v1',doc.id,ids.filter(i=>chosen[i]).map(names)]))}));
    const result=I.randomized(basis,positions,weights,groups,ranges,seed,assembly||shared);
    const evidence={kind:'randomize',version:1,seed,mode,bounds,groups:result.groups.map((g,i)=>({
      vertices:groups[i].ids.map(names),pivot:unpack(g.pivot),translation:unpack(g.translation),
      rotation:unpack(g.rotation),scale:unpack(g.scale)}))};
    return {...result,flags:[],evidence};
  }

  function replay(doc, request) {
    const { operation, selection:from } = request;
    const beforeRevision = T.revision(doc);
    if (!record(request,['operation','selection','frame']) ||
        !record(operation,['kind','version','beforeRevision','afterRevision','vertices']) ||
        operation.version !== 1 || typeof operation.beforeRevision !== 'string' ||
        typeof operation.afterRevision !== 'string' || !Array.isArray(operation.vertices) || !from)
      throw new TypeError('Use a version 1 recorded random transform');
    if (operation.beforeRevision !== beforeRevision) throw new RangeError('Stale recorded random transform revision');
    const selection = T.select(doc,{from}), selected = new Set(T.select(doc,{from:selection,convert:'vertices'}).ids);
    const original = new Map(doc.vertices.map(({id},i) => [id,i]));
    const ids = new Set();
    const patch = {vertices:operation.vertices.map(row => {
      if (!record(row,['id','position']) || !original.has(row.id) || ids.has(row.id) || !xyz(row.position))
        throw new TypeError('Recorded random transforms need unique existing vertices and finite positions');
      ids.add(row.id);
      return {id:row.id,position:row.position.slice()};
    })};
    const document = patch.vertices.length ? T.edit(doc,patch) : doc;
    const afterRevision = T.revision(document);
    if (operation.afterRevision !== afterRevision) throw new RangeError('Recorded random transform output revision differs');
    const rows=I.replay(doc.vertices.map(v=>point(v.position)),patch.vertices.map(v=>original.get(v.id)),
      patch.vertices.map(v=>point(v.position)),doc.vertices.map(v=>selected.has(v.id)));
    return freeze({document,patch,report:{format:'ink-studio/mesh-component-transform',version:1,mesh:doc.id,
      beforeRevision,afterRevision,selection,operation:{kind:'replay-randomize',version:1},
      vertices:rows.map((row,i)=>({id:patch.vertices[i].id,before:unpack(row.before),
        after:patch.vertices[i].position,selected:row.selected}))}});
  }
  return {parse,plan,replay};
}
