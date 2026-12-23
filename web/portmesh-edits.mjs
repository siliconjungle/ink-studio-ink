import {record} from './portmesh-subdivision.mjs';

export function edits(I,topology,{clone,freeze}){
  const {create}=topology;
  const revisions=new WeakMap();
  function revision(source){
    const doc=create(source);
    if(!revisions.has(doc)){
      const {uvPivots,...geometry}=doc;
      const text=JSON.stringify(uvPivots?geometry:doc);
      // Hash UTF-16 code units in bounded chunks, including surrogate pairs.
      let state={first:2166136261,second:0x9e3779b9};
      for(let offset=0;offset<text.length;offset+=2048){
        const n=Math.min(2048,text.length-offset),codes=new Array(n);
        for(let i=0;i<n;i++)codes[i]=text.charCodeAt(offset+i);
        state=I.revisionChunk(codes,state);
      }
      revisions.set(doc,[text.length,state.first,state.second].map(n=>n.toString(36)).join('-'));
    }
    return revisions.get(doc);
  }
  const name=id=>typeof id==='string'&&!!id.trim();
  const unit=n=>Number.isFinite(n)&&I.unit(n);
  const pair=(a,b)=>a<b?[a,b]:[b,a];
  const edgeKey=(a,b)=>JSON.stringify(pair(a,b));
  const isKey=key=>/^uv\/[1-9]\d*$/.test(key)&&I.index(+key.slice(3),32);
  function flags(value) {
    if (value===undefined) return;
    if ((!value||Object.getPrototypeOf(value)!==Object.prototype) || Object.entries(value).some(([id,flag])=>!isKey('uv/'+id)||typeof flag!=='boolean'))
      throw new TypeError('UV seam and pin flags need booleans on alternate layout numbers');
    const entries=Object.entries(value).filter(([,flag])=>flag);
    return entries.length ? Object.freeze(Object.fromEntries(entries)) : undefined;
  }

  function index(rows, label) {
    if (!Array.isArray(rows)) throw new TypeError(label + ' must be an array');
    const byId = new Map();
    for (const row of rows) {
      if (!name(row?.id) || byId.has(row.id)) throw new TypeError(label + ' need unique nonempty IDs');
      byId.set(row.id, row);
    }
    return byId;
  }

  function edgeSettings({ smooth, crease, uvSeam, uvSeams }) {
    const alternate=flags(uvSeams);
    if (smooth !== undefined && typeof smooth !== 'boolean' || crease !== undefined && !unit(crease) ||
        uvSeam !== undefined && typeof uvSeam !== 'boolean')
      throw new RangeError('Edge smooth and UV seam need booleans and crease needs a weight in [0, 1]');
    return { ...(smooth !== undefined && { smooth }), ...(crease !== undefined && { crease }), ...(uvSeam && { uvSeam }), ...(alternate && {uvSeams:alternate}) };
  }

  function apply(rows, changed, removed, label) {
    if (!Array.isArray(removed)) throw new TypeError('Removed ' + label + ' must be an array of IDs');
    const values = new Map(rows.map(row => [row.id, row]));
    const updates = index(changed, 'Updated ' + label);
    for (const id of removed) {
      if (updates.has(id) || !values.delete(id)) throw new RangeError('Unknown or conflicting ' + label + ' ID ' + id);
    }
    for (const [id, row] of updates) values.set(id, row);
    return [...values.values()];
  }

  function edit(source, { vertices = [], faces = [], removeVertices = [], removeFaces = [], edges = [], shading, uvBindings, skin, uvPivots, tintBlend } = {}) {
    const doc = create(source), prior = new Map(doc.vertices.map(row => [row.id, row]));
    const updates = [...index(vertices, 'Updated vertices').values()].map(row => {
      const { id, position, weights = prior.get(row.id)?.weights } = row;
      return { id, position, ...(weights !== undefined && weights !== null && { weights }) };
    });
    const nextFaces = apply(doc.faces,faces,removeFaces,'faces');
    const byEdge = index(edges, 'Updated edges'), knownEdges = new Set(doc.edges.map(edge => edge.id));
    for (const [id, edge] of byEdge) {
      if (Object.keys(edge).some(key => !['id', 'smooth', 'crease', 'uvSeam', 'uvSeams'].includes(key)))
        throw new RangeError('Update smooth, crease, or UV seam on a retained edge ' + id);
    }
    const edgeRows = doc.edges.map(edge => {
      const changes = byEdge.get(edge.id);
      if (!changes) return edge;
      const { id, vertices, smooth, crease, uvSeam, uvSeams } = { ...edge, ...changes };
      return { id, vertices, ...edgeSettings({ smooth: smooth ?? undefined, crease: crease ?? undefined, uvSeam, uvSeams }) };
    });
    const pending = new Set([...byEdge.keys()].filter(id=>!knownEdges.has(id)));
    if (pending.size) {
      const existing = new Set(doc.edges.map(edge=>edgeKey(...edge.vertices)));
      for (const face of nextFaces) for (const [i,corner] of (face.corners ?? []).entries()) {
        const next = face.corners[(i+1)%face.corners.length];
        const key = edgeKey(corner.vertex,next.vertex), id = 'edge/'+key;
        if (!existing.has(key) && pending.delete(id))
          edgeRows.push({id,vertices:pair(corner.vertex,next.vertex),...edgeSettings(byEdge.get(id))});
      }
      if (pending.size) throw new RangeError('No retained or newly created edge ' + pending.values().next().value);
    }
    const nextVertices=apply(doc.vertices,updates,removeVertices,'vertices');
    // A patch can erase an edge by removing its last incident face. Keep all
    // surviving authored IDs, including custom names on reversed boundaries.
    const slots=new Map(nextVertices.map((v,i)=>[v.id,i])),used=new Set();
    for(const face of nextFaces){
      if(!Array.isArray(face.corners)||face.corners.length<3||face.corners.length>128)continue;
      const ids=Array.from(face.corners,c=>slots.get(c?.vertex));
      if(ids.includes(undefined))continue;
      for(const {a,b} of I.ring(ids,ids.at(-1)))used.add(a+'/'+b);
    }
    const kept=edgeRows.filter(edge=>{
      const [a,b]=edge.vertices.map(id=>slots.get(id));
      return used.has(Math.min(a,b)+'/'+Math.max(a,b));
    });
    return create({ ...doc, edges:kept, uvBindings:uvBindings??doc.uvBindings,
      shading:shading===undefined?doc.shading:shading,uvPivots:uvPivots===undefined?doc.uvPivots:uvPivots,
      skin:skin===undefined?doc.skin:skin,tintBlend:tintBlend??doc.tintBlend,vertices:nextVertices,faces:nextFaces });
  }

  const isMeshSmoothingGroup=id=>name(id)||Number.isSafeInteger(id)&&id>=0;
  const faceGroups=doc=>new Map(doc.faces.filter(f=>f.smoothingGroup!==undefined).map(f=>[f.id,f.smoothingGroup]));
  function groupAssignments(doc, rows) {
    const result = new Map();
    for (const row of rows) {
      if (!record(row,['group','faces','selection']) || row.group !== null && !isMeshSmoothingGroup(row.group) ||
          (row.faces === undefined) === (row.selection === undefined) ||
          row.faces !== undefined && !Array.isArray(row.faces) ||
          row.selection !== undefined && row.selection?.domain !== 'faces')
        throw new TypeError('Assign or clear a smoothing group on face IDs or a saved face selection');
      const selection = topology.select(doc,row.faces === undefined ? {from:row.selection} : {domain:'faces',ids:row.faces});
      if (!selection.ids.length) throw new RangeError('Select at least one face for a smoothing group edit');
      for (const face of selection.ids) {
        if (result.has(face)) throw new RangeError('Assign a smoothing group once per face in the request');
        result.set(face,row.group);
      }
    }
    return result;
  }

  function planShading(source, request) {
    const doc = topology.create(source), revision = topology.revision(doc);
    if (!record(request, ['id', 'revision', 'edges', 'corners', 'settings', 'groups']) ||
        typeof request.id !== 'string' || !/^[\w.-]{1,96}$/.test(request.id) ||
        request.edges !== undefined && !Array.isArray(request.edges) ||
        request.corners !== undefined && !Array.isArray(request.corners) ||
        request.groups !== undefined && !Array.isArray(request.groups))
      throw new TypeError('Use a shading request with a revision and group, edge, corner or settings edits');
    if (request.revision !== revision) throw new RangeError('Stale mesh shading revision');
    const authored = new Map(doc.faces.flatMap(face => face.corners.map(row => [row.id, row])));
    const desired = new Map();
    for (const row of request.corners ?? []) {
      if (!record(row, ['id', 'normal']) || !Object.hasOwn(row, 'normal') || !authored.has(row.id) || desired.has(row.id))
        throw new RangeError('Set or clear a normal once for each known face corner');
      desired.set(row.id, row.normal);
    }
    const groups = groupAssignments(doc,request.groups ?? []);
    const faces = doc.faces.filter(face => groups.has(face.id) || face.corners.some(row => desired.has(row.id)))
      .map(({smoothingGroup,...face})=>{
        const nextGroup = groups.has(face.id) ? groups.get(face.id) : smoothingGroup;
        const corners = face.corners.map(row=>{
          if (!desired.has(row.id)) return row;
          const {normal:prior,...corner} = row, next = desired.get(row.id);
          return next === null ? corner : {...corner,normal:next};
        });
        return {...face,corners,...(nextGroup != null && {smoothingGroup:nextGroup})};
      });
    const edges = request.edges ?? [];
    const patch = { ...(faces.length && { faces }), ...(edges.length && { edges }),
      ...(Object.hasOwn(request, 'settings') && { shading: request.settings }) };
    const document = Object.keys(patch).length ? topology.edit(doc, patch) : doc;
    const afterRevision = topology.revision(document);
    const beforeGroups = faceGroups(doc);
    const assignments = [...groups].map(([face,after])=>({face,before:beforeGroups.get(face) ?? null,after}));
    const report = { format: 'ink-studio/mesh-shading-edit', version: 1, request: clone(request),
      beforeRevision: revision, afterRevision, affected: { edges: edges.map(row => row.id), corners: [...desired.keys()] },
      ...(assignments.length && {groups:assignments}) };
    return freeze({ document, patch: afterRevision === revision ? {} : patch, report });
  }

  return {edit,revision,planShading};
}
