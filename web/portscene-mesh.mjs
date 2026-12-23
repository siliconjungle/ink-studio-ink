import {point as vec,xyz,transform as frame} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

// Keep Studio's typed buffers, streams, graph descriptors and host validators.
// The reference services are resolved from the pinned kit at installation.
export function scene(I,{KIT:K,AreaLights}) {
  const P=K.procedural, G=P.geometry, M=K.mesh, T=P.transforms;
  const A={};
  const length=p=>Math.hypot(p[0],p[1],p[2]);
  const normalize=p=>xyz(I.normalize(vec(p),length(p)));
  const integer = (n, lo, hi) => Number.isSafeInteger(n) && I.within(n, lo, hi);
  const range = (n, lo, hi) => Number.isFinite(n) && I.within(n, lo, hi);
  const coordinate = n => range(n, -1e6, 1e6);
  const vector = (value, n) => Array.isArray(value) && value.length === n && Array.from(value).every(coordinate);
  const list = value => Array.isArray(value) || ArrayBuffer.isView(value) && typeof value.length === 'number';
  const record = P.graphTypes.validator('record');

  function color(value) {
    if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) {
      const rgb = parseInt(value.slice(1), 16);
      return [rgb >> 16, rgb >> 8 & 255, rgb & 255].map(n => I.channel(n));
    }
    if (vector(value, 3) && value.every(n => range(n, 0, 1))) return value.slice();
    throw new TypeError('Expected an RGB color in #rrggbb or normalized channels');
  }


  function bounds(value) {
    if (!vector(value?.min, 3) || !vector(value?.max, 3) || value.min.some((n, i) => !I.ordered(n, value.max[i])))
      throw new RangeError('Expected finite increasing XYZ bounds');
    return { min: value.min.slice(), max: value.max.slice() };
  }


  function indexed(source) {
    const { points, faces } = G.topology(source);
    if (!faces.length || faces.some(face => face.length !== 3) || !points.every(p => vector(p, 3)))
      throw new RangeError('Expected finite XYZ triangle geometry');
    const { vcol, tmat, mats, uvs, normals } = source;
    const channel = (value, length, validate) => value == null ||
      list(value) && value.length === length && Array.from(value).every(validate);
    const materials = mats ?? [{ name: 'default', rgb: [.7, .7, .7] }];
    if (!Array.isArray(materials) || !integer(materials.length, 1, 65535) ||
        !Array.from(materials).every(m => typeof m?.name === 'string') ||
        !channel(tmat, faces.length, n => integer(n, 0, materials.length - 1)) ||
        !channel(vcol, I.countFor(points.length, 3), n => range(n, 0, 1)) ||
        !channel(uvs, I.countFor(points.length, 2), coordinate) || !channel(normals, I.countFor(points.length, 3), coordinate))
      throw new RangeError('Invalid mesh material, color, normal or UV buffer');
    const mesh = M.make(points.flat(), faces.flatMap(face => Array.from(face)), vcol, tmat,
      materials.map(({ name, rgb }) => ({ name, rgb: color(rgb) })));
    if (uvs) mesh.uvs = Float32Array.from(uvs);
    if (normals) mesh.normals = Float32Array.from(normals);
    return mesh;
  }

  function fromStream(stream, materials) {
    if (!stream.positions.length) throw new RangeError('Geometry has no triangles');
    const indices = Uint32Array.from({ length: stream.positions.length / 3 }, (_, i) => i);
    const tmat = new Uint16Array(indices.length / 3);
    for (const group of stream.groups) tmat.fill(Number(group.material) || 0, group.start / 3, (group.start + group.count) / 3);
    const mesh = M.make(stream.positions, indices, null, tmat, materials);
    mesh.uvs = stream.uv;
    mesh.normals = stream.normals;
    return mesh;
  }

  function toStream(mesh) {
    const out = G.builder(), { pos, tri, uvs, normals, tmat } = mesh;
    const tuple = (values, i, n) => Array.from(values.subarray(i * n, i * n + n));
    for (let i = 0; i < tri.length; i += 3) {
      const ids = [tri[i], tri[i + 1], tri[i + 2]], points = ids.map(j => tuple(pos, j, 3));
      out.triangle(...points, { material: String(tmat[i / 3]) },
        uvs && ids.map(j => tuple(uvs, j, 2)), normals && ids.map(j => tuple(normals, j, 3)));
    }
    return out.finish();
  }


  function box({ center = [0, 0, 0], half = [.5, .5, .5], color: tint = '#b7bccb' } = {}) {
    if (!vector(center, 3) || !vector(half, 3) || half.some(n => n <= 0)) throw new RangeError('Box needs a center and positive half sizes');
    const vertices=[];
    for(const z of [-1,1])for(const [x,y] of [[-1,-1],[1,-1],[1,1],[-1,1]])
      vertices.push(xyz(I.boxCorner(vec(center),vec(half),x,y,z)));
    return G.toKitMesh(P.pieces.convex(vertices,P.pieces.boxFaces).mesh, () => color(tint));
  }

  function tube(start, end, { radius = .2, sides = 12, color: tint = '#b7bccb' } = {}) {
    if (!vector(start, 3) || !vector(end, 3) || length(xyz(I.delta(vec(start), vec(end)))) < 1e-7 || !range(radius, 1e-6, 1e4) || !integer(sides, 3, 32))
      throw new RangeError('Tube needs distinct endpoints, a positive radius and 3 to 32 sides');
    const axis=vec(normalize(xyz(I.delta(vec(end),vec(start)))));
    const x=vec(normalize(xyz(I.tangent(axis)))), y=I.perpendicular(axis,x);
    const vertices=[],polygons=[[],[]];
    for(const endpoint of [start,end])for(let i=0;i<sides;i++){
      const a=I.angle(i,sides);
      vertices.push(xyz(I.ring(vec(endpoint),x,y,radius,Math.cos(a),Math.sin(a))));
    }
    for(let i=0;i<sides;i++){
      const j=(i+1)%sides;
      polygons[0].push(i);
      polygons[1].push(i+sides);
      polygons.push([i,j,j+sides,i+sides]);
    }
    return G.toKitMesh(P.pieces.convex(vertices,polygons).mesh, () => color(tint));
  }

  function triangulate(rings, { z = 0, color: tint = '#b7bccb' } = {}) {
    if (!range(z, -1e6, 1e6)) throw new RangeError('Invalid triangulation Z coordinate');
    const { points, triangles } = G.triangulatePolygon(rings);
    return indexed({ points: points.map(p => [...p, z]), faces: triangles, mats: [{ name: 'surface', rgb: color(tint) }] });
  }

  function measure(source) {
    const { points, faces } = G.topology(source);
    const min = [Infinity,Infinity,Infinity], max = [-Infinity,-Infinity,-Infinity];
    for (const p of points) for (let i=0;i<3;i++) {
      const n = +p[i];
      min[i] = numberValue(I.lower(min[i], n));
      max[i] = numberValue(I.upper(max[i], n));
    }
    const attributes = [{ name: 'position', domain: 'vertex', components: 3, samples: points.length }];
    for (const [name, values, domain, components] of [
      ['normal', source.normals, 'vertex', 3], ['uv', source.uvs, 'vertex', 2],
      ['color', source.vcol, 'vertex', 3], ['material', source.tmat ?? source.faceMaterials, 'face', 1]
    ]) {
      const count = domain === 'vertex' ? points.length : faces.length;
      if (list(values) && values.length === I.countFor(count, components) && Number.isFinite(values[0]))
        attributes.push({ name, domain, components, samples: count });
    }
    const authored = source.mats ?? source.materials;
    const materials = Array.isArray(authored) ? authored : [];
    return {
      bounds: { min, max }, vertices: points.length, faces: faces.length,
      triangles: faces.reduce((total, face) => I.triangles(total, face.length), 0),
      attributes, materialCount: materials.length,
      materials: materials.slice(0, 64).map((row, index) => row?.name ?? row?.id ?? (typeof row === 'string' ? row : String(index)))
    };
  }

  function transform(source, options = {}) {
    const mesh = indexed(source), pose = frame(T.local(options)), det = numberValue(I.determinant(pose.axes));
    if (!Number.isFinite(det) || !det) throw new RangeError('Mesh transform must be invertible');
    const point = (data, fn) => {
      for (let i = 0; i < data.length; i += 3) {
        const p = fn(pose, data.subarray(i, i + 3));
        if (!vector(p, 3)) throw new RangeError('Mesh transform exceeds the coordinate budget');
        data.set(p, i);
      }
    };
    point(mesh.pos, (pose,p) => xyz(I.position(pose,vec(p))).map(numberValue));
    if (mesh.normals) {
      const matrix = I.normalMatrix(pose.axes,det);
      point(mesh.normals, (_,n) => length(n)>1e-9 ?
        normalize(xyz(I.direction(matrix,vec(n))).map(numberValue)) : [0,0,0]);
    }
    if (det < 0) for (let i = 0; i < mesh.tri.length; i += 3)
      [mesh.tri[i + 1], mesh.tri[i + 2]] = [mesh.tri[i + 2], mesh.tri[i + 1]];
    return mesh;
  }

  function merge(sources) {
    if (!Array.isArray(sources) || !integer(sources.length, 1, 64)) throw new RangeError('Mesh merge expects 1 to 64 meshes');
    const pos = [], tri = [], colors = [], mats = [], tmat = [], uvs = [], normals = [];
    let hasUV = false, hasNormals = false, hasVertexColor = false, vertices = 0;
    for (const source of sources) {
      const mesh = indexed(source), size = mesh.pos.length / 3;
      if (!I.fits(vertices,size,tri.length,mesh.tri.length,mats.length,mesh.mats.length))
        throw new RangeError('Merged mesh exceeds the geometry budget');
      for (const p of mesh.pos) pos.push(p);
      for (const i of mesh.tri) tri.push(I.rebase(i,vertices));
      for (const m of mesh.tmat) tmat.push(I.rebase(m,mats.length));
      for (const material of mesh.mats) mats.push(material);
      if (mesh.uvs) hasUV = true;
      if (mesh.normals) hasNormals = true;
      if (mesh.vcol) hasVertexColor = true;
      for (let i = 0; i < size; i++) {
        uvs.push(mesh.uvs?.[i * 2] ?? 0, mesh.uvs?.[i * 2 + 1] ?? 0);
        for (let axis = 0; axis < 3; axis++) {
          normals.push(mesh.normals?.[i * 3 + axis] ?? 0);
          colors.push(mesh.vcol?.[i * 3 + axis] ?? 0);
        }
      }
      vertices += size;
    }
    // Vertex colors take precedence over face materials in native mesh shading.
    if (hasVertexColor && sources.some(source => !source.vcol))
      throw new TypeError('Merged meshes need either vertex colors on all inputs or face materials on all inputs');
    const result = K.mesh.make(pos, tri, hasVertexColor ? colors : null, tmat, mats);
    if (hasUV) result.uvs = Float32Array.from(uvs);
    if (hasNormals) result.normals = Float32Array.from(normals);
    return result;
  }

  function clip(source, planes, { cap = false, capColor = '#aa7b60' } = {}) {
    if (typeof cap !== 'boolean' || !Array.isArray(planes) || !integer(planes.length, 1, 32) ||
        !Array.from(planes).every(plane => vector(plane?.normal, 3) && length(plane.normal) > 1e-7 && Number.isFinite(plane.offset)))
      throw new RangeError('Clipping needs planes with finite normals and offsets');
    const mesh = indexed(source);
    if (mesh.vcol) throw new TypeError('Clipping requires mesh face materials');
    const stream = toStream(mesh);
    if (cap && mesh.mats.length === 65535) throw new RangeError('Convex cap exceeds the material budget');
    const material = String(mesh.mats.length);
    const result = cap ? G.clipConvex(stream, planes, { material }) : G.clipSurface(stream, planes);
    return fromStream(result, cap ? [...mesh.mats, { name: 'cap', rgb: color(capColor) }] : mesh.mats);
  }


  const probesPerCell = 16;

  function selection(value, count, name) {
    if (value === undefined) return;
    if (!list(value) || value.length > count)
      throw new RangeError('Invalid mesh scramble ' + name);
    const sorted = Array.from(value);
    if (!sorted.every(id => integer(id, 0, count - 1))) throw new RangeError('Invalid mesh scramble ' + name);
    const ids = new Set(sorted.sort((a, b) => a - b));
    if (ids.size !== value.length) throw new RangeError('Duplicate mesh scramble ' + name);
    return ids;
  }

  function donorGrid(points, donors, inside, size) {
    const cells = new Map();
    const site = id => points[id].map(n => I.cell(n,size));
    const ids = donors ?? points.keys();
    for (const id of ids) {
      if (!inside[id]) continue;
      const key = site(id).join(',');
      if (!cells.has(key)) cells.set(key, []);
      cells.get(key).push(id);
    }
    return function* near(id, dice) {
      const [x, y, z] = site(id);
      for (let dz = -1; dz <= 1; dz++) for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        const cell = cells.get([x + dx, y + dy, z + dz].join(','));
        if (!cell) continue;
        const start = I.pick(0,cell.length,dice());
        for (let n = 0; n < Math.min(cell.length, probesPerCell); n++) yield cell[(start + n) % cell.length];
      }
    };
  }

  function scrambleIndices(source, options = {}) {
    if (!record(options) || Object.keys(options).some(key =>
      !['faces', 'donors', 'bounds', 'amount', 'maxFaces', 'minDisplacement', 'maxDisplacement', 'seed', 'edits'].includes(key)))
      throw new TypeError('Invalid mesh scramble options');
    const { amount = .12, maxFaces = 128, minDisplacement = 0, maxDisplacement, seed = 0, edits } = options;
    if (!range(amount, 0, 1) || !integer(maxFaces, 0, 4096) || !Number.isSafeInteger(seed) ||
        !range(maxDisplacement, 1e-6, 4e6) || !range(minDisplacement, 0, maxDisplacement) ||
        edits !== undefined && (!Array.isArray(edits) || edits.length > maxFaces))
      throw new RangeError('Mesh scramble needs a bounded face count, amount and maximum displacement');
    const value = indexed(source), { pos, tri } = value, count = tri.length / 3;
    const faces = selection(options.faces, count, 'faces');
    const donors = selection(options.donors, pos.length / 3, 'donors');
    const box = options.bounds === undefined ? null : bounds(options.bounds);
    const points = Array.from({ length: pos.length / 3 }, (_, i) => pos.subarray(i * 3, i * 3 + 3));
    const inside = Uint8Array.from(points, point => !box || point.every((n, axis) => I.within(n,box.min[axis],box.max[axis])));
    const eligible = [];
    for (let face = 0; face < count; face++) {
      const i = face * 3;
      if ((!faces || faces.has(face)) && inside[tri[i]] && inside[tri[i + 1]] && inside[tri[i + 2]]) eligible.push(face);
    }
    const changes = [];


    function redirect(face, corner, to) {
      const i = face * 3, from = tri[i + corner], a = tri[i + (corner + 1) % 3], b = tri[i + (corner + 2) % 3];
      if (to === from || to === a || to === b) return;
      const pa = points[a], pb = points[b], prev = points[from], next = points[to];
      const displacement = I.displacement(vec(pa),vec(pb),vec(prev),vec(next),minDisplacement,maxDisplacement);
      if (displacement) return {face,corner,from,to,displacement};
    }

    let attemptedFaces;
    if (edits !== undefined) {
      const selected = new Set(eligible), touched = new Set();
      for (const edit of edits) {
        if (!record(edit) || Object.keys(edit).some(key => !['face', 'corner', 'vertex'].includes(key)) ||
            !selected.has(edit.face) || touched.has(edit.face) || !integer(edit.corner, 0, 2) ||
            !integer(edit.vertex, 0, points.length - 1) || !inside[edit.vertex] || donors && !donors.has(edit.vertex))
          throw new RangeError('Invalid mesh corner edit or multiple edits on a face');
        const change = redirect(edit.face, edit.corner, edit.vertex);
        if (!change) throw new RangeError('Corner edit exceeds displacement limits or degenerates the face');
        touched.add(edit.face);
        changes.push(change);
      }
      attemptedFaces = edits.length;
    } else {
      attemptedFaces = I.attempts(maxFaces,amount,eligible.length);
      if (attemptedFaces) {
        const near = donorGrid(points, donors, inside, maxDisplacement);
        const dice = K.grow.dice(P.data.hash('mesh-index-selection', seed));
        for (let i = 0; i < attemptedFaces; i++) {
          const pick = I.pick(i,eligible.length,dice());
          [eligible[i], eligible[pick]] = [eligible[pick], eligible[i]];
          const face = eligible[i], local = K.grow.dice(P.data.hash('mesh-index:' + face, seed));
          const start = I.pick(0,3,local());
          for (let n = 0; n < 3; n++) {
            const corner = (start + n) % 3;
            let change, matches = 0;
            for (const donor of near(tri[face * 3 + corner], local)) {
              const candidate = redirect(face, corner, donor);
              if (candidate && I.replaceCandidate(local(),++matches)) change = candidate;
            }
            if (change) {
              changes.push(change);
              break;
            }
          }
        }
      }
    }
    changes.sort((a, b) => a.face - b.face);
    let largestDisplacement = 0;
    for (const change of changes) {
      tri[change.face * 3 + change.corner] = change.to;
      largestDisplacement = I.upper(largestDisplacement,change.displacement);
    }
    return { value, changes, report: { eligibleFaces: eligible.length, attemptedFaces, changedFaces: changes.length,
      largestDisplacement } };
  }


  function light(kind, options = {}) {
    const { id = kind, ...settings } = options;
    if (typeof id !== 'string' || !id.trim()) throw new TypeError('Lights need a name');
    if (kind === 'sun') {
      const { direction = [-.6, .8, .4], ambient = .34, intensity = .87, shadows = true, ...rest } = settings;
      if (!vector(direction, 3) || length(direction) < 1e-8 || !range(ambient, 0, 4) ||
          !range(intensity, 0, 4) || typeof shadows !== 'boolean') throw new RangeError('Invalid directional light settings');
      return { kind, id, settings: { ...rest, direction: normalize(direction), ambient, intensity, shadows } };
    }
    if (!['point', 'rectangle', 'disk', 'line'].includes(kind)) throw new RangeError('Unknown graph light kind ' + kind);
    const defaults = kind === 'point' ? { shape: 'line', size: [.005, .005], sampleGrid: 1, visible: false } :
      { shape: kind, size: [1, .6] };
    const area = { ...defaults, at: [0, 2, 3], ...settings, id, shape: defaults.shape };
    AreaLights.prepare([area]);
    return { kind, id, settings: area };
  }

  function lightOptions(lights) {
    if (!Array.isArray(lights) || lights.length > 17) throw new RangeError('Invalid scene light list');
    let sun;
    const areaLights = [], ids = new Set();
    for (const row of lights) {
      if (!record(row) || typeof row.id !== 'string' || ids.has(row.id) || !record(row.settings))
        throw new TypeError('Scene lights need unique IDs and authored settings');
      ids.add(row.id);
      if (row.kind === 'sun') {
        if (sun) throw new RangeError('The scene accepts one directional sun');
        sun = light(row.kind, { ...row.settings, id: row.id }).settings;
      } else if (['point', 'rectangle', 'disk', 'line'].includes(row.kind)) {
        areaLights.push({ ...row.settings, id: row.id });
      } else throw new RangeError('Unknown graph light kind ' + row.kind);
    }
    AreaLights.prepare(areaLights);
    return { ...(sun && { liveSun: sun }), ...(areaLights.length && { areaLights }) };
  }

  function object(source, { id = 'object', material = id, color: tint, resolution = .075, cells = 52, thickness,
    emissive = false, facets = false } = {}) {
    if (typeof id !== 'string' || !id.trim() || typeof material !== 'string' || !material.trim() ||
        !range(resolution, .0001, 1e3) || !integer(cells, 8, 112) ||
        thickness !== undefined && !range(thickness, 0, 1000) || typeof emissive !== 'boolean')
      throw new RangeError('Invalid scene object resolution, thickness, cells or labels');
    if(facets!==false&&facets!==true&&!record(facets))throw new RangeError('Invalid faceted representation');
    const mesh = indexed(source);
    if (tint !== undefined) {
      mesh.vcol = null;
      mesh.tmat.fill(0);
      mesh.mats = [{ name: material, rgb: color(tint) }];
    }
    return { mesh, id, material, resolution, cells, ...(thickness !== undefined && { thickness }), emissive, ...(facets!==false&&{facets:facets===true?{}:facets}) };
  }


  function sdfExtent(source,override) {
    return bounds(override ?? source?.bounds ?? (source?.lo && {min:source.lo,max:source.hi}));
  }
  Object.assign(A,{mesh:indexed,box,tube,triangulate,measure,transform,merge,clip,scrambleIndices,
    light,lightOptions,object,sdfExtent});
  return {A,color,integer,range,vector,record,list};
}
