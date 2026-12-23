import {axes,point as pack,xyz as unpack,bounds,rows} from './geometry-values.mjs';
import {record} from './portmesh-subdivision.mjs';

import {freeze} from './portmesh-health.mjs';

export const packFrame=frame=>({axes:axes(frame.matrix),offset:pack(frame.position)});
export function frames(I){
  const valid=(v,n)=>v?.length===n&&(Array.isArray(v)||ArrayBuffer.isView(v))&&Array.from(v).every(Number.isFinite);
  const vector=(v,n)=>valid(v,n)&&Array.from(v).every(x=>Math.abs(x)<=1e8);
  function check(ok,why){
    if(!ok)throw new TypeError('Scene hierarchy: '+why);
  }
  function transform(raw={}){
    check(raw&&typeof raw==='object'&&[null,Object.prototype].includes(Object.getPrototypeOf(raw))&&
      Object.keys(raw).every(k=>['position','rotation','scale','matrix'].includes(k)),'unknown transform field');
    const position=raw.position??[0,0,0];
    check(vector(position,3),'invalid position');
    let matrix;
    if(raw.matrix!==undefined){
      check(raw.rotation===undefined&&raw.scale===undefined&&vector(raw.matrix,9),'matrix replaces rotation and scale');
      matrix=axes(raw.matrix);
    }else{
      const scale=raw.scale??1,s=typeof scale==='number'?[scale,scale,scale]:scale,q=raw.rotation??[0,0,0,1];
      check(vector(s,3)&&Array.from(s).every(x=>Math.abs(x)>=1e-6&&Math.abs(x)<=1e6),'scale must be finite and nonzero');
      if(!valid(q,4))throw new TypeError('Quaternion: expected four finite components');
      const length=Math.hypot(...q);
      if(!(length>1e-12&&Number.isFinite(length)))throw new TypeError('Quaternion: rotation must have nonzero finite norm');
      matrix=I.frameMatrix(Array.from(q),pack(s));
    }
    check(I.frameValid(matrix),'transform is singular or ill-conditioned');
    return {matrix:rows(matrix),position:Array.from(position)};
  }
  function inverse(frame){
    const m=axes(frame.matrix),det=I.determinant(m);
    check(Number.isFinite(det)&&det!==0,'frame cannot be inverted at numeric precision');
    const inv=I.inverseFrame(m,pack(frame.position)),matrix=rows(inv.axes),position=unpack(inv.offset);
    check(matrix.every(Number.isFinite)&&position.every(Number.isFinite),'inverse exceeds numeric precision');
    return {matrix,position};
  }
  const apply=(frame,p)=>unpack(I.pivotPoint(axes(frame.matrix),pack(frame.position),pack(p)));
  return {transform,inverse,apply};
}

export function pivotAPI(I,topology,docs){
  const format='ink-studio/mesh-pivot';
  const xyz=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
  const name=s=>typeof s==='string'&&!!s.trim()&&s.length<=256;
  const {transform,inverse,apply}=frames(I);
  function meshTarget(doc, frame, object, context, action = 'snap') {
    const target = object === undefined ? { document: doc, frame } : context.mesh?.(object);
    if (!target?.document) throw new RangeError('No retained mesh ' + action + ' target ' + object);
    return { source: docs.read(target.document), frame: transform(target.frame) };
  }

  function edgeEnds(edge, from, action) {
    const ends = edge.vertices.slice();
    if (from === undefined || from === ends[0]) return ends;
    if (from === ends[1]) return ends.reverse();
    throw new RangeError(action + ' must start at one of its endpoints');
  }

  function position(local, frame) {
    if (!xyz(local)) throw new TypeError('A mesh pivot needs a finite local XYZ point');
    const world = apply(frame, local);
    if (!xyz(world)) throw new RangeError('Mesh pivot exceeds world coordinate bounds');
    return { local: local.slice(), world };
  }

  function anchor(doc, frame, raw, context) {
    const { kind } = raw ?? {};
    switch (kind) {
      case 'point': {
        if (!record(raw, ['kind', 'point', 'space']) || !xyz(raw.point) ||
            raw.space !== undefined && !['local', 'world'].includes(raw.space))
          throw new TypeError('A pivot point needs finite XYZ and optional local or world space');
        const space = raw.space ?? 'local';
        return { point: raw.point.slice(), space, evidence: { kind, space } };
      }
      case 'instance': {
        if (!record(raw, ['kind', 'instance', 'instanceKind', 'anchor']) || !name(raw.instance) ||
            raw.instanceKind !== undefined && !['prefab', 'asset-part'].includes(raw.instanceKind) ||
            raw.anchor !== undefined && !name(raw.anchor))
          throw new TypeError('Choose a prefab or asset-part instance and optional anchor ID');
        const found = context.instance?.(raw);
        if (!xyz(found?.target)) throw new RangeError('No instance pivot target ' + raw.instance);
        return { point: found.target, space: 'world', evidence: { kind, instance: raw.instance,
          ...(found.instanceKind && { instanceKind: found.instanceKind }), ...(raw.anchor && { anchor: raw.anchor }) } };
      }
      case 'object-point': {
        if (!record(raw,['kind','object','instance','id']) || !name(raw.id))
          throw new TypeError('A named pivot point needs a mesh or prefab instance and point ID');
        const found = context.point?.(raw);
        if (!xyz(found?.target)) throw new RangeError('No named pivot point '+raw.id);
        const {target,local,world,...evidence} = found;
        return {point:target,space:'world',evidence};
      }
      case 'vertex':
      case 'edge':
      case 'center':
        return meshAnchor(doc, frame, raw, context);
      default:
        throw new TypeError('Place a mesh pivot at a coordinate, named object point, vertex, edge, instance anchor, or selection center');
    }
  }

  function meshAnchor(doc, frame, raw, context) {
    const { kind, object, id, at = .5, from, selection, mode = 'average' } = raw;
    const extra = kind === 'vertex' ? ['id'] : kind === 'edge' ? ['id', 'at', 'from'] : ['selection', 'mode'];
    if (!record(raw, ['kind', 'object', ...extra]) || object !== undefined && !name(object) ||
        (kind === 'center' ? !selection || !['average', 'bounds'].includes(mode) : !name(id)) ||
        kind === 'edge' && (!Number.isFinite(at) || at < 0 || at > 1 || from !== undefined && !name(from)))
      throw new TypeError('Choose a vertex ID, edge ID and fraction, or saved selection and center mode');
    const target = meshTarget(doc, frame, object, context, 'pivot');
    const vertices = new Map(target.source.vertices.map(row => [row.id, row.position]));
    const evidence = { kind, ...(object !== undefined && { object }), mesh: target.source.id, revision: topology.revision(target.source) };
    let point;
    if (kind === 'vertex') {
      point = vertices.get(id);
      if (!point) throw new RangeError('Unknown pivot vertex ' + id);
      evidence.id = id;
    } else if (kind === 'edge') {
      const edge = target.source.edges.find(row => row.id === id);
      if (!edge) throw new RangeError('Unknown pivot edge ' + id);
      const ends = edgeEnds(edge, from, 'Pivot edge');
      point=unpack(I.edgeAnchor(...edge.vertices.map(v=>pack(vertices.get(v))),at,ends[0]!==edge.vertices[0]));
      Object.assign(evidence, { id, vertices: ends.slice(), at });
    } else {
      const picked = topology.select(target.source, { from: selection });
      const { ids } = topology.select(target.source, { from: picked, convert: 'vertices' });
      if (!ids.length) throw new RangeError('Select at least one component to place the pivot');
      const points = ids.map(vertex => vertices.get(vertex));
      Object.assign(evidence, { mode, selection: picked, count: ids.length });
      const pivot=I.pivotCenter(points.map(pack),mode==='bounds');
      if(mode==='bounds')evidence.bounds=bounds(pivot.bounds);
      point=unpack(pivot.center);
    }
    return object === undefined ? { point, space: 'local', evidence } :
      { point: apply(target.frame, point), space: 'world', evidence };
  }

  function planPivot(source, request = {}, context = {}) {
    if (!record(request, ['frame', 'target', 'revision']) ||
        request.revision !== undefined && !name(request.revision))
      throw new TypeError('Use a mesh pivot placement request');
    const doc = docs.read(source), revision = topology.revision(doc);
    if (request.revision !== undefined && request.revision !== revision)
      throw new RangeError('Mesh pivot needs the current topology revision');
    const frame = transform(request.frame);
    const before = context.pivot === undefined ? null : position(context.pivot, frame);
    let after=before,target,changed=false;
    if(request.target===null){after=null;changed=before!==null;}
    else if (request.target !== undefined) {
      const found = anchor(doc, frame, request.target, context);
      const world=found.space==='world';
      const result=I.resolvePivot(packFrame(frame),packFrame(world?inverse(frame):frame),pack(found.point),world,
        pack(before?.local??[0,0,0]),!!before);
      after={local:unpack(result.local),world:unpack(result.world)};
      if(!xyz(after.local))throw new TypeError('A mesh pivot needs a finite local XYZ point');
      if(!xyz(after.world))throw new RangeError('Mesh pivot exceeds world coordinate bounds');
      changed=result.changed;
      target=found.evidence;
    }
    return freeze({ format, version: 1, mesh: doc.id, revision, before, after, changed, ...(target && { target }) });
  }

  return planPivot;
}
