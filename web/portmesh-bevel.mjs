import {point as pack,xyz} from './geometry-values.mjs';
import {context as topologyContext,subdivision,record,pair} from './portmesh-subdivision.mjs';

export function bevelAPI(I,C,topology,docs,meshes,K){
  const {freeze,clone}=K.procedural.data;
  const {point,cornerData,corners,requireWinding}=subdivision(C,topology,docs.read);
  const index=rows=>new Map(rows.map(row=>[row.id,row]));
  const name=value=>typeof value==='string'&&value.trim().length>0;
  const position=(g,id)=>g.vertices.get(id).position;
  const cyclic=(rows,i)=>rows[i%rows.length];
  const uv=([x,y])=>({x,y});
  const pairUV=({x,y})=>[x,y];
  const vector=(v,n)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
  function unit(v,label){
    if(!vector(v,3)||!I.vectorLength(pack(v)))throw new TypeError(label+' needs a finite nonzero direction');
    return xyz(C.direction(pack(v)));
  }
  function context(doc,{id,revision}){
    if(typeof id!=='string'||!/^[\w.-]{1,96}$/.test(id))throw new TypeError('Edge edit needs an operation ID and topology revision');
    if(revision!==topology.revision(doc))throw new RangeError('Stale mesh edge-edit revision');
    const g=topologyContext(topology,doc,id);
    return {...g,faces:index(doc.faces),byId:index(g.edges)};
  }
  function selection(g, saved, minimum = 1) {
    if (saved?.domain !== 'edges') throw new TypeError('Use a saved edge selection');
    const { ids } = topology.select(g.doc, { from: saved });
    if (ids.length < minimum) throw new RangeError('Select at least ' + minimum + ' edges');
    return ids.map(id => g.byId.get(id));
  }

  function settings(raw, selection, tolerance) {
    if (!record(raw, ['selection', 'width', 'segments', 'profile', 'join', 'weights', 'material']) ||
        !Number.isFinite(raw.width) || raw.width <= tolerance ||
        raw.material !== undefined && !name(raw.material) ||
        !['miter', 'patch'].includes(raw.join ?? 'miter'))
      throw new TypeError('Use bevel width above tolerance, with optional material and miter or patch corners');
    const { profile = 'round', join = 'miter', material, width, weights = [] } = raw;
    const custom = record(profile, ['points']);
    const count = raw.segments ?? (custom && Array.isArray(profile.points) ? profile.points.length - 1 : profile === 'chamfer' ? 1 : 3);
    if (!Number.isSafeInteger(count) || count < 1 || count > 16 || profile === 'chamfer' && count !== 1 ||
        !custom && !['chamfer', 'round'].includes(profile))
      throw new RangeError('Choose 1 chamfer segment, 1–16 round segments, or matching custom profile points');
    if (custom) {
      const points = profile.points;
      if (!Array.isArray(points) || points.length !== count + 1 ||
          !Array.from(points).every(p => Array.isArray(p) && p.length === 2 && Array.from(p).every(n => Number.isFinite(n) && n >= 0 && n <= 1)) ||
          points[0][0] !== 1 || points[0][1] !== 0 || points[count][0] !== 0 || points[count][1] !== 1 ||
          points.slice(1).some(([x, y], i) => x >= points[i][0] || y <= points[i][1]))
        throw new RangeError('Custom profile offsets must decrease in X and increase in Y from [1,0] to [0,1]');
    }
    const chosen = new Set(selection.map(edge => edge.id)), weightByEdge = new Map();
    if (!Array.isArray(weights)) throw new TypeError('Use a list of edge weights');
    for (const row of weights) {
      if (!record(row, ['edge', 'weight']) || !chosen.has(row.edge) || weightByEdge.has(row.edge) ||
          !Number.isFinite(row.weight) || row.weight < 0 || row.weight > 1)
        throw new RangeError('Specify at most one weight from 0 to 1 for each selected edge');
      weightByEdge.set(row.edge, row.weight);
    }
    return { profile, custom, count, weightByEdge, join, material, width, tolerance };
  }

  function planar(face,vertices,tolerance){
    const ps=face.corners.map(c=>pack(vertices.get(c.vertex).position));
    const n=unit(xyz(C.polygon(ps,ps[0])),'Face normal '+face.id);
    if(!I.planar(ps,pack(n),tolerance))throw new RangeError('Bevel needs planar incident polygons at face '+face.id);
    return pack(n);
  }
  function edgePlan(g, edge, config) {
    const weight = config.weightByEdge.get(edge.id) ?? 1, width = config.width * weight;
    if (width <= config.tolerance) return { edge: edge.id, weight, width, planes: [] };
    requireWinding(g, edge);
    if (edge.uses.length !== 2) throw new RangeError('Bevel requires two adjacent faces at edge ' + edge.id);
    const sorted = edge.uses.slice().sort((a, b) => a.face < b.face ? -1 : 1);
    const ids = sorted.map(use => use.face);
    const head = g.corners.get(sorted[0].from).vertex, tail = g.corners.get(sorted[0].to).vertex;
    const origin=pack(position(g,head)),end=pack(position(g,tail));
    if(!I.distance(origin,end))throw new TypeError('Bevel edge needs a finite nonzero direction');
    const normals=ids.map(id=>planar(g.faces.get(id),g.vertices,config.tolerance));
    const hinge=I.hinge(origin,end,...normals,width,config.count,config.custom?config.profile.points.map(uv):[],config.tolerance);
    if(hinge.error===1)throw new RangeError('Bevel requires a convex, non-flat hinge at edge '+edge.id);
    if(hinge.error===2)throw new RangeError('Custom bevel profiles must have a convex cross section');
    const planes=hinge.planes.map((plane,index)=>({
      id:edge.id,anchors:edge.vertices,seeds:ids,index,normal:plane.normal,origin:plane.origin,
      material:config.material??g.faces.get(ids[plane.first?0:1]).material,
      uv:p=>pairUV(I.bevelUV(hinge,plane,pack(p)))
    }));
    return {edge:edge.id,weight,width,planes,axis:hinge.axis,faces:ids,ends:edge.vertices};
  }
  function cornerPlan(g,state,vertex,edges,config,atVertex){
    const seeds=atVertex.get(vertex);
    const normals=seeds.map(id=>planar(g.faces.get(id),g.vertices,config.tolerance));
    const sources=[...state.faces.values()].filter(f=>f.feature?.anchors.includes(vertex));
    const ps=sources.flatMap(f=>f.corners.map(c=>pack(state.vertices.get(c.vertex).position)));
    const chart=I.joinPlane(pack(position(g,vertex)),normals,edges.map(row=>row.width),ps);
    if(!I.vectorLength(chart.normal))throw new TypeError('Corner normal at '+vertex+' needs a finite nonzero direction');
    if(!chart.found)return null;
    return {id:vertex,anchors:[vertex],seeds,corner:true,origin:chart.origin,normal:chart.normal,
      material:config.material??sources[0].material,uv:p=>pairUV(I.joinUV(chart,pack(p)))};
  }
  function pool(g) {
    return { vertices: new Map(g.vertices), faces: new Map(g.faces), ancestry: new Map(), conflicts: new Set() };
  }

  function isLocal(g, face, anchors) {
    return face.feature ? face.feature.anchors.some(id => anchors.has(id)) :
      g.faces.get(face.id).corners.some(corner => anchors.has(corner.vertex));
  }

  function outsideRegion(g,state,plane,distance){
    const anchors=new Set(plane.anchors),seeds=new Set(plane.seeds),faces=[...state.faces.values()];
    const slots=new Map(),incident=[],start=[];
    const via=faces.map((face,i)=>{
      const outside=face.corners.filter(c=>distance(c.vertex)>0);
      if(outside.length&&(seeds.has(face.id)||face.feature?.id===plane.id&&!face.feature.corner||
          plane.corner&&face.feature?.anchors.includes(plane.id)))start.push(i);
      return outside.map(({vertex})=>{
        if(!slots.has(vertex)){slots.set(vertex,slots.size);incident.push([]);}
        const id=slots.get(vertex);
        incident[id].push(i);
        return id;
      });
    });
    const picked=C.traverse(via,incident,start,faces.map(()=>true),faces.length).map(i=>faces[i]);
    for(const face of picked)if(!isLocal(g,face,anchors))
      throw new RangeError('Bevel would trim beyond the selected edge neighborhood at face '+face.id);
    return picked;
  }
  function samples(state,a,b,t){
    const x=state.ancestry.get(a)??[[a,1]],y=state.ancestry.get(b)??[[b,1]];
    const ids=[...new Set([...x,...y].map(([id])=>id))].sort();
    const slots=new Map(ids.map((id,i)=>[id,i]));
    const encode=([id,weight])=>({id:slots.get(id),weight});
    return I.blendAncestry(x.map(encode),y.map(encode),t,ids.length).map(({id,weight})=>[ids[id],weight]);
  }
  function clip(g,state,plane,tolerance){
    const vertices=[...state.vertices.values()];
    const offsets=I.signedOffsets(plane.origin,plane.normal,vertices.map(v=>pack(v.position)),tolerance);
    const distances=new Map(vertices.map((row,i)=>[row.id,offsets[i]]));
    const distance=id=>distances.get(id);
    const affected=outsideRegion(g,state,plane,distance),section=new Map(),inserted=new Map();
    if(!affected.length)return null;
    function intersect(a,b,f){
      const key=pair(a.vertex,b.vertex);
      if(!inserted.has(key)){
        const at=xyz(I.interpolate(pack(state.vertices.get(a.vertex).position),pack(state.vertices.get(b.vertex).position),f));
        const ancestry=samples(state,a.vertex,b.vertex,f);
        const {vertex}=point(g,ancestry);
        vertex.position=at;
        state.vertices.set(vertex.id, vertex);
        state.ancestry.set(vertex.id, ancestry);
        distances.set(vertex.id, 0);
        inserted.set(key, vertex.id);
      }
      const row = corners(g, [inserted.get(key)], [cornerData([[a, 1 - f], [b, f]])], state.conflicts)[0];
      if (a.normal || b.normal) {
        const normal=C.direction(I.interpolate(pack(a.normal??b.normal),pack(b.normal??a.normal),f));
        if(I.vectorLength(normal))row.normal=xyz(normal);
      }
      return row;
    }
    for(const face of affected){
      if(!face.feature)planar(face,state.vertices,tolerance);
      const result=I.clipRing(face.corners.map(c=>distance(c.vertex)));
      const ring=result.cuts.map(({i,j,t})=>i===j?face.corners[i]:intersect(face.corners[i],face.corners[j],t));
      if(result.split)
        throw new RangeError('Bevel would split the retained polygon into multiple regions at face ' + face.id);
      if (ring.length < 3) {
        if (!face.feature) throw new RangeError('Bevel consumes authored face ' + face.id);
        state.faces.delete(face.id);
        continue;
      }
      const revised = {...face,corners:ring};
      if (face.diagonal && (ring.length !== face.corners.length || ring.some((corner,i)=>corner.id!==face.corners[i].id)))
        delete revised.diagonal;
      state.faces.set(face.id, revised);
      for (const [i, a] of ring.entries()) {
        const b = cyclic(ring, i + 1);
        if (!distance(a.vertex) && !distance(b.vertex)) section.set(pair(a.vertex, b.vertex), []);
      }
    }
    for (const face of state.faces.values()) for (const [i, a] of face.corners.entries()) {
      const b = cyclic(face.corners, i + 1), key = pair(a.vertex, b.vertex);
      if (section.has(key)) section.get(key).push([a, b]);
    }
    const open = [...section.values()].filter(uses => uses.length === 1).map(([edge]) => edge);
    const names=[],slots=new Map();
    function slot(id){
      if(!slots.has(id)){slots.set(id,names.length);names.push(id);}
      return slots.get(id);
    }
    const links=open.map(([a,b])=>[slot(b.vertex),slot(a.vertex)]);
    const ids=I.loopOrder(links,names.length).map(i=>names[i]),samplesAt=new Map();
    if(!ids.length)throw new RangeError('Bevel needs a closed, single section around '+plane.id);
    if (ids.length > 128) throw new RangeError('Bevel section exceeds the supported polygon corner budget');
    for (const edge of open) for (const corner of edge) {
      if (!samplesAt.has(corner.vertex)) samplesAt.set(corner.vertex, []);
      samplesAt.get(corner.vertex).push(corner);
    }
    const data = ids.map(id => {
      const rows = samplesAt.get(id);
      return {samples:rows.map(corner=>[corner,1/rows.length]),uv:plane.uv(state.vertices.get(id).position)};
    });
    const face = { id: g.fresh(plane.corner ? 'corner-join' : 'bevel'), material: plane.material,
      feature: { id: plane.id, anchors: plane.anchors, ...(plane.corner && { corner: true }), ...(plane.index !== undefined && { index: plane.index }) },
      corners: corners(g, ids, data, state.conflicts) };
    state.faces.set(face.id, face);
    return face.id;
  }

  function delta(doc, state) {
    const faces = [], detail = [], used = new Set(), oldFaces = index(doc.faces);
    for (const { feature, ...face } of state.faces.values()) {
      for (const corner of face.corners) used.add(corner.vertex);
      if (feature) detail.push({ face: face.id, ...feature });
      const before = oldFaces.get(face.id);
      if (!before || before.corners !== face.corners) faces.push(face);
    }
    const vertices = [...state.ancestry.keys()].filter(id => used.has(id)).map(id => state.vertices.get(id));
    const unused = new Set(doc.faces.flatMap(face => face.corners.map(corner => corner.vertex)));
    const removeVertices = doc.vertices.flatMap(row => !used.has(row.id) && unused.has(row.id) ? [row.id] : []);
    return { detail, patch: {
      ...(vertices.length && { vertices }), ...(faces.length && { faces }), ...(removeVertices.length && { removeVertices })
    } };
  }

  const eps = 1e-8;

  function protectionSettings(doc, raw = {}) {
    if (!record(raw, ['faces', 'materials', 'paint', 'gaps']) ||
        ['faces', 'materials', 'paint', 'gaps'].some(key => raw[key] !== undefined && !Array.isArray(raw[key])))
      throw new TypeError('Protect authored faces, materials, UV paint rectangles, or gap rays');
    const { faces = [], materials = [], paint = [], gaps = [] } = raw, known = index(doc.faces);
    const slots = new Set(doc.faces.map(face => face.material));
    if (faces.some(id => !known.has(id)) || materials.some(id => !slots.has(id)) ||
        paint.length > 256 || gaps.length > 256)
      throw new RangeError('Use known face and material IDs and at most 256 paint rectangles and gap rays');
    for (const row of paint) {
      if (!record(row, ['face', 'min', 'max']) || !known.has(row.face) ||
          !vector(row.min, 2) || !vector(row.max, 2) ||
          row.min.some((n, i) => n < 0 || row.max[i] > 1 || row.max[i] - n <= 4 * eps))
        throw new RangeError('Protect a normalized UV rectangle on a known face');
    }
    const gapIds = new Set();
    const rays = gaps.map(row => {
      if (!record(row, ['id', 'origin', 'direction', 'distance']) || !name(row.id) || gapIds.has(row.id) ||
          !vector(row.origin, 3) || !Number.isFinite(row.distance) || row.distance <= 0)
        throw new TypeError('A protected gap needs an ID and a finite ray segment');
      gapIds.add(row.id);
      return { id: row.id, origin: row.origin, direction: unit(row.direction, 'Gap direction'), maxDistance: row.distance };
    });
    return { faces: new Set(faces), materials: new Set(materials), paint, rays };
  }

  function paintCheck(row,before,after,vertices,old,tolerance){
    const chart=(face,vs)=>({uv:face.corners.map(c=>uv(c.uv)),ps:face.corners.map(c=>pack(vs.get(c.vertex).position))});
    const result=I.paintCheck(chart(before,old),chart(after,vertices),uv(row.min),uv(row.max),before.material===after.material,tolerance);
    const reason=[null,'non-affine-uv','outside-authored-chart','trimmed-paint','displaced-paint'][result];
    return {...row,retained:!reason,...(reason&&{reason})};
  }
  function evaluate(doc, document, patch, rules, tolerance) {
    const before = index(doc.faces), oldVertices = index(doc.vertices), next = index(document.faces), vertices = index(document.vertices);
    const faces = (patch.faces ?? []).flatMap(({ id, material }) =>
      before.has(id) && (rules.faces.has(id) || rules.materials.has(material)) ? [id] : []);
    const paint = rules.paint.map(row => paintCheck(row, before.get(row.face), next.get(row.face), vertices, oldVertices, tolerance));
    const gaps = [];
    if (rules.rays.length) {
      const a = meshes.rayQuery(topology.toSceneMesh(doc), K), b = meshes.rayQuery(topology.toSceneMesh(document), K);
      for (const { id, ...ray } of rules.rays) {
        const before = a(ray)?.distance ?? null, after = b(ray)?.distance ?? null;
        gaps.push({ id, retained: before === null && after === null, before, after });
      }
    }
    return { faces, paint, gaps };
  }

  function lineage(g, state, document, detail, plans) {
    const features = new Map(detail.map(row => [row.face, row]));
    const plan = new Map(plans.map(row => [row.edge, row]));
    const edges = new Set(g.edges.map(row => row.id));
    const links = [];
    for (const edge of topology.inspect(document).edges) {
      if (edges.has(edge.id)) continue;
      const parents = new Set(edge.vertices.flatMap(id => state.ancestry.get(id)?.map(([id]) => id) ?? [id]));
      if (parents.size === 2) {
        const prior = g.byEnds.get(pair(...parents));
        if (prior) links.push({ from: prior.id, to: edge.id });
      }
      for (const use of edge.uses) {
        const feature = features.get(use.face), authored = feature && plan.get(feature.id);
        if (!authored || !edge.uses.some(other => authored.faces.includes(other.face))) continue;
        const [a,b]=edge.vertices.map(id=>pack(state.vertices.get(id).position));
        if (I.parallel(a,b,authored.axis)) links.push({ from: authored.edge, to: edge.id });
      }
    }
    const ids = new Map(links.map(row => [JSON.stringify([row.from, row.to]), row]));
    return [...ids.values()];
  }

  function planBevel(source, request) {
    const doc = topology.create(source);
    if (!request || Object.getPrototypeOf(request) !== Object.prototype ||
        Object.keys(request).some(key => !['id', 'revision', 'bevel', 'protect', 'tolerance'].includes(key)))
      throw new TypeError('Use a bevel ID, mesh revision, and bevel settings');
    const { id, revision, bevel, protect, tolerance = .0000001 } = request;
    if (!Number.isFinite(tolerance) || tolerance <= 0) throw new RangeError('Use a positive bevel tolerance');
    const g = context(doc, { id, revision });
    const edges = selection(g, bevel?.selection), rules = protectionSettings(doc, protect);
    const config = settings(bevel, edges, tolerance);
    const plans = edges.map(edge => edgePlan(g, edge, config));
    const state = pool(g), issues = [], used = new Map(), atVertex = new Map();
    const passes = plans.reduce((sum, row) => sum + row.planes.length, 0);
    if (passes > 512 || passes * doc.faces.length > 8000000) throw new RangeError('Bevel exceeds the plane and mesh work budget');

    for (const row of plans) if (row.planes.length) for (const id of row.ends) {
      if (!used.has(id)) used.set(id, []);
      used.get(id).push(row);
    }
    if (config.join === 'patch') for (const face of doc.faces) for (const { vertex } of face.corners) {
      if (!used.has(vertex)) continue;
      if (!atVertex.has(vertex)) atVertex.set(vertex, []);
      atVertex.get(vertex).push(face.id);
    }
    let document = doc, patch = {}, detail = [], health = null, protection = null;
    try {
      for (const row of plans) {
        let added = false;
        for (const plane of row.planes) if (clip(g, state, plane, tolerance)) added = true;
        if (row.planes.length && !added) throw new RangeError('Earlier bevels consumed selected edge ' + row.edge);
      }
      if (config.join === 'patch') for (const [id, edges] of used) if (edges.length >= 2) {
        const plane = cornerPlan(g, state, id, edges, config, atVertex);
        if (plane) clip(g, state, plane, tolerance);
      }
      ({ patch, detail } = delta(doc, state));
      if (patch.faces?.length) document = topology.edit(doc, patch);
    } catch (error) {
      if (!(error instanceof RangeError)) throw error;
      document = null;
      issues.push({ kind: 'invalid-bevel', message: error.message });
    }
    if (document) {
      if (patch.faces?.length) {
        const selected = topology.select(document, { domain: 'faces', ids: patch.faces.map(row => row.id) });
        health = topology.health(document, { selection: selected, duplicateDistance: 0, sliverQuality: 0, limit: 32 });
        if (health.counts.selfIntersections || health.counts.nonManifold || health.counts.winding)
          issues.push({ kind: 'surface-contact', counts: health.counts });
        if (!health.work.intersectionsComplete) issues.push({ kind: 'check-budget' });
        const links = lineage(g, state, document, detail, plans);
        if (links.length) patch.lineage = { edges: links };
      }
      protection = evaluate(doc, document, patch, rules, tolerance);
      if (protection.faces.length) issues.push({ kind: 'protected-face', faces: protection.faces });
      if (protection.paint.some(row => !row.retained)) issues.push({ kind: 'protected-paint' });
      if (protection.gaps.some(row => !row.retained)) issues.push({ kind: 'protected-gap' });
    }
    const report = { format: 'ink-studio/mesh-bevel', version: 1, mesh: doc.id, request: clone(request),
      beforeRevision: topology.revision(doc), afterRevision: document && topology.revision(document),
      canCommit: !issues.length, issues, health, protection, faces: detail,
      edges: plans.map(({ edge, weight, width }) => ({ edge, weight, width })),
      vertices: (patch.vertices ?? []).map(({ id }) => ({ id, sources: state.ancestry.get(id) })),
      attributeConflicts: [...state.conflicts].sort(), lineage: patch.lineage ?? null };
    return freeze({ document, patch, report });
  }

  return planBevel;
}
