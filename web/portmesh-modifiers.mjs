import {limitSurface} from './portmesh-limit.mjs';
import {point as pack,xyz as unpack} from './geometry-values.mjs';
import {record,context,crossesWinding,pair,subdivision} from './portmesh-subdivision.mjs';

export function facingChanges(I){
  const area=points=>I.polygon(points.map(pack),pack(points[0]));
  function describeFacing(doc, viewFrom) {
    const vertices = new Map(doc.vertices.map(row=>[row.id,row.position]));
    const faces = new Map(doc.faces.map(row=>[row.id,row]));
    return id => {
      const ring = faces.get(id).corners;
      const order = ring.map(({vertex})=>vertex);
      const normal = unpack(I.unitNormal(area(order.map(vertex=>vertices.get(vertex).map(Math.fround))))).map(n=>n||0);
      const dot = viewFrom && I.axisDot(normal,viewFrom);
      return { corners:ring.map(row=>row.id), vertices:order, normal,
        ...(viewFrom && {facing:Math.abs(dot)<1e-10 ? 'edge-on' : dot>0 ? 'front' : 'back'}) };
    };
  }

  function changes(before, after, pairs, viewFrom) {
    if (!pairs.length) return [];
    const previous = describeFacing(before,viewFrom), next = describeFacing(after,viewFrom);
    return pairs.map(({from,to=from})=>({face:to,...(from!==to && {source:from}),before:previous(from),after:next(to)}));
  }

  return changes;
}

export function modifiers(I,topology,meshes,K,readDocument){
  // Studio tracks immutable documents in a private WeakSet shared with its editors.
  const {clone,freeze}=K.procedural.data;
  const {run,subdivide}=subdivision(I,topology,readDocument);
  const point=(v,n)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
  const area=points=>I.polygon(points.map(pack),pack(points[0]));
  function unit(v,label){
    const length=Math.hypot(...v);
    if(!Number.isFinite(length)||!length)throw new TypeError(label+' needs a finite nonzero direction');
    return unpack(I.direction(pack(v)));
  }
  function viewDirection(raw){
    if(raw===undefined)return;
    const length=Math.hypot(...raw);
    if(!Number.isFinite(length)||!length)throw new TypeError('viewFrom needs a nonzero XYZ direction');
    return unpack(I.unitNormal(pack(raw))).map(x=>x||0);
  }
  const changes=facingChanges(I);
  const name = value => typeof value === 'string' && value.trim().length > 0;
  const positive = n => Number.isFinite(n) && I.positiveValue(n);
  const bool = n => typeof n === 'boolean';
  const memberList = value => Array.isArray(value) && value.length && value.every(name) && new Set(value).size === value.length;
  const count = (n, max) => Number.isSafeInteger(n) && I.validCount(n,max);
  const optional = (value, check) => value === undefined || check(value);
  const xyz = value => point(value, 3);
  const kinds = {
    mirror: { origin: n => optional(n, xyz), normal: xyz, weld: n => optional(n, bool),
      tolerance: n => optional(n, positive), flipU: n => optional(n, bool),
      winding: n => optional(n, value => value === 'reverse' || value === 'preserve'), viewFrom: n => optional(n,xyz) },
    array: { count: n => count(n, 32), step: xyz },
    bevel: { edges: n => optional(n, memberList), width: positive, segments: n => optional(n, value => count(value, 16)),
      profile: n => optional(n, value => name(value) || record(value, ['points'])), join: n => optional(n, name),
      weights: n => optional(n, Array.isArray), material: n => optional(n, name), protect: n => optional(n, value => !!value) },
    shell: { faces: n => optional(n, memberList), thickness: positive,
      rim: n => optional(n, value => record(value, ['material', 'uv'])),
      interior: n => optional(n, value => record(value, ['material', 'uv'])), minWall: n => optional(n, positive) },
    subdivision: { levels: n => count(n, 3) },
    projection: { target: name, direction: xyz, distance: positive, vertices: n => optional(n, memberList),
      bidirectional: n => optional(n, bool), offset: n => optional(n, Number.isFinite),
      miss: n => optional(n, value => value === 'keep' || value === 'error') }
  };

  function validate(row) {
    if (typeof row?.kind !== 'string' || !Object.hasOwn(kinds, row.kind) || typeof row.id !== 'string' ||
        !/^[\w.-]{1,64}$/.test(row.id) || !optional(row.enabled, bool))
      throw new TypeError('Mesh modifiers need a stable ID, supported kind and optional boolean enabled');
    const fields = kinds[row.kind];
    if (!record(row, ['id', 'kind', 'enabled', ...Object.keys(fields)]) ||
        !Object.entries(fields).every(([field, accepts]) => accepts(row[field])))
      throw new TypeError('Invalid parameters on mesh modifier ' + row.id + ' (' + row.kind + ')');
  }

  const revision = doc => topology.revision(doc);
  function repeatBudget(doc, times) {
    const { triangles, vertices } = topology.inspect(doc);
    if (I.copyLimit(triangles,vertices,times))
      throw new RangeError('Mesh copies exceed the topology budget');
  }
  function copies(doc, op, diagnostics) {
    const g = context(topology,doc,op.id);
    return { vertices: [...doc.vertices], edges: [...doc.edges], faces: [...doc.faces], fresh: g.fresh,
      ...(diagnostics&&{lineage:{vertices:[],edges:[],faces:[],corners:[]}}) };
  }
  function copy(doc, state, vertex, normal, flip, flipU) {
    const names = new Map(doc.vertices.map(row => [row.id, vertex(row)]));
    for (const [from,to] of names) if(from!==to) state.lineage?.vertices.push({from,to});
    function next(domain,kind,from) {
      const to=state.fresh(kind);
      state.lineage?.[domain].push({from,to});
      return to;
    }
    for (const edge of doc.edges) {
      const vertices = edge.vertices.map(id => names.get(id));
      if (vertices.some((id, i) => id !== edge.vertices[i])) state.edges.push({ ...edge, id:next('edges','edge',edge.id), vertices });
    }
    for (const face of doc.faces) {
      const corners = face.corners.map(row => ({ ...row, id:next('corners','corner',row.id), vertex: names.get(row.vertex),
        ...(row.normal && normal && { normal: normal(row.normal) }), ...(flipU && { uv: [1 - row.uv[0], row.uv[1]] }) }));
      const diagonal = face.diagonal?.map(id=>corners[face.corners.findIndex(c=>c.id===id)].id);
      state.faces.push({ ...face, id:next('faces','face',face.id), corners: flip ? corners.reverse() : corners,
        ...(diagonal && {diagonal}) });
    }
  }
  function result(doc, { vertices, edges, faces }) {
    return topology.create({ ...doc, vertices, edges, faces });
  }

  function array(doc, op, _target, diagnostics) {
    if (op.count === 1) return { document: doc };
    if (!(Math.hypot(...op.step) > 0)) throw new RangeError('Array step needs a nonzero offset');
    repeatBudget(doc, op.count);
    const state = copies(doc, op, diagnostics);
    for (let i = 1; i < op.count; i++) copy(doc, state, source => {
      const id = state.fresh('vertex');
      state.vertices.push({ ...source, id, position: I.advance(source.position, op.step, i) });
      return id;
    });
    return { document: result(doc, state), diagnosticLineage:state.lineage,evidence: { copies: op.count } };
  }

  function mirror(doc, op, _target, diagnostics) {
    repeatBudget(doc, 2);
    const { origin = [0, 0, 0], tolerance = .000001, weld = true, winding = 'reverse' } = op;
    const viewFrom = viewDirection(op.viewFrom);
    const axis = unit(op.normal, 'Mirror normal'), state = copies(doc, op, diagnostics || viewFrom !== undefined);
    const dist = new Map(doc.vertices.map(row => [row.id, I.distanceToPlane(pack(row.position),pack(origin),pack(axis))]));
    const seam = new Set(weld ? [...dist].filter(([, d]) => Math.abs(d) <= tolerance).map(([id]) => id) : []);
    if (weld && [...dist.values()].some(d => d > tolerance) && [...dist.values()].some(d => d < -tolerance))
      throw new RangeError('A welded mirror needs a cage on one side of its mirror plane');
    const faces = doc.faces.filter(face => !face.corners.every(row => seam.has(row.vertex)));
    if (!faces.length) throw new RangeError('Mirror would leave no faces outside the weld plane');
    const used = new Set(faces.flatMap(face => face.corners.map((row, i) =>
      pair(row.vertex, face.corners[(i + 1) % face.corners.length].vertex))));
    const edges = doc.edges.filter(row => used.has(pair(...row.vertices)));
    state.faces = [...faces];
    state.edges = [...edges];
    state.vertices = state.vertices.map(row => seam.has(row.id) && dist.get(row.id) !== 0 ?
      { ...row, position: I.advance(row.position, axis, -dist.get(row.id)) } : row);
    copy({ ...doc, faces, edges }, state, source => {
      if (seam.has(source.id)) return source.id;
      const id = state.fresh('vertex');
      state.vertices.push({ ...source, id, position: I.advance(source.position, axis, -2 * dist.get(source.id)) });
      return id;
    }, n => unpack(I.reflected(pack(n),pack(axis),winding==='reverse')), winding === 'reverse', op.flipU);
    const document = result(doc, state);
    const seamWinding = [];
    const corners = seam.size && winding === 'preserve' &&
      new Map(document.faces.flatMap(face=>face.corners.map(corner=>[corner.id,corner])));
    if (seam.size) for (const edge of topology.inspect(document).edges) {
      if (!edge.vertices.every(id => seam.has(id))) continue;
      if (edge.uses.length > 2)
        throw new RangeError('Welded mirror would create a non-manifold seam at ' + edge.id);
      if (corners && edge.uses.length === 2 && crossesWinding(...edge.uses,corners))
        seamWinding.push({edge:edge.id,faces:edge.uses.map(use=>use.face).sort()});
    }
    return { document, diagnosticLineage:state.lineage,
      evidence: { weldedVertices: seam.size, removedPlaneFaces: doc.faces.length - faces.length,
        winding, mirroredFaces:faces.length, seamWinding, ...(viewFrom && {viewFrom}),
        ...(state.lineage && {facing:changes(doc,document,state.lineage.faces.slice(0,128),viewFrom)}) } };
  }

  function convexEdges(doc) {
    const g=context(topology,doc,''),normals=new Map(),faces=new Map(doc.faces.map(f=>[f.id,f]));
    const at=id=>g.vertices.get(id).position;
    function normal(id){
      if(!normals.has(id))normals.set(id,area(faces.get(id).corners.map(c=>at(c.vertex))));
      return normals.get(id);
    }
    return g.edges.flatMap(edge=>{
      if(edge.uses.length!==2||crossesWinding(...edge.uses,g.corners))return [];
      const [a,b]=edge.uses;
      return I.convex(normal(a.face),normal(b.face),pack(at(g.corners.get(a.from).vertex)),
        pack(at(g.corners.get(a.to).vertex)))?[edge.id]:[];
    });
  }

  function bevel(doc, { id, edges, enabled, kind, protect, ...settings }) {
    const ids = edges ?? convexEdges(doc);
    if (!ids.length) return { document: doc, evidence: { edges: [] } };
    const selection = topology.select(doc, { domain: 'edges', ids });
    const planned = topology.planBevel(doc, { id, revision: revision(doc), bevel: { ...settings, selection },
      ...(protect && { protect }) });
    return checked(planned);
  }

  function shell(doc, { id, faces, thickness, rim, interior, minWall }) {
    const selection = topology.select(doc, { domain: 'faces', ids: faces });
    const planned = topology.planFaceRegion(doc, { id, revision: revision(doc), selection,
      operation: { kind: 'thicken', distance: thickness },
      ...(rim && { rim }), ...(interior && { interior }), ...(minWall !== undefined && { minWall }) });
    return checked(planned);
  }

  function checked(plan) {
    if (!plan.report.canCommit) throw Object.assign(new RangeError(plan.report.issues.map(row =>
      row.message ?? row.kind).join(', ')), { report: plan.report });
    const evidence = Object.fromEntries(['kind', 'faces', 'issues', 'regions', 'protection', 'edges', 'wall']
      .filter(field => Object.hasOwn(plan.report, field)).map(field => [field, plan.report[field]]));
    return { document: plan.document, lineage: plan.patch.lineage, evidence };
  }

  function projection(doc, op, resolve) {
    const target = resolve?.(op.target);
    if (!target) throw new RangeError('Unknown projection target ' + op.target);
    const direction = unit(op.direction, 'Projection direction'), reverse = direction.map(n=>-n);
    const trace = meshes.rayQuery(topology.toSceneMesh(target), K);
    const vertices = new Map(doc.vertices.map(row => [row.id, row]));
    const ids = op.vertices ?? [...vertices.keys()], misses = [], changes = [];
    const epsilon = I.projectEpsilon(op.distance);
    function cast(p, direction) {
      return trace({ origin: I.advance(p, direction, -epsilon), direction, maxDistance: op.distance + epsilon });
    }
    for (const id of ids) {
      const row = vertices.get(id);
      if (!row) throw new RangeError('Unknown projection vertex ' + id);
      const a = cast(row.position, direction), b = op.bidirectional && cast(row.position, reverse);
      const hit = b && (!a || b.distance < a.distance) ? b : a;
      if (!hit) { misses.push(id); continue; }
      const position = I.advance(hit.point, hit.normal, op.offset ?? 0);
      if (I.separation(pack(position),pack(row.position)) > epsilon) changes.push({ ...row, position });
    }
    if (op.miss === 'error' && misses.length) throw new RangeError('Projection missed ' + misses.length + ' vertices on ' + op.target);
    return { document: changes.length ? topology.edit(doc, { vertices: changes }) : doc,
      evidence: { target: op.target, targetRevision: revision(topology.create(target)), checked: ids.length, moved: changes.length,
        missed: misses.length, samples: misses.slice(0, 64) } };
  }

  const operations={array,mirror,bevel,shell,projection};
  const domains = ['faces', 'edges', 'corners'];
  const ids = (doc, domain) => domain === 'corners' ? doc.faces.flatMap(face => face.corners.map(corner => corner.id)) :
    doc[domain].map(row => row.id);

  function modifierStack(source) {
    if (!Array.isArray(source) || source.length > 16) throw new TypeError('Use an ordered list of up to 16 mesh modifiers');
    const seen = new Set();
    for (const row of source) {
      validate(row);
      if (seen.has(row.id)) throw new RangeError('Duplicate mesh modifier ' + row.id);
      seen.add(row.id);
    }
    return freeze(clone(source));
  }

  function updateModifier(stack, id, patch) {
    const rows = modifierStack(stack);
    if (!patch || Object.getPrototypeOf(patch) !== Object.prototype ||
        Object.hasOwn(patch, 'id') || Object.hasOwn(patch, 'kind'))
      throw new TypeError('Update a mesh modifier by ID with parameter fields');
    if (!rows.some(row => row.id === id)) throw new RangeError('Unknown mesh modifier ' + id);
    return modifierStack(rows.map(row => row.id !== id ? row :
      Object.fromEntries(Object.entries({ ...row, ...clone(patch) }).filter(([, value]) => value !== null))));
  }

  function ancestry(doc, tracked = domains) {
    let prior = Object.fromEntries(tracked.map(domain => [domain, new Map(ids(doc, domain).map(id => [id, new Set([id])]))]));
    return {
      advance(next, hints) {
        const current = Object.fromEntries(tracked.map(domain => [domain, new Map(ids(next, domain)
          .filter(id => prior[domain].has(id)).map(id => [id, prior[domain].get(id)]))]));
        for (const domain of tracked) for (const { from, to } of hints?.[domain] ?? []) {
          const sources = prior[domain].get(from);
          if (sources) current[domain].set(to, new Set([...(current[domain].get(to) ?? []), ...sources]));
        }
        prior = current;
      },
      links() {
        return Object.fromEntries(tracked.map(domain => [domain, [...prior[domain]].flatMap(([to, sources]) =>
          [...sources].flatMap(from => from === to ? [] : [{ from, to }]))]));
      }
    };
  }

  function describe(document) {
    const { vertices, edges, faces, triangles } = topology.inspect(document);
    return { revision: topology.revision(document), vertices, edges: edges.length, faces, triangles };
  }

  function evaluateModifiers(source, modifiers, { through, target, diagnostics = false } = {}) {
    const cage = topology.create(source), stack = modifierStack(modifiers);
    const stop = through === undefined ? stack.length : stack.findIndex(row => row.id === through) + 1;
    if (through !== undefined && !stop) throw new RangeError('Unknown mesh modifier stage ' + through);
    const before = describe(cage), stages = [], lineage = ancestry(cage);
    const watchLineage=diagnostics ? ancestry(cage,['vertices',...domains]) : null;
    const captures = [], inspected = new WeakMap();
    const probe = value => {
      if (!inspected.has(value)) inspected.set(value,K.procedural.modelingDiagnostics.inspect(value));
      return inspected.get(value);
    };
    function record(stage, prior, links, start) {
      if (diagnostics) {
        const elapsedMs = performance.now() - start;
        stage.diagnostics = K.procedural.modelingDiagnostics.compare(probe(prior),probe(document),{lineage:links});
        stage.elapsedMs = elapsedMs;
        captures.push({id:stage.id,before:prior,after:document,lineage:links??{}});
      }
      stages.push(stage);
    }
    let document = cage, canApply = true, current = before, consumed = 0;
    for (const op of stack.slice(0, stop)) {
      const { id, kind } = op, input = current, prior = document;
      const start = diagnostics ? performance.now() : 0;
      if (op.enabled === false) record({ id, kind, status: 'bypassed', input, output: input },prior,undefined,start);
      else {
        let result;
        try {
          if (kind === 'subdivision') {
            const trace = ancestry(document);
            const subdivision = run(document, op.levels, (next, links) => trace.advance(next, links), id);
            result = { document: topology.create({ ...subdivision, id: cage.id }), lineage: trace.links(),
              evidence: { levels: op.levels } };
          } else result = operations[kind](document, op, target, diagnostics);
          if (result.document !== document) {
            lineage.advance(result.document, result.lineage);
            watchLineage?.advance(result.document,result.diagnosticLineage??result.lineage);
          }
          document = result.document;
          current = document === cage ? before : describe(document);
        } catch (error) {
          if (!(error instanceof RangeError || error instanceof TypeError)) throw error;
          canApply = false;
          record({ id, kind, status: 'blocked', input, message: error.message,
            ...(error.report && { evidence: error.report }) },prior,undefined,start);
          break;
        }
        record({ id, kind, status: 'evaluated', input, output: current, ...(result.evidence && { evidence: result.evidence }) },
          prior,result.diagnosticLineage??result.lineage,start);
      }
      consumed++;
    }
    const remaining = stack.slice(consumed);
    return freeze({ document, remaining, lineage: lineage.links(), ...(diagnostics && {captures,diagnosticLineage:watchLineage.links()}),
      report: { format: 'ink-studio/mesh-modifier-evaluation', version: 1, mesh: cage.id, before,
        output: current, canApply, stages, remaining: remaining.map(row => row.id) } });
  }

  return {modifierStack,updateModifier,evaluateModifiers,subdivide,queryLimitSurface:limitSurface(I,topology,readDocument,run,freeze)};
}
