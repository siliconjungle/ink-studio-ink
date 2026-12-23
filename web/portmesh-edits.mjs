import {record} from './portmesh-subdivision.mjs';

export function edits(I,topology,{clone,freeze},{read,edgeSettings}){
  const {create}=topology;
  const revisions=new WeakMap();
  function revision(source){
    const doc=read(source);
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
  const pair=(a,b)=>a<b?[a,b]:[b,a];
  const edgeKey=(a,b)=>JSON.stringify(pair(a,b));
  function index(rows, label) {
    if (!Array.isArray(rows)) throw new TypeError(label + ' must be an array');
    const byId = new Map();
    for (const row of rows) {
      if (!name(row?.id) || byId.has(row.id)) throw new TypeError(label + ' need unique nonempty IDs');
      byId.set(row.id, row);
    }
    return byId;
  }

  function apply(rows, changed, removed, label) {
    if (!Array.isArray(removed)) throw new TypeError('Removed ' + label + ' must be an array of IDs');
    const slots=new Map(rows.map((row,i)=>[row.id,i]));
    const updates=[...index(changed,'Updated '+label).values()];
    const slot=id=>slots.get(id)??rows.length;
    const {error,order}=I.editOrder(rows.length,updates.map(r=>slot(r.id)),Array.from(removed,slot));
    if(error)throw new RangeError('Unknown or conflicting '+label+' ID '+removed[error-1]);
    return order.map(i=>i<rows.length?rows[i]:updates[i-rows.length]);
  }

  function edit(source, { vertices = [], faces = [], removeVertices = [], removeFaces = [], edges = [], shading, uvBindings, skin, uvPivots, tintBlend } = {}) {
    const doc = read(source), prior = new Map(doc.vertices.map(row => [row.id, row]));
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
    const slots=new Map(edgeRows.map((edge,i)=>[edgeKey(...edge.vertices),i])),live=[];
    for(const face of nextFaces){
      if(!Array.isArray(face.corners)||face.corners.length<3||face.corners.length>128)continue;
      face.corners.forEach((a,i)=>{
        const b=face.corners[(i+1)%face.corners.length];
        if(typeof a?.vertex==='string'&&typeof b?.vertex==='string'){
          const id=slots.get(edgeKey(a.vertex,b.vertex));
          if(id!==undefined)live.push(id);
        }
      });
    }
    const kept=I.keepEdges(edgeRows.map((_,i)=>i),live).map(i=>edgeRows[i]);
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
