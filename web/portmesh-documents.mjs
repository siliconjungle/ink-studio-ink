import {layout,channel} from './portmesh-layout.mjs';
import {point,xyz} from './geometry-values.mjs';

// Keep attribute names, object descriptors and the native registration boundary
// here. Geometry validation, tessellation and edge incidence use numeric slots.
export function documents(I,register){
  const metadata=new WeakMap(),published=new WeakSet();
  const isMeshSmoothingGroup=id=>name(id)||Number.isSafeInteger(id)&&id>=0;
  const meshCornerTint={
    modes:['multiply','replace','alpha-blend','midpoint'],
    read({attributes}){
      const tint=attributes?.tint;
      return Array.isArray(tint)&&[3,4].includes(tint.length)&&tint.every(unit);
    },
    generic({attributes}){
      if(!this.read({attributes}))return attributes;
      const {tint,tintCoverage,...other}=attributes;
      return other;
    }
  };
  const MaterialUV=(()=>{
  const record = row => row && Object.getPrototypeOf(row)===Object.prototype;
  const key = set => 'uv/'+set;
  const isKey = value => typeof value==='string' && /^uv\/[1-9]\d*$/.test(value) && layout(+value.slice(3));
  function bindings(value) {
    if (value===undefined) return;
    if (!record(value) || Object.entries(value).some(([id,set])=>!channel(id)||!layout(set)))
      throw new TypeError('Material UV bindings need named channels and UV sets from 0 to 31');
    return Object.freeze(Object.fromEntries(Object.entries(value).sort(([a],[b])=>a<b?-1:1)));
  }

  function flags(value) {
    if (value===undefined) return;
    if (!record(value) || Object.entries(value).some(([id,flag])=>!isKey('uv/'+id)||typeof flag!=='boolean'))
      throw new TypeError('UV seam and pin flags need booleans on alternate layout numbers');
    const entries=Object.entries(value).filter(([,flag])=>flag);
    return entries.length ? Object.freeze(Object.fromEntries(entries)) : undefined;
  }

  function pivots(value) {
    if (value === undefined || value === null) return;
    if (!record(value) || Object.entries(value).some(([set,point])=>!/^\d+$/.test(set) || String(+set)!==set ||
        !layout(+set) || !Array.isArray(point) || point.length!==2 ||
        !Array.from(point).every(n=>Number.isFinite(n) && n>=0 && n<=1)))
      throw new TypeError('UV pivots need normalized coordinates on layouts 0 to 31');
    const entries = Object.entries(value);
    return entries.length ? Object.freeze(Object.fromEntries(entries.map(([set,point])=>[set,Object.freeze(point.slice())]))) : undefined;
  }

  const uv = (corner,set) => set ? corner.attributes?.[key(set)] : corner.uv;
    return {bindings,flags,pivots,key,isKey,uv};
  })();
  const format = 'ink-studio/mesh-topology';
  const maxTriangles = 250000;
  const maxCornersPerFace = 128;
  const name = value => typeof value === 'string' && Boolean(value.trim());
  const list = value => Array.isArray(value) || (ArrayBuffer.isView(value) && !(value instanceof DataView));
  const unit = value => Number.isFinite(value) && I.unit(value);
  const frozen = Object.freeze;
  const pair = (a, b) => a < b ? [a, b] : [b, a];
  const edgeKey = (a, b) => JSON.stringify(pair(a, b));

  function vector(value, size, check) {
    return list(value) && value.length === size && Array.from(value).every(check);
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

  function quadDiagonal(id, raw, corners) {
    if (raw === undefined) return;
    const slots = Array.isArray(raw) && raw.map(value=>corners.findIndex(corner=>corner.id===value));
    if (corners.length !== 4 || !slots || slots.length !== 2 || !Array.from(slots).every(i=>i>=0) ||
        Math.abs(slots[0]-slots[1]) !== 2)
      throw new RangeError('Face ' + id + ' diagonal needs two opposite corner IDs on a quad');
    return frozen(pair(...raw));
  }

  function quadSource(raw) {
    if (raw === undefined) return;
    const keys = ['mesh','face','revision','corners'];
    if (!raw || Object.getPrototypeOf(raw) !== Object.prototype || Object.keys(raw).some(key=>!keys.includes(key)) ||
        ![raw.mesh,raw.face,raw.revision].every(name) || !Array.isArray(raw.corners) || raw.corners.length !== 3 ||
        !Array.from(raw.corners).every(name) || new Set(raw.corners).size !== 3)
      throw new TypeError('A quad split source needs a mesh, face, revision and three distinct source corners');
    return frozen({mesh:raw.mesh,face:raw.face,revision:raw.revision,corners:frozen(raw.corners.slice())});
  }

  function tessellate(face,vertices){
    const points=face.corners.map(row=>point(vertices.get(row.vertex).position.map(Math.fround)));
    const diagonal=face.diagonal?face.corners.findIndex(row=>row.id===face.diagonal[0]):4;
    const {error,faces}=I.tessellate(points,diagonal);
    if(error===3)throw new RangeError('Face '+face.id+' needs a simple polygon with nonzero area');
    if(error===4)throw new RangeError('Face '+face.id+' diagonal would leave the quad or collapse a triangle');
    if(error===1)throw Error('Profile has no area');
    if(error)throw Error('Profile is not simple or cannot be triangulated');
    return faces;
  }
  function vertexWeights(value, id) {
    if (value === undefined) return {};
    if (!value || Object.getPrototypeOf(value) !== Object.prototype ||
        Object.entries(value).some(([channel, weight]) => !name(channel) ||
          ['__proto__', 'prototype', 'constructor'].includes(channel) || !unit(weight)))
      throw new RangeError('Vertex ' + id + ' needs named weights in [0, 1]');
    return { weights: frozen(Object.fromEntries(Object.keys(value).sort().map(channel => [channel, value[channel]]))) };
  }

  function skinSettings(value) {
    if (value === undefined || value === null) return;
    const { joints, locked = [], mirrors = [], fallback = joints?.[0] } = value;
    const jointName = id => name(id) && id.length<=256 && !['__proto__', 'prototype', 'constructor'].includes(id);
    const roster = Array.isArray(joints) && new Set(joints);
    if (Object.getPrototypeOf(value) !== Object.prototype ||
        Object.keys(value).some(key => !['joints', 'locked', 'mirrors', 'fallback'].includes(key)) ||
        !roster || !roster.size || roster.size > 256 || roster.size !== joints.length ||
        !Array.from(roster).every(jointName) || !roster.has(fallback) ||
        !Array.isArray(locked) || new Set(locked).size !== locked.length || !Array.from(locked).every(id => roster.has(id)) ||
        !Array.isArray(mirrors) || !Array.from(mirrors).every(pair => Array.isArray(pair) && vector(pair, 2, id => roster.has(id))) ||
        new Set(mirrors.flat()).size !== mirrors.length * 2)
      throw new TypeError('Mesh skin needs unique joint IDs, a known fallback, valid locks, and disjoint mirror pairs');
    return frozen({ joints:frozen(joints.slice()), fallback, locked:frozen(joints.filter(id => locked.includes(id))),
      mirrors:frozen(mirrors.map(pair => frozen(pair.slice()))) });
  }

  function cornerAttributes(value, face) {
    if (value === undefined) return undefined;
    if (!value || Object.getPrototypeOf(value) !== Object.prototype)
      throw new TypeError('Face ' + face + ' needs named corner attributes');
    const entries = Object.entries(value).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
    for (const [channel, data] of entries) {
      if (channel.startsWith('uv/') && (!MaterialUV.isKey(channel) || !vector(data, 2, unit)))
        throw new RangeError('Alternate UV corner attributes need uv/1 through uv/31 and a normalized UV pair');
      if (!name(channel) || ['__proto__', 'prototype', 'constructor'].includes(channel) ||
          !(Number.isFinite(data) || Array.isArray(data) && data.length >= 1 && data.length <= 4 && Array.from(data).every(Number.isFinite)))
        throw new TypeError('Face ' + face + ' corner attributes need finite scalars or vectors of up to four values');
    }
    return frozen(Object.fromEntries(entries.map(([key, data]) => [key, Array.isArray(data) ? frozen(data.slice()) : data])));
  }

  function edgeSettings({ smooth, crease, uvSeam, uvSeams }) {
    const alternate=MaterialUV.flags(uvSeams);
    if (smooth !== undefined && typeof smooth !== 'boolean' || crease !== undefined && !unit(crease) ||
        uvSeam !== undefined && typeof uvSeam !== 'boolean')
      throw new RangeError('Edge smooth and UV seam need booleans and crease needs a weight in [0, 1]');
    return { ...(smooth !== undefined && { smooth }), ...(crease !== undefined && { crease }), ...(uvSeam && { uvSeam }), ...(alternate && {uvSeams:alternate}) };
  }

  function shadingSettings(source) {
    if (source === undefined || source === null) return undefined;
    if (Object.getPrototypeOf(source) !== Object.prototype ||
        Object.keys(source).some(key => key !== 'smooth' && key !== 'weighting') ||
        source.smooth !== undefined && typeof source.smooth !== 'boolean' ||
        source.weighting !== undefined && !['uniform', 'area', 'angle', 'area-angle'].includes(source.weighting))
      throw new TypeError('Mesh shading needs smooth and a uniform, area, angle or area-angle weighting');
    return frozen({ ...(source.smooth !== undefined && { smooth: source.smooth }),
      ...(source.weighting !== undefined && { weighting: source.weighting }) });
  }

  function cornerNormal(value) {
    if (value === undefined) return undefined;
    const length = vector(value, 3, Number.isFinite) && Math.hypot(...value);
    if (!Number.isFinite(length) || !length) throw new RangeError('An authored corner normal needs a finite nonzero XYZ vector');
    return frozen(xyz(I.cornerUnit(point(value))));
  }

  function read(source) {
    if (metadata.has(source)) return source;
    const { format: type = format, version = 1, id, shading: authoredShading, skin: authoredSkin, vertices: inputVertices,
      edges: inputEdges = [], faces: inputFaces, uvBindings:inputBindings, uvPivots:inputPivots, tintBlend:inputTintBlend } = source ?? {};
    if (type !== format || version !== 1 || !name(id))
      throw new TypeError('Use a version 1 mesh topology document with a mesh ID');
    const shading = shadingSettings(authoredShading), skin = skinSettings(authoredSkin), vertices = new Map(), uvBindings=MaterialUV.bindings(inputBindings);
    if (inputTintBlend!==undefined && !meshCornerTint.modes.includes(inputTintBlend))
      throw new TypeError('Use multiply, replace, alpha-blend, or midpoint tint');
    const tintBlend = inputTintBlend;
    const uvPivots = MaterialUV.pivots(inputPivots);
    for (const [key, { position, weights }] of index(inputVertices, 'Vertices')) {
      if (!vector(position, 3, value => Number.isFinite(value) && Number.isFinite(Math.fround(value))))
        throw new RangeError('Vertex ' + key + ' needs a finite XYZ position');
      vertices.set(key, frozen({ id: key, position: frozen(Array.from(position)), ...vertexWeights(weights, key) }));
    }
    const authoredEdges = new Map();
    for (const [key, edge] of index(inputEdges, 'Edges')) {
      if (!vector(edge.vertices, 2, name) || edge.vertices[0] === edge.vertices[1])
        throw new RangeError('Edge ' + key + ' needs two distinct vertex IDs');
      const endpoints = edgeKey(...edge.vertices);
      if (authoredEdges.has(endpoints)) throw new RangeError('Duplicate edge endpoints for ' + key);
      authoredEdges.set(endpoints, { id: key, ...edgeSettings(edge) });
    }

    const corners=new Set(), slots=new Map(), pairs=[], rings=[], faces=[], triangles=[];
    let total=0;
    for (const [key, row] of index(inputFaces, 'Faces')) {
      const { material = 'default', smoothingGroup } = row;
      if (smoothingGroup !== undefined && !isMeshSmoothingGroup(smoothingGroup))
        throw new TypeError('A face smoothing group needs a nonempty name or nonnegative integer');
      if (!name(material) || !Array.isArray(row.corners) || row.corners.length < 3 || row.corners.length > maxCornersPerFace)
        throw new RangeError('Face ' + key + ' needs a material ID and 3 to ' + maxCornersPerFace + ' corners');
      if (total + row.corners.length - 2 > maxTriangles)
        throw new RangeError('Mesh topology exceeds the render triangle budget');
      const used = new Set();
      let layout;
      const ring = frozen(Array.from(row.corners, corner => {
        const { id: cornerId, vertex, uv = [0, 0], uvPinned } = corner ?? {};
        if (!name(cornerId) || corners.has(cornerId) || !vertices.has(vertex) || used.has(vertex) || !vector(uv, 2, unit) ||
            uvPinned !== undefined && typeof uvPinned !== 'boolean')
          throw new RangeError('Face ' + key + ' needs unique corners, distinct existing vertices and normalized UV pairs with optional boolean pins');
        corners.add(cornerId);
        used.add(vertex);
        const attributes = cornerAttributes(corner.attributes, key), normal = cornerNormal(corner.normal);
        if (attributes?.tintCoverage!==undefined && (!unit(attributes.tintCoverage) || !meshCornerTint.read({attributes})))
          throw new RangeError('Corner tint coverage needs a normalized tint and unit weight');
        const uvPins=MaterialUV.flags(corner.uvPins);
        if (uvPins && Object.keys(uvPins).some(set=>!attributes?.[MaterialUV.key(set)]))
          throw new RangeError('Pin an authored UV layout on corner '+cornerId);
        const shape = JSON.stringify(Object.entries(meshCornerTint.generic({attributes}) ?? {})
          .map(([id, data]) => [id, Array.isArray(data) ? data.length : 0]));
        if (layout !== undefined && layout !== shape) throw new TypeError('Face ' + key + ' must use one corner attribute layout');
        layout = shape;
        return frozen({ id: cornerId, vertex, uv: frozen(Array.from(uv)), ...(attributes && { attributes }),
          ...(normal && { normal }), ...(uvPinned && { uvPinned }), ...(uvPins && {uvPins}) });
      }));
      const diagonal = quadDiagonal(key,row.diagonal,ring);
      const sourceQuad = quadSource(row.sourceQuad);
      const face = frozen({ id: key, material, corners:ring, ...(diagonal && {diagonal}), ...(sourceQuad && {sourceQuad}),
        ...(smoothingGroup !== undefined && {smoothingGroup}) });
      const keys=ring.map((corner,i)=>{
        const next=ring[(i+1)%ring.length],endpoints=edgeKey(corner.vertex,next.vertex);
        if(!slots.has(endpoints)){
          slots.set(endpoints,pairs.length);
          pairs.push({key:endpoints,vertices:frozen(pair(corner.vertex,next.vertex))});
        }
        return slots.get(endpoints);
      });
      rings.push(keys);
      faces.push(face);
      const cap=tessellate(face,vertices);
      triangles.push(cap);
      total+=cap.length;
    }
    for(const [endpoints,key] of authoredEdges){
      if(!slots.has(endpoints))throw new RangeError('Edge '+key.id+' is not a polygon boundary');
    }
    const incidence=I.incidence(rings,pairs.length);
    const retainedEdges=incidence.keys.map(slot=>{
      const {key,vertices}=pairs[slot];
      return {...(authoredEdges.get(key)??{id:'edge/'+key}),vertices};
    });
    index(retainedEdges, 'Edges');
    const usedSets=new Set(Object.values(uvBindings ?? {}).filter(Boolean));
    if (usedSets.size && (!faces.length || faces.some(face=>[...usedSets].some(set=>!MaterialUV.uv(face.corners[0],set)))))
      throw new RangeError('A bound UV layout needs authored coordinates on every face');
    const doc = frozen({ format, version, id, vertices: frozen([...vertices.values()]),
      edges: frozen(retainedEdges.map(frozen)), faces: frozen(faces),
      ...(shading && { shading }), ...(skin && { skin }), ...(uvBindings && {uvBindings}), ...(uvPivots && {uvPivots}), ...(tintBlend && {tintBlend}) });
    metadata.set(doc,{incidence,triangles});
    return doc;
  }
  function create(source){
    if(published.has(source))return source;
    const doc=read(source);
    // Studio's private document registry is also used by unported editors.
    // Register only documents leaving this module, never inspection inputs.
    const output=register(Object.isFrozen(source)?source:doc);
    metadata.set(output,metadata.get(doc));
    published.add(output);
    return output;
  }
  function inspect(source){
    const doc=read(source),meta=metadata.get(doc),{incidence}=meta;
    meta.uses??=new Array(doc.edges.length);
    const edges=doc.edges.map((edge,i)=>{
      const uses=meta.uses[i]??=incidence.uses[incidence.keys[i]].map(({face,first,last})=>{
        const row=doc.faces[face];
        return frozen({face:row.id,from:row.corners[first].id,to:row.corners[last].id});
      });
      return {...edge,uses:uses.slice()};
    });
    return {id:doc.id,vertices:doc.vertices.length,faces:doc.faces.length,triangles:incidence.triangles,edges};
  }
  function* trianglesOf(doc){
    const {triangles}=metadata.get(doc);
    for(const [i,cap] of triangles.entries())for(const {a,b,c} of cap)
      yield {face:doc.faces[i],local:[a,b,c]};
  }
  return {read,create,inspect,trianglesOf,edgeSettings};
}
