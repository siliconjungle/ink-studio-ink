import {pair} from './portmesh-surface.mjs';
import {point as pack} from './geometry-values.mjs';

const channels = ['pigment','normal','metallicRoughness','emission','decal','bake','masks'];
export const layout = n => Number.isSafeInteger(n) && n>=0 && n<=31;
export const channel = id => typeof id==='string' &&
    (channels.includes(id) || /^mask\/[a-z0-9][a-z0-9_-]{0,63}$/.test(id));
export function resolve(value, id = 0) {
    if (layout(id)) return id;
    if (!channel(id)) throw new TypeError('Choose a UV set number or a bound material channel');
    return value?.[id] ??
      (id.startsWith('mask/') ? value?.masks ?? value?.bake : ['normal','metallicRoughness','emission','masks'].includes(id) ? value?.bake : 0) ?? 0;
  }


const kinds=['boundary','non-manifold','material-boundary','seam','continuous'];
const vector=([x,y,z=0])=>({x,y,z});

export function layoutAPI(I,topology,docs,native,meshCornerTint){
  const MaterialUV={resolve,
    uv:(corner,set)=>corner.attributes?.['uv/'+set],
    pinned:(corner,set)=>Boolean(corner.uvPins?.[set]),
    seam:(edge,set)=>Boolean(set?edge.uvSeams?.[set]:edge.uvSeam),
    texel:(uv,w,h)=>{const p=I.atlasLocation(pair(uv),w,h);return [p.x,p.y];}
  };
  const selectionFormat = 'ink-studio/uv-selection';
  const graphCache = new WeakMap(), domains = ['islands', 'faces', 'edges', 'corners'];
  const fields = (value, allowed) => !!value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => allowed.includes(key));
  const tuple = (value, length, check = Number.isFinite) =>
    Array.isArray(value) && value.length === length && Array.from(value).every(check);
  const unit = n=>Number.isFinite(n)&&I.unit(n);
  const order = values => [...new Set(values)].sort();
  const index = rows => new Map(rows.map(row => [row.id, row]));

  function graph(source, selector = 0) {
    const doc = docs.read(source), set=MaterialUV.resolve(doc.uvBindings,selector);
    if (!graphCache.has(doc)) graphCache.set(doc,new Map());
    const cached=graphCache.get(doc);
    if (cached.has(set)) return cached.get(set);
    const byFace=index(doc.faces);
    const vertices=index(doc.vertices), faces=set ? index(doc.faces.map(face=>({...face,
      corners:face.corners.map(row=>{
        const uv=MaterialUV.uv(row,set);
        if (!uv) throw new RangeError('UV set '+set+' is missing on corner '+row.id);
        return {...row,uv,uvPinned:MaterialUV.pinned(row,set)};
      })}))) : byFace, corners=new Map(), edges=new Map();
    const faceEdges = new Map(doc.faces.map(face => [face.id, []]));
    for (const face of faces.values()) for (const corner of face.corners)
      corners.set(corner.id, { ...corner, face: face.id, position: vertices.get(corner.vertex).position });
    const faceIds=order(faces.keys()),cornerIds=order(corners.keys());
    const slots=keys=>new Map(keys.map((key,i)=>[key,i]));
    const faceSlots=slots(faceIds),cornerSlots=slots(cornerIds);
    const materials=slots(order([...faces.values()].map(f=>f.material)));
    const nativeEdges=topology.inspect(doc).edges;
    const packed=nativeEdges.map(edge=>{
      const sides=edge.uses.map(({face,from,to})=>{
        const ids=corners.get(from).vertex===edge.vertices[0]?[from,to]:[to,from];
        faceEdges.get(face).push(edge.id);
        return {face,corners:ids,uv:ids.map(id=>corners.get(id).uv)};
      }).sort((a,b)=>a.face<b.face?-1:1);
      const authored=MaterialUV.seam(edge,set);
      edges.set(edge.id,{id:edge.id,kind:null,authored,vertices:edge.vertices,sides});
      return {authored,sides:sides.map(row=>({face:faceSlots.get(row.face),
        a:cornerSlots.get(row.corners[0]),b:cornerSlots.get(row.corners[1])}))};
    });
    const layout=I.layoutGraph(faceIds.map(id=>materials.get(faces.get(id).material)),
      cornerIds.map(id=>pair(corners.get(id).uv)),packed);
    nativeEdges.forEach(({id},i)=>{edges.get(id).kind=kinds[layout.kinds[i]];});
    const islands=new Map(),atIsland=new Map(),atWeld=new Map();
    for(const [i,id] of faceIds.entries()){
      const key=faceIds[layout.faces[i]];
      if(!islands.has(key))islands.set(key,{id:key,material:faces.get(id).material,faces:[]});
      islands.get(key).faces.push(id);
      atIsland.set(id,key);
    }
    for(const [i,id] of cornerIds.entries())atWeld.set(id,cornerIds[layout.corners[i]]);
    for(const row of islands.values()){
      const box=I.layoutBounds(row.faces.flatMap(id=>faces.get(id).corners.map(c=>pair(c.uv))));
      row.bounds=[box.l,box.t,box.h,box.b];
    }
    const triangles=()=>Array.from(docs.trianglesOf(doc),({face,local})=>({
      face:face.id,corners:local.map(i=>face.corners[i].id)
    }));
    const vertexIds=order(vertices.keys()),vertexSlots=slots(vertexIds),edgeIds=[...edges.keys()];
    const names={islands:faceIds,faces:faceIds,corners:cornerIds,edges:edgeIds,vertices:vertexIds};
    const indices={islands:faceSlots,faces:faceSlots,corners:cornerSlots,edges:slots(edgeIds)};
    const table={vertexCount:vertexIds.length,island:layout.faces,edges:packed,
      owner:cornerIds.map(id=>faceSlots.get(corners.get(id).face)),
      vertex:cornerIds.map(id=>vertexSlots.get(corners.get(id).vertex))};
    const data={doc,set,faces,corners,edges,islands,atIsland,faceEdges,atWeld,triangles,table,names,indices};
    cached.set(set,data);
    return data;
  }

  function sourceInfo(doc, format) {
    return { format, version: 1, mesh: doc.id, revision: topology.revision(doc) };
  }

  function inspect(source, uvSet = 0, { atlas, atlasFor } = {}) {
    const g = graph(source,uvSet);
    if (atlas !== undefined && !tuple(atlas,2,n=>Number.isSafeInteger(n) && n>0))
      throw new RangeError('UV inspection atlas needs positive integer width and height');
    const explicit = atlas && {kind:'explicit',size:atlas.slice()};
    const sources = new Map();
    if (explicit || atlasFor) for (const {id,material} of g.faces.values()) {
      const resolved = explicit ?? atlasFor?.(material);
      if (resolved) sources.set(id,resolved);
    }
    const toTexel = (face,uv)=>MaterialUV.texel(uv,...sources.get(face).size);
    const pivot = g.doc.uvPivots?.[g.set];
    return {
      ...sourceInfo(g.doc, 'ink-studio/uv-layout'),
      ...(g.set && {uvSet:g.set}), ...(g.doc.uvBindings && {uvBindings:g.doc.uvBindings}),
      ...(pivot && {pivot:pivot.slice()}),
      ...(sources.size && {texelCoordinates:{origin:'top-left',units:'texel-centers'}}),
      islands: Array.from(g.islands.values(), row => ({ ...row, faces: row.faces.slice(), bounds: row.bounds.slice() })),
      faces: Array.from(g.faces.values(), face => ({ id: face.id, material: face.material, island: g.atIsland.get(face.id),
        corners: face.corners.map(row => row.id), edges: g.faceEdges.get(face.id).slice(),
        ...(sources.has(face.id) && {atlas:sources.get(face.id)}) })),
      edges: Array.from(g.edges.values(), row => ({ ...row, vertices: row.vertices.slice(),
        sides: row.sides.map(({face,corners,uv})=>({face,corners:corners.slice(),uv:uv.map(p=>p.slice()),
          ...(sources.has(face) && {texels:uv.map(pair=>toTexel(face,pair))})})) })),
      corners: Array.from(g.corners.values(), ({ id, vertex, uv, face, uvPinned }) =>
        ({ id, vertex, face, uv: uv.slice(), pinned: Boolean(uvPinned), weld: g.atWeld.get(id),
          ...(sources.has(face) && {texel:toTexel(face,uv)}) }))
    };
  }

  function known(g, domain, ids) {
    if (!Array.isArray(ids) || Array.from(ids).some(id => !g[domain].has(id)))
      throw new RangeError('Choose existing UV ' + domain + ' by their stable IDs');
    return order(ids);
  }

  function edgeSides(g,ids,restrict) {
    const byEdge = new Map(ids.map(id=>[id,new Set()]));
    if (restrict !== undefined) {
      if (!Array.isArray(restrict)) throw new TypeError('Use saved UV edge sides');
      for (const {edge,face} of restrict) {
        const seen = byEdge.get(edge);
        if (!seen || seen.has(face) || !g.edges.get(edge).sides.some(side=>side.face===face))
          throw new RangeError('Use existing distinct face sides of each selected UV edge');
        seen.add(face);
      }
      if ([...byEdge.values()].some(seen=>!seen.size)) throw new RangeError('A selected UV edge needs at least one face side');
    }
    return ids.flatMap(edge=>g.edges.get(edge).sides
      .filter(({face})=>restrict===undefined || byEdge.get(edge).has(face))
      .map(({face,corners})=>({edge,face,corners:corners.slice()})));
  }

  function pickedSide(g,edge,face) {
    return g.edges.get(edge).kind === 'continuous' ? undefined : [{edge,face}];
  }

  function selection(g, domain, ids, hit, restrict) {
    const sides = domain === 'edges' ? edgeSides(g,ids,restrict) : undefined;
    const packed=(sides??[]).map(({face,corners})=>({face:g.indices.faces.get(face),
      a:g.indices.corners.get(corners[0]),b:g.indices.corners.get(corners[1])}));
    const row=I.layoutChoice(g.table,domains.indexOf(domain),ids.map(id=>g.indices[domain].get(id)),packed);
    const unpack=key=>row[key].map(i=>g.names[key][i]);
    return {...sourceInfo(g.doc,selectionFormat),...(g.set&&{uvSet:g.set}),domain,ids,
      faces:unpack('faces'),islands:unpack('islands'),corners:unpack('corners'),vertices:unpack('vertices'),
      edges:unpack('edges').sort(),...(sides&&{edgeSides:sides}),...(hit&&{hit})};
  }

  const segmentDistance=(p,a,b)=>I.segmentDistance(vector(p),vector(a),vector(b));

  function atlasSelection(g, domain, { at, texel, size, radius, material, face }, atlasFor) {
    if ((at === undefined) === (texel === undefined) || at !== undefined && (!tuple(at,2,unit) || size !== undefined) ||
        material !== undefined && ![...g.islands.values()].some(row => row.material === material) ||
        face !== undefined && (!g.faces.has(face) || material !== undefined && g.faces.get(face).material !== material))
      throw new RangeError('Atlas selection needs normalized UV or a source texel and an optional valid face or material');
    const sheet = material ?? (face === undefined ? undefined : g.faces.get(face).material);
    const dimensions = size === undefined && texel !== undefined && sheet !== undefined ? atlasFor?.(sheet)?.size : size;
    if (texel !== undefined && (!tuple(dimensions,2,n=>Number.isSafeInteger(n) && n>0) || !tuple(texel,2) ||
        texel.some((n,i)=>n<0 || n>dimensions[i]-1)))
      throw new RangeError('A texel pick needs an in-bounds point and atlas dimensions from a face, material, or explicit size');
    const point = texel ?? at, coordinate = dimensions ? uv=>MaterialUV.texel(uv,...dimensions) : uv=>uv;
    const reach = radius === undefined ? (dimensions ? .75 : .015) : radius;
    if (!Number.isFinite(reach) || reach < 0 || reach > (dimensions ? Math.max(...dimensions) : .25))
      throw new RangeError('Atlas pick radius must be nonnegative and within the atlas coordinate range');
    const belongs = id => (face === undefined || face === id) && (material === undefined || g.faces.get(id).material === material);
    const candidates = [];
    if (domain === 'corners') for (const row of g.corners.values()) {
      if (belongs(row.face)) {
        const [u,v] = coordinate(row.uv);
        candidates.push({id:row.id,face:row.face,distance:I.separation(vector(point),{x:u,y:v,z:0})});
      }
    } else if (domain === 'edges') for (const row of g.edges.values()) {
      for (const side of row.sides) if (belongs(side.face))
        candidates.push({ id: row.id, face: side.face, distance: segmentDistance(point, ...side.uv.map(coordinate)) });
    } else {
      for (const row of g.triangles()) {
        if (!belongs(row.face)) continue;
        const [a, b, c] = row.corners.map(id => coordinate(g.corners.get(id).uv));
        const inside=I.insideLayout(pair(point),pair(a),pair(b),pair(c),!!dimensions?.includes(1));
        if (inside) candidates.push({ id: domain === 'faces' ? row.face : g.atIsland.get(row.face), face: row.face, distance: 0 });
      }
    }
    const tied=I.closestRows(candidates.map(row=>row.distance),reach).map(i=>candidates[i]);
    const ids = order(tied.map(row => row.id));
    const welded = domain === 'corners' && new Set(ids.map(id => g.atWeld.get(id))).size === 1;
    const splitEdge = domain === 'edges' && ids.length === 1 && pickedSide(g,ids[0],tied[0].face);
    const status=['miss','hit','ambiguous'][I.pickStatus(ids.length,welded,!!splitEdge,tied.length)];
    return selection(g,domain,status === 'hit' ? ids : [],{
      space:'atlas',...(dimensions ? {texel:texel.slice(),size:dimensions.slice()} : {at:at.slice()}),status,
      candidates:ids,faces:order(tied.map(row=>row.face)),
      ...(domain === 'edges' && {candidateSides:tied.map(({id:edge,face})=>({edge,face}))})
    },status === 'hit' && splitEdge ? splitEdge : undefined);
  }

  const meshDomains = {corners:'vertices',edges:'edges',faces:'faces',islands:'faces'};

  function fromTopology(g,domain,raw) {
    if (!fields(raw,['selection','face']) || raw.selection?.domain !== meshDomains[domain] ||
        raw.face !== undefined && !g.faces.has(raw.face))
      throw new TypeError('Use a matching mesh component selection and an optional incident face');
    const native = topology.select(g.doc,{from:raw.selection});
    const selected = new Set(native.ids), face = raw.face;
    const hit = {space:'topology',...(face !== undefined && {face})};
    if (domain === 'corners') return selection(g,domain,order([...g.corners.values()]
      .filter(row=>(face === undefined || row.face===face) && selected.has(row.vertex)).map(row=>row.id)),hit);
    if (domain === 'edges') {
      if (face === undefined) return selection(g,domain,native.ids,hit);
      const ids = native.ids.filter(id=>g.edges.get(id).sides.some(side=>side.face===face));
      return selection(g,domain,ids,hit,ids.map(edge=>({edge,face})));
    }
    const faces = face === undefined ? native.ids : native.ids.filter(id=>id===face);
    return selection(g,domain,domain === 'islands' ? order(faces.map(id=>g.atIsland.get(id))) : faces,hit);
  }

  function select(source, query = {}, {atlasFor} = {}) {
    if (!fields(query, ['domain', 'ids', 'atlas', 'from', 'uvSet', 'tint', 'topology']) || !domains.includes(query.domain) ||
        [query.ids, query.atlas, query.from, query.tint, query.topology].filter(n => n !== undefined).length !== 1)
      throw new TypeError('Choose a UV selection domain and IDs, an atlas location, a tint, or a saved selection');
    const g = graph(source,query.uvSet ?? query.from?.uvSet ?? 0), { domain, ids, atlas, from, tint } = query;
    if (query.topology !== undefined) return fromTopology(g,domain,query.topology);
    if (tint !== undefined) {
      if (domain !== 'faces' || !fields(tint, ['color', 'tolerance', 'match']))
        throw new TypeError('A vertex tint query needs the faces domain and a tint object');
      const { color, tolerance = 0, match = 'any' } = tint;
      if (!(tuple(color, 3, unit) || tuple(color, 4, unit)) || !unit(tolerance) || !['any', 'all'].includes(match))
        throw new RangeError('Vertex tint needs normalized RGB or RGBA, a channel tolerance in [0, 1], and any or all corners');
      const matched = [];
      for (const face of g.faces.values()) {
        const corners = face.corners.filter(corner=>meshCornerTint.matches(meshCornerTint.read(corner),color,tolerance));
        if (corners.length && (match === 'any' || corners.length === face.corners.length))
          matched.push({ face: face.id, corners: order(corners.map(corner => corner.id)) });
      }
      matched.sort((a, b) => a.face < b.face ? -1 : a.face > b.face ? 1 : 0);
      return { ...selection(g, domain, matched.map(row => row.face)), tint: { color: color.slice(), tolerance, match, matches: matched } };
    }
    if (atlas !== undefined) {
      if (!fields(atlas, ['at', 'texel', 'size', 'radius', 'face', 'material'])) throw new TypeError('Invalid UV atlas pick');
      return atlasSelection(g, domain, atlas,atlasFor);
    }
    if (from !== undefined && (from?.format !== selectionFormat || from.version !== 1 || from.mesh !== g.doc.id ||
        from.revision !== topology.revision(g.doc) || from.domain !== domain || (from.uvSet ?? 0)!==g.set))
      throw new RangeError('Use a UV selection from this mesh revision and domain');
    return selection(g, domain, known(g, domain, from === undefined ? ids : from.ids), from?.hit, from?.edgeSides);
  }

  function toTopologySelection(source,saved,domain = 'match') {
    const selected = select(source,{domain:saved?.domain,from:saved});
    const target = domain === 'match' ? meshDomains[selected.domain] : domain;
    if (!['vertices','edges','faces'].includes(target)) throw new TypeError('Choose a vertex, edge, face, or matching topology selection');
    return topology.select(source,{domain:target,ids:selected[target]});
  }

  function modelHit(mesh, frame, x, y) {
    const { w, h, passes } = frame, p = y * w + x;
    const slot = passes.surfaceSources[passes.sourceSurface[p]];
    if (slot?.kind !== 'mesh' || slot.asset !== mesh.id || slot.object !== mesh.objectId ||
        (slot.part ?? undefined) !== mesh.partId) return null;
    const draw = I.drawIndex(+slot.primitive,+passes.sourceTriangle[p]);
    const triangle = native.sourceTriangle(mesh, draw), source = topology.triangleSource(mesh, triangle);
    if (!source) return null;
    return { ...source, triangle, weights: Array.from(passes.sourceCoordinates.subarray(p * 3, p * 3 + 3)) };
  }

  function pickModel(mesh, frame, pixel, domain = 'faces', uvSet = 0) {
    const source = topology.sourceDocument(mesh), { w, h, passes } = frame ?? {};
    if (!source || !domains.includes(domain) || !Number.isSafeInteger(w) || !Number.isSafeInteger(h) ||
        !tuple(pixel, 2, Number.isSafeInteger) || pixel[0] < 0 || pixel[0] >= w || pixel[1] < 0 || pixel[1] >= h ||
        passes?.sourceSurface?.length !== w * h || passes.sourceTriangle?.length !== w * h ||
        passes.sourceCoordinates?.length !== w * h * 3 || !Array.isArray(passes.surfaceSources))
      throw new TypeError('Model selection needs a retained mesh and an in-bounds pixel in native source passes');
    const g = graph(source,uvSet), hit = modelHit(mesh, frame, ...pixel);
    if (!hit) return selection(g, domain, [], { space: 'model', pixel: pixel.slice(), status: 'miss' });
    const { face, triangle, weights } = hit;
    const blend = (key, length) => Array.from({ length }, (_, k) =>
      I.blend(...hit.corners.map(id=>g.corners.get(id)[key][k]),pack(weights)));
    const uv = blend('uv', 2), point = blend('position', 3), parent = g.faces.get(face);
    let id = domain === 'islands' ? g.atIsland.get(face) : face;
    if (domain === 'corners' || domain === 'edges') {
      const candidates = domain === 'corners' ?
        parent.corners.map(row => [row.id, I.separation(pack(point),pack(g.corners.get(row.id).position))]) :
        g.faceEdges.get(face).map(id => {
          const { corners } = g.edges.get(id).sides.find(row => row.face === face);
          return [id, segmentDistance(point, ...corners.map(id => g.corners.get(id).position))];
        });
      candidates.sort((a, b) => a[1] - b[1] || (a[0] < b[0] ? -1 : 1));
      id = candidates[0][0];
    }
    return selection(g, domain, [id], { space: 'model', status: 'hit', pixel: pixel.slice(), face, triangle, weights, uv },
      domain === 'edges' ? pickedSide(g,id,face) : undefined);
  }

  function modelFaces(mesh, frame) {
    const { w, h, passes } = frame;
    if (!topology.sourceDocument(mesh) || passes?.sourceSurface?.length !== w * h ||
        passes.sourceTriangle?.length !== w * h || !Array.isArray(passes.surfaceSources))
      throw new TypeError('A model face map needs native source passes for retained topology');
    const cache = new Map(), faceAt = new Int32Array(w * h).fill(-1), faces = [];
    const ids = new Map();
    for (let p = 0; p < faceAt.length; p++) {
      const slot = passes.surfaceSources[passes.sourceSurface[p]];
      if (slot?.kind !== 'mesh' || slot.asset !== mesh.id || slot.object !== mesh.objectId ||
          (slot.part ?? undefined) !== mesh.partId) continue;
      const draw = I.drawIndex(+slot.primitive,+passes.sourceTriangle[p]);
      if (!cache.has(draw)) {
        const face = topology.triangleSource(mesh, native.sourceTriangle(mesh, draw))?.face;
        if (face !== undefined && !ids.has(face)) { ids.set(face, faces.length); faces.push(face); }
        cache.set(draw, ids.get(face) ?? -1);
      }
      faceAt[p] = cache.get(draw);
    }
    return { faces, faceAt };
  }

  return {inspect,select,toTopologySelection,pickModel,modelFaces};
}
