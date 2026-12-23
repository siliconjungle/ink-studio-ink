import {point,xyz} from './geometry-values.mjs';

export function selection(I,topology){
  const isMeshSmoothingGroup=id=>typeof id==='string'&&!!id.trim()||Number.isSafeInteger(id)&&id>=0;
  function read(region, w, h) {
    if (!region || Object.getPrototypeOf(region) !== Object.prototype ||
        ![w, h].every(n => Number.isSafeInteger(n) && n >= 1 && n <= 1024))
      throw new TypeError('A mesh selection region needs a native view up to 1024 × 1024');
    const { type, rect, points, radius } = region;
    if (type === 'marquee' && Object.keys(region).every(key => ['type', 'rect'].includes(key))) {
      if (!Array.isArray(rect) || rect.length !== 4 || !Array.from(rect).every(Number.isSafeInteger))
        throw new TypeError('A marquee needs an integer [x, y, width, height] rectangle');
      const [x, y, width, height] = rect;
      if (!I.inRect(x,y,width,height,w,h))
        throw new RangeError('A marquee must fit inside the native view');
      return { type, rect: [x, y, width, height] };
    }
    if (type !== 'brush' || Object.keys(region).some(key => !['type', 'points', 'radius'].includes(key)) ||
        !Array.isArray(points) || !points.length || points.length > 4096 ||
        !Array.from(points).every(p => Array.isArray(p) && p.length === 2 && Number.isFinite(p[0]) &&
          Number.isFinite(p[1]) && p[0] >= 0 && p[0] <= w && p[1] >= 0 && p[1] <= h) ||
        !Number.isFinite(radius) || radius <= 0 || radius > Math.max(w, h))
      throw new RangeError('A brush needs 1–4096 view points and a positive radius in native pixels');
    return { type, points: points.map(([x, y]) => [x || 0, y || 0]), radius };
  }

  const format = 'ink-studio/mesh-selection';
  const visibilityFormat = 'ink-studio/mesh-component-visibility';
  const domains = ['vertices', 'edges', 'faces'];
  const modes = ['loop', 'ring', 'boundary', 'island', 'open-edges', 'normal-patch'];
  const filterKeys = ['materials', 'smoothingGroups', 'seam', 'crease', 'visibility', 'backfaces', 'facing'];
  const degreeRange = n => Number.isFinite(n) && I.validDegrees(n);
  const withinAngle = (a, b, cosine) => I.nearAxis(I.axisDot(a,b),cosine);
  const graphs = new WeakMap();
  const record = (value, keys) => !!value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const ids = (values, map) => {
    if (!Array.isArray(values)) throw new TypeError('Component IDs need an array');
    for (const id of values) {
      if (!map.has(id)) throw new RangeError('Unknown mesh component ' + id);
    }
    return new Set(values);
  };
  const unique = values => [...new Set(values)];
  const index = rows => new Map(rows.map(row => [row.id, row]));
  const edgeKey = (a, b) => JSON.stringify(a < b ? [a, b] : [b, a]);
  const connector = domain => domain === 'edges' ? 'vertices' : 'edges';

  function graph(doc) {
    if (graphs.has(doc)) return graphs.get(doc);
    const vertices = index(doc.vertices), edges = index(topology.inspect(doc).edges), faces = index(doc.faces);
    const atVertex = new Map(doc.vertices.map(({ id }) => [id, { edges: [], faces: [] }]));
    const atFace = new Map(), corners = new Map(), atEdge = new Map(), edgeByPair = new Map();
    for (const { id, vertices } of edges.values()) for (const vertex of vertices) atVertex.get(vertex).edges.push(id);
    for (const face of faces.values()) {
      atFace.set(face.id, { vertices: face.corners.map(corner => corner.vertex), edges: [] });
      for (const corner of face.corners) {
        corners.set(corner.id, corner);
        atVertex.get(corner.vertex).faces.push(face.id);
      }
    }
    for (const { id, uses, vertices } of edges.values()) {
      atEdge.set(id, { faces: uses.map(use => use.face), vertices });
      edgeByPair.set(edgeKey(...vertices), id);
      for (const use of uses) atFace.get(use.face).edges.push(id);
    }
    function related(domain, id, into) {
      const element = domain === 'vertices' ? atVertex.get(id) : domain === 'faces' ? atFace.get(id) : atEdge.get(id);
      return element[into];
    }
    const result = { tables:new Map(), slots:new Map([...vertices.keys()].map((id,i)=>[id,i])), components: { vertices, edges, faces }, related, corners, atFace, edgeByPair, normals: new Map() };
    graphs.set(doc, result);
    return result;
  }

  // Opaque authored IDs remain in JS. Traverse dense component and connector
  // indices in Ink so incident faces never need a full adjacency clique.
  function traverse(g,domain,seeds,steps,include,next){
    if(!steps||!seeds.size)return new Set(seeds);
    const cached=!next&&g.tables.get(domain);
    let table=cached;
    if(!table){
      const keys=[...g.components[domain].keys()];
      const slot=new Map(keys.map((id,i)=>[id,i]));
      const via=connector(domain);
      const mids=next?keys:[...g.components[via].keys()];
      const mid=next?slot:new Map(mids.map((id,i)=>[id,i]));
      const links=keys.map((id,i)=>next?[i]:g.related(domain,id,via).map(k=>mid.get(k)));
      const rows=mids.map(id=>(next?next(id):g.related(via,id,domain)).map(k=>slot.get(k)));
      table={keys,slot,links,rows};
      if(!next)g.tables.set(domain,table);
    }
    const {keys,slot,links,rows}=table;
    const picked=I.traverse(links,rows,[...seeds].map(k=>slot.get(k)),
      include?keys.map(id=>include(id)):Array(keys.length).fill(true),Math.min(steps,keys.length));
    return new Set(picked.map(i=>keys[i]));
  }
  const layers=(g,domain,seeds,steps,include)=>traverse(g,domain,new Set(seeds),steps,include);
  const flood=(g,seeds,next)=>traverse(g,'edges',seeds,Infinity,null,next);

  function openRim(g) {
    const result = new Map();
    return vertex => {
      if (!result.has(vertex)) {
        const edges = g.related('vertices', vertex, 'edges').map(id => g.components.edges.get(id));
        const open = edges.filter(edge => edge.uses.length === 1);
        result.set(vertex, open.length === 2 && edges.every(edge => edge.uses.length <= 2) ?
          open.map(edge => edge.id) : []);
      }
      return result.get(vertex);
    };
  }

  function acrossVertex(g, edge, rim, boundaryOnly) {
    const { vertices, uses } = g.components.edges.get(edge);
    if (uses.length > 2 || boundaryOnly && uses.length !== 1) return [];
    return vertices.flatMap(vertex => {
      const around = g.related('vertices', vertex, 'edges');
      if (uses.length === 1) return rim(vertex).filter(id => id !== edge);
      if (around.length !== 4 || around.some(id => g.components.edges.get(id).uses.length !== 2) ||
          g.related('vertices', vertex, 'faces').some(id => g.atFace.get(id).vertices.length !== 4)) return [];
      const adjacent = new Set(uses.flatMap(({ face }) => g.atFace.get(face).edges));
      const opposite = around.filter(id => !adjacent.has(id));
      return opposite.length === 1 ? opposite : [];
    });
  }

  function acrossFace(g, edge) {
    const { uses, vertices } = g.components.edges.get(edge);
    if (uses.length > 2) return [];
    return uses.flatMap(({ face }) => {
      const ring = g.atFace.get(face);
      if (ring.vertices.length !== 4) return [];
      return ring.edges.filter(id => {
        const candidate = g.components.edges.get(id);
        return I.opposite(...vertices.map(v=>g.slots.get(v)),...candidate.vertices.map(v=>g.slots.get(v)),candidate.uses.length);
      });
    });
  }

  function boundary(g, faces) {
    const candidates = unique([...faces].flatMap(id => g.related('faces', id, 'edges')));
    return new Set(candidates.filter(id => {
      const { uses } = g.components.edges.get(id);
      return uses.length === 1 || uses.some(use => !faces.has(use.face));
    }));
  }

  function onBoundary(g, domain, id) {
    const edges = domain === 'edges' ? [id] : g.related(domain, id, 'edges');
    return !edges.length || edges.some(edge => g.components.edges.get(edge).uses.length === 1);
  }

  function convert(g, selection, from, to, match) {
    if (from === to) return selection;
    const targets = unique([...selection].flatMap(id => g.related(from, id, to)));
    return new Set(match === 'any' ? targets : targets.filter(id => g.related(to, id, from).every(other => selection.has(other))));
  }

  function seam(g, edge) {
    if (edge.uvSeam) return true;
    if (edge.uses.length < 2) return false;
    const pairs = edge.uses.map(use => {
      const a = g.corners.get(use.from), b = g.corners.get(use.to);
      return a.vertex === edge.vertices[0] ? [...a.uv, ...b.uv] : [...b.uv, ...a.uv];
    });
    return pairs.some(pair => pair.some((n, i) => I.separated(n,pairs[0][i])));
  }

  function normal(g, id) {
    if (g.normals.has(id)) return g.normals.get(id);
    const points = g.atFace.get(id).vertices.map(vertex => g.components.vertices.get(vertex).position);
    const result=xyz(I.faceNormal(points.map(point),point(points[0])));
    g.normals.set(id, result);
    return result;
  }

  function openEdges(g, seeds) {
    const open = id => g.components.edges.get(id).uses.length === 1;
    return layers(g, 'edges', [...seeds].filter(open), Infinity, open);
  }

  function normalPatch(g, seeds, degrees) {
    if (seeds.size === g.components.faces.size) return seeds;
    const result = new Set(seeds), groups = new Map(), cosine = I.axisCos(degrees);
    for (const seed of seeds) {
      const axis = normal(g, seed), key = axis.join(',');
      if (!groups.has(key)) groups.set(key, { axis, ids: [] });
      groups.get(key).ids.push(seed);
    }
    for (const { axis, ids } of groups.values()) {
      if (result.size === g.components.faces.size) break;
      const patch = layers(g, 'faces', ids, Infinity, id => withinAngle(axis, normal(g, id), cosine));
      for (const id of patch) result.add(id);
    }
    return result;
  }

  function facingTest(domain, facing) {
    if (facing === undefined) return;
    const { direction, tolerance = 0 } = facing ?? {};
    if (domain !== 'faces' || !record(facing, ['direction', 'tolerance']) ||
        typeof direction !== 'string' || !/^[+-][xyz]$/.test(direction) || !degreeRange(tolerance))
      throw new TypeError('A facing filter needs faces, a signed axis, and a tolerance from 0 to 180 degrees');
    const axis = [0, 0, 0];
    axis['xyz'.indexOf(direction[1])] = direction[0] === '+' ? 1 : -1;
    const cosine = I.axisCos(tolerance);
    return (g, id) => withinAngle(axis, normal(g, id), cosine);
  }

  function filtered(doc, g, domain, selection, filter, { visibility, object, part }) {
    if (filter === undefined) return selection;
    if (!record(filter, filterKeys)) throw new TypeError('Invalid mesh selection filter');
    const { materials, smoothingGroups, seam: uv, crease, visibility: view, backfaces, facing } = filter;
    const facesDirection = facingTest(domain, facing);
    if (materials !== undefined && (!Array.isArray(materials) || !materials.length ||
        !Array.from(materials).every(id => typeof id === 'string' && id.trim())))
      throw new TypeError('Material filters need one or more material IDs');
    if (smoothingGroups !== undefined && (domain !== 'faces' || !Array.isArray(smoothingGroups) || !smoothingGroups.length ||
        !Array.from(smoothingGroups).every(id => id === null || isMeshSmoothingGroup(id))))
      throw new TypeError('Filter faces by one or more smoothing group names or numbers, or null for unassigned faces');
    if (uv !== undefined && typeof uv !== 'boolean') throw new TypeError('Use a boolean seam filter');
    if (crease !== undefined && !record(crease, ['min', 'max'])) throw new TypeError('Creases need a degree range');
    const { min = 0, max = 180 } = crease ?? {};
    if (crease && (![min, max].every(Number.isFinite) || min < 0 || max > 180 || min > max))
      throw new RangeError('Crease angles must range from 0 to 180 degrees');
    if (backfaces !== undefined && (!['include', 'exclude'].includes(backfaces) || !['visible', 'through'].includes(view)))
      throw new TypeError('Choose backfaces include or exclude with visible or through selection');
    let eligible;
    if (view !== undefined) {
      if (!['visible', 'hidden', 'through'].includes(view)) throw new RangeError('Choose visible, hidden, or through components');
      if (visibility?.format !== visibilityFormat || visibility.version !== 1 ||
          visibility.mesh !== doc.id || visibility.revision !== topology.revision(doc))
        throw new RangeError('Capture mesh visibility for this topology revision before filtering');
      if (object !== undefined && visibility.object !== undefined &&
          (visibility.object !== object || visibility.part !== part))
        throw new RangeError('Capture mesh visibility for the selected scene object and part');
      const participation = visibility.participation;
      const lane = view === 'through' ? backfaces === 'exclude' ? 'throughFront' : 'through' : 'visibleFront';
      const needsParticipation = view === 'through' || backfaces === 'exclude';
      if (needsParticipation && !Array.isArray(participation?.[lane]?.[domain]))
        throw new RangeError('Capture mesh visibility with through and backface participation before filtering');
      eligible = ids((needsParticipation ? participation[lane] : visibility.visible)?.[domain], g.components[domain]);
    }

    const materialIds = materials && new Set(materials), groups = smoothingGroups && new Set(smoothingGroups), matches = new Map();
    function edgeMatches(id) {
      if (matches.has(id)) return matches.get(id);
      const edge = g.components.edges.get(id);
      let accepted = uv === undefined || uv === seam(g, edge);
      if (accepted && crease) {
        const directions = edge.uses.length === 2 && edge.uses.map(({ face }) => normal(g, face));
        accepted=!!directions&&I.crease(point(directions[0]),point(directions[1]),min,max);
      }
      matches.set(id, accepted);
      return accepted;
    }
    return new Set([...selection].filter(id => {
      if (eligible && eligible.has(id) !== (view !== 'hidden')) return false;
      if (facesDirection && !facesDirection(g, id)) return false;
      if (groups && !groups.has(g.components.faces.get(id).smoothingGroup ?? null)) return false;
      if (materialIds) {
        const faces = domain === 'faces' ? [id] : g.related(domain, id, 'faces');
        if (!faces.some(face => materialIds.has(g.components.faces.get(face).material))) return false;
      }
      if (uv === undefined && !crease) return true;
      const edges = domain === 'edges' ? [id] : g.related(domain, id, 'edges');
      return edges.some(edgeMatches);
    }));
  }

  function combine(doc, g, domain, { from, region, operation = 'replace', ids: operandIds, filter }, context) {
    if (!['replace', 'add', 'subtract', 'invert'].includes(operation) || operation !== 'replace' && !from ||
        operation === 'invert' && (region !== undefined || operandIds !== undefined) ||
        ['add', 'subtract'].includes(operation) && region === undefined && operandIds === undefined)
      throw new TypeError('Add and subtract need a saved selection and a region or IDs. Invert needs a saved selection');
    const components = g.components[domain];
    const base = from ? ids(from.ids, components) : new Set();
    const candidates = operandIds === undefined ? new Set(components.keys()) : ids(operandIds, components);
    if (region !== undefined) {
      const { visibility } = context;
      if (!Array.isArray(visibility?.grid) || visibility.grid.length !== 2)
        throw new RangeError('Capture mesh visibility for this selection region');
      const shape = read(region, ...visibility.grid);
      const saved = visibility.regional?.query;
      if (!saved || JSON.stringify(shape) !== JSON.stringify(read(saved, ...visibility.grid)))
        throw new RangeError('Capture mesh visibility for this selection region');
      if (filter !== undefined && !record(filter, filterKeys)) throw new TypeError('Invalid mesh selection filter');
      const mode = filter?.visibility === undefined ? 'visible' : filter.visibility;
      if (!['visible', 'through'].includes(mode)) throw new TypeError('A selection region needs visible or through mode');
      filter = { ...filter, visibility: mode };
      const { visible, participation } = visibility.regional;
      context = { ...context, visibility: { ...visibility, visible, participation } };
    }
    const operand = filtered(doc, g, domain, candidates, filter, context);
    if (operation === 'replace') return operand;
    if (operation === 'add') return new Set([...base, ...operand]);
    if (operation === 'subtract') return new Set([...base].filter(id => !operand.has(id)));
    return new Set([...operand].filter(id => !base.has(id)));
  }

  function select(source, request, { visibility, object, part } = {}) {
    if (!record(request, ['domain', 'ids', 'from', 'traverse', 'normalAngle', 'grow', 'shrink', 'convert', 'match', 'filter', 'region', 'operation']))
      throw new TypeError('Use a mesh component selection query');
    const doc = topology.create(source), revision = topology.revision(doc), g = graph(doc);
    const { from, traverse, normalAngle, grow = 0, shrink = 0, convert: into, match = 'any', filter } = request;
    const combining = request.region !== undefined || request.operation !== undefined;
    const context = { visibility, object, part };
    let domain = request.domain === undefined ? from?.domain : request.domain;
    if (!domains.includes(domain) || into !== undefined && !domains.includes(into) ||
        !['any', 'all'].includes(match) || request.match !== undefined && into === undefined)
      throw new TypeError('Choose vertices, edges or faces and an optional conversion match');
    if (traverse !== undefined && !modes.includes(traverse)) throw new TypeError('Unknown mesh selection traversal');
    if (traverse === 'open-edges' && domain !== 'edges') throw new TypeError('Connected open edges need the edge domain');
    if (traverse === 'normal-patch') {
      if (domain !== 'faces' || !degreeRange(normalAngle) ||
          (from === undefined && request.ids === undefined && request.region === undefined))
        throw new TypeError('A normal patch needs face seeds and normalAngle from 0 to 180 degrees');
    } else if (normalAngle !== undefined) throw new TypeError('normalAngle needs normal-patch traversal');
    if (![grow, shrink].every(n => Number.isSafeInteger(n) && n >= 0 && n <= 128))
      throw new RangeError('Grow and shrink need 0 to 128 steps');
    if (from !== undefined && (!combining && request.ids !== undefined || from?.format !== format || from.version !== 1 ||
        from.mesh !== doc.id || from.revision !== revision || from.domain !== domain || !Array.isArray(from.ids)))
      throw new RangeError('Use a saved selection for the same topology revision and domain');
    const seeds = from === undefined ? request.ids : from.ids;
    let selection = combining ? combine(doc, g, domain, request, context) :
      seeds === undefined ? new Set(g.components[domain].keys()) : ids(seeds, g.components[domain]);
    if (traverse === 'open-edges') selection = openEdges(g, selection);
    else if (traverse === 'normal-patch') selection = normalPatch(g, selection, normalAngle);
    else if (traverse === 'island') selection = layers(g, domain, selection, Infinity);
    else if (traverse === 'boundary' && domain === 'faces') {
      selection = boundary(g, selection);
      domain = 'edges';
    } else if (traverse !== undefined) {
      if (domain !== 'edges' || traverse !== 'boundary' && seeds === undefined && request.region === undefined)
        throw new TypeError('Loop and ring traversal need edge seeds, and boundaries need an edge or face domain');
      if (traverse === 'ring') selection = flood(g,selection, id => acrossFace(g, id));
      else {
        const open = traverse === 'boundary', rim = openRim(g);
        if (open) selection = new Set([...selection].filter(id => g.components.edges.get(id).uses.length === 1));
        selection = flood(g,selection, id => acrossVertex(g, id, rim, open));
      }
    }
    if (grow) selection = layers(g, domain, selection, grow);
    if (shrink && selection.size) {
      const outside = new Set(), via = connector(domain);
      for (const id of g.components[domain].keys()) if (!selection.has(id))
        for (const mid of g.related(domain, id, via)) outside.add(mid);
      const border = new Set([...selection].filter(id => onBoundary(g, domain, id) ||
        g.related(domain, id, via).some(mid => outside.has(mid))));
      for (const id of layers(g, domain, border, shrink - 1, other => selection.has(other))) selection.delete(id);
    }
    const facingSource = filter?.facing !== undefined && domain === 'faces';
    if (!combining && facingSource) selection = filtered(doc, g, domain, selection, filter, context);
    if (into !== undefined) {
      selection = convert(g, selection, domain, into, match);
      domain = into;
    }
    if (!combining && !facingSource) selection = filtered(doc, g, domain, selection, filter, context);
    return Object.freeze({ format, version: 1, mesh: doc.id, revision, domain, ids: Object.freeze([...selection].sort()) });
  }

  return {select};
}
