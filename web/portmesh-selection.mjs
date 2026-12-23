import {pair} from './portmesh-surface.mjs';
import {point} from './geometry-values.mjs';

export function selection(I,topology,document){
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
  function graph(doc){
    if(graphs.has(doc))return graphs.get(doc);
    const edges=topology.inspect(doc).edges;
    const components=Object.fromEntries(domains.map(key=>[key,new Map(doc[key].map((v,i)=>[v.id,i]))]));
    const vertex=v=>components.vertices.get(v);
    const corners=new Map(doc.faces.flatMap(face=>face.corners.map(c=>[c.id,c])));
    const relations=I.relations(doc.vertices.length,edges.map(e=>e.vertices.map(vertex)),
      doc.faces.map(f=>f.corners.map(c=>vertex(c.vertex))),edges.map(e=>e.uses.map(u=>components.faces.get(u.face))));
    const result={relations,components,
      normals(){
        return this.values??=doc.faces.map(f=>{
          const points=f.corners.map(c=>point(doc.vertices[vertex(c.vertex)].position));
          return I.faceNormal(points,points[0]);
        });
      },
      seams(){
        return this.sides??=edges.map(e=>({seam:!!e.uvSeam,sides:e.uses.map(u=>{
          const a=corners.get(u.from),b=corners.get(u.to);
          return {a:pair(a.uv),b:pair(b.uv),flip:a.vertex!==e.vertices[0]};
        })}));
      }};
    graphs.set(doc,result);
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
    return {direction:point(axis),cosine};
  }

  function criteria(doc, g, domain, filter={}, { visibility, object, part }) {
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

    const materialIds=materials&&new Set(materials),groups=smoothingGroups&&new Set(smoothingGroups);
    return {
      visible:eligible?doc[domain].map(row=>eligible.has(row.id)!==(view==='hidden')):[],
      groups:groups?doc.faces.map(row=>groups.has(row.smoothingGroup??null)):[],
      materials:materialIds?doc.faces.map(row=>materialIds.has(row.material)):[],
      direction:facesDirection?.direction??point([0,0,0]),cosine:facesDirection?.cosine??0,
      facing:!!facesDirection,crease:!!crease,lo:min,hi:max,seams:uv===undefined?0:uv?2:1
    };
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
    return {base,candidates,operation:['replace','add','subtract','invert'].indexOf(operation),
      criteria:criteria(doc,g,domain,filter,context)};
  }

  function select(source, request, { visibility, object, part } = {}) {
    if (!record(request, ['domain', 'ids', 'from', 'traverse', 'normalAngle', 'grow', 'shrink', 'convert', 'match', 'filter', 'region', 'operation']))
      throw new TypeError('Use a mesh component selection query');
    const doc = document(source), revision = topology.revision(doc), g = graph(doc);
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
    const input=combining?combine(doc,g,domain,request,context):{
      candidates:seeds===undefined?new Set(g.components[domain].keys()):ids(seeds,g.components[domain]),operation:0
    };
    if((traverse==='loop'||traverse==='ring')&&(domain!=='edges'||seeds===undefined&&request.region===undefined)||
       traverse==='boundary'&&domain==='vertices')
      throw new TypeError('Loop and ring traversal need edge seeds, and boundaries need an edge or face domain');
    const intermediate=traverse==='boundary'&&domain==='faces'?'edges':domain;
    const target=into??intermediate;
    const checkDomain=filter?.facing!==undefined&&intermediate==='faces'?'faces':target;
    const rules=input.criteria??criteria(doc,g,checkDomain,filter,context);
    const query={domain:domains.indexOf(domain),target:domains.indexOf(target),mode:modes.indexOf(traverse)+1,
      operation:input.operation,before:combining,angle:normalAngle??0,grow,shrink,all:match==='all',
      base:input.base?doc[domain].map(row=>input.base.has(row.id)):[],
      seed:doc[domain].map(row=>input.candidates.has(row.id))};
    const picked=I.selectComponents(g.relations,query,rules,
      rules.facing||rules.crease||traverse==='normal-patch'?g.normals():[],
      rules.seams||rules.crease?g.seams():[]);
    const selected=picked.map(i=>doc[target][i].id).sort();
    return Object.freeze({format,version:1,mesh:doc.id,revision,domain:target,ids:Object.freeze(selected)});
  }

  return {select};
}
