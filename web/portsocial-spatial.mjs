// Descriptor and callback ABI from pu05-spatial-fields.
import {numberValue as num} from './numeric-values.mjs';
export function spatialFields(I,K){
  const {freeze}=K.procedural.data,{id,copy}=K.world.data;
  const own=(value,key)=>value!=null&&Object.hasOwn(value,key);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  function check(ok,message){if(!ok)throw Error(message);}
  const numeric=x=>typeof x==='number'?x:NaN;
  const axesByName = {x:[0],y:[1],z:[2],xy:[0,1],xz:[0,2],yz:[1,2],xyz:[0,1,2]};
  function vector(value, size) {
    if (!Array.isArray(value) || value.length !== size) return false;
    return I.finite(Array.from(value,numeric));
  }
  const inside = (point, bounds, halfOpen = false) => !bounds || point.every((n,i) =>
    typeof n==='number'&&typeof bounds.min[i]==='number'&&typeof bounds.max[i]==='number'?
      I.contains(n,bounds.min[i],bounds.max[i],Boolean(halfOpen)):
      n >= bounds.min[i] && (halfOpen ? n < bounds.max[i] : n <= bounds.max[i]));

  function checkBounds(bounds, dimensions) {
    check(record(bounds) && vector(bounds.min,dimensions) && vector(bounds.max,dimensions) &&
      I.ordered(bounds.min,bounds.max), 'Invalid spatial field bounds');
  }

  function matches({type,spatial}, value) {
    switch (type) {
      case 'number': return I.finite([numeric(value)]);
      case 'vec2': return vector(value,2);
      case 'vec3': return vector(value,3);
      case 'category': return typeof value==='string'&&Array.isArray(spatial.categories)&&
        Array.from(spatial.categories).every(c=>typeof c==='string')?
        I.category(spatial.categories,value):spatial.categories.includes(value);
      default: return false;
    }
  }

  function define(spec, read) {
    check(record(spec) && typeof read === 'function','Expected a spatial field definition and sampler');
    const { type, units = null, space = 'world', axes = 'xyz', bounds = null, sampling = 'custom',
      boundary = 'closed', categories, components } = spec;
    check(['number','vec2','vec3','category'].includes(type), 'Invalid spatial field type');
    check(units === null || typeof units === 'string' && units.trim().length > 0, 'Invalid spatial field units');
    check(own(axesByName,axes), 'Spatial field axes need x, y, z, xy, xz, yz or xyz');
    check(components === undefined || type === 'vec2' && ['xy','xz','yz'].includes(components),
      'Only vec2 fields can specify xy, xz or yz components');
    const indices = axesByName[axes];
    check(['custom','regions','nearest','linear','cell'].includes(sampling) &&
      !(type === 'category' && sampling === 'linear'), 'Invalid sampling for spatial field type');
    check(['closed','half-open'].includes(boundary),'Invalid spatial field boundary');
    check(space === 'world' || record(space) && id(space.entity) &&
      (space.socket === undefined || id(space.socket)) && Object.keys(space).every(key => key === 'entity' || key === 'socket'),
    'Spatial field space needs world or an entity and optional socket');
    check(type !== 'vec2' || space === 'world','Use vec3 for vectors in an attached field');
    if (bounds !== null) checkBounds(bounds,indices.length);
    if (type === 'category') check(Array.isArray(categories) && categories.length > 0 && categories.length <= 256 &&
      Array.from(categories).every(value => typeof value === 'string' && value.trim().length > 0) &&
      new Set(categories).size === categories.length, 'A category field needs distinct category names');
    else check(categories === undefined,'Only category fields declare categories');

    const spatial = freeze(copy({axes,space,bounds,boundary,sampling,...(categories && {categories}),
      ...(type === 'vec2' && {components:components??'xz',valueSpace:'world'}),
      ...(type === 'vec3' && {components:'xyz',valueSpace:'world'})}));
    return Object.freeze({type,units,spatial,read(context, resolveFrame) {
      const {target,args,system,field,tick,time} = context, worldPoint = target.point;
      const explain = args.explain === true;
      let point, frame;
      function report(result, source) {
        return explain ? {...result,provenance:{field:system+'/'+field,tick,time,worldPoint:worldPoint??null,
          point:point??null,type,units,...spatial,...(frame && {frame}),source:source??null}} : result;
      }
      if (!worldPoint) return report(K.world.query.missing('point required'));
      check(vector(worldPoint,3),'Spatial field needs a finite XYZ point');
      let local = worldPoint;
      if (space !== 'world') {
        frame = resolveFrame?.(spatial.space);
        if (!frame) return report(K.world.query.missing('unknown field entity or socket','missing'));
        local = I.subtract(worldPoint,frame.point).map(num);
        if (frame.rotation) local = K.M.app(K.M.tr(frame.rotation),local);
      }
      point = axes === 'xyz' ? local : I.project(local,indices).map(num);
      if (!inside(point,spatial.bounds,boundary === 'half-open'))
        return report(K.world.query.missing('outside spatial field bounds','outside'));
      context.point = point;
      context.explain = explain;
      const result = read(context);
      check(record(result) && typeof result.status === 'string','Invalid spatial field result at '+system+'/'+field);
      if (result.status === 'ok' || own(result,'value')) {
        check(matches({type,spatial},result.value),'Invalid spatial field value at '+system+'/'+field);
      }
      if (frame?.rotation && type === 'vec3' && own(result,'value')) {
        const value = K.M.app(frame.rotation,result.value);
        check(matches({type,spatial},value),'Invalid world-space vector at '+system+'/'+field);
        const {source,...sample} = result;
        return report({...sample,value},source);
      }
      if (!own(result,'source')) return report(result);
      const {source,...sample} = result;
      return report(sample,source);
    }});
  }

  function grid(descriptor, spec) {
    const {type,spatial:{axes,bounds,sampling}} = descriptor;
    const dimensions = axesByName[axes].length;
    check(record(spec) && Array.isArray(spec.counts) && spec.counts.length === dimensions &&
      Array.from(spec.counts).every(n => Number.isSafeInteger(n) && n > 0), 'Invalid spatial field grid counts');
    const {counts,values} = spec, count = num(I.size(counts));
    check(count <= 100000 && Array.isArray(values) && values.length === count &&
      Array.from(values).every(value => matches(descriptor,value)), 'Invalid spatial field grid values');
    const grid=I.grid(counts,bounds.min,bounds.max);
    check(grid.valid,'A spatial field grid axis with multiple samples needs a finite positive span');
    const nearest=sampling==='nearest',components=type==='number'?1:type==='vec2'?2:3;
    return function sample(point,explain){
      const stencil=I.stencil(Array.from(point,Number),counts,bounds.min,grid.extent,grid.stride,nearest);
      let value;
      if(nearest)value=values[num(stencil[0].index)];
      else {
        // Access only participating nodes, preserving subsequent edits to values.
        const rows=stencil.map(({index})=>components===1?[+values[num(index)]]:
          Array.from({length:components},(_,j)=>+values[num(index)][j]));
        const interpolated=I.interpolate(rows,stencil.map(entry=>num(entry.weight)),components).map(num);
        value=components===1?interpolated[0]:interpolated;
      }
      if(!explain)return {status:'ok',value};
      const nodes=stencil.map(({node,weight})=>({
        node:ArrayBuffer.isView(point)?point.constructor.from(node,num):node.map(num),weight:num(weight)
      }));
      return {status:'ok',value,source:{kind:'grid',nodes}};
    };
  }
  return {define,matches,grid,checkBounds,inside};
}
