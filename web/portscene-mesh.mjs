import {clipMesh} from './portscene-clip.mjs';
import {schema,make,record,list,shell} from './portscene-schema.mjs';
import {point as vec,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function scene(I,{AreaLights,load}) {
  const types=schema(I);
  const A={};
  const length=p=>Math.hypot(p[0],p[1],p[2]);
  const integer = (n, lo, hi) => Number.isSafeInteger(n) && I.within(n, lo, hi);
  const range = (n, lo, hi) => Number.isFinite(n) && I.within(n, lo, hi);
  const coordinate = n => range(n, -1e6, 1e6);
  const vector = (value, n) => Array.isArray(value) && value.length === n && Array.from(value).every(coordinate);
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
    const { points, faces } = types.topology(source);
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
    const mesh = make(points.flat(), faces.flatMap(face => Array.from(face)), vcol, tmat,
      materials.map(({ name, rgb }) => ({ name, rgb: color(rgb) })));
    if (uvs) mesh.uvs = Float32Array.from(uvs);
    if (normals) mesh.normals = Float32Array.from(normals);
    return mesh;
  }

  function box({ center = [0, 0, 0], half = [.5, .5, .5], color: tint = '#b7bccb' } = {}) {
    if (!vector(center, 3) || !vector(half, 3) || half.some(n => n <= 0)) throw new RangeError('Box needs a center and positive half sizes');
    return shell(I,I.boxShell(vec(center),vec(half)),()=>color(tint));
  }

  function tube(start, end, { radius = .2, sides = 12, color: tint = '#b7bccb' } = {}) {
    if (!vector(start, 3) || !vector(end, 3) || length(xyz(I.delta(vec(start), vec(end)))) < 1e-7 || !range(radius, 1e-6, 1e4) || !integer(sides, 3, 32))
      throw new RangeError('Tube needs distinct endpoints, a positive radius and 3 to 32 sides');
    return shell(I,I.tubeShell(vec(start),vec(end),radius,sides),()=>color(tint));
  }

  function triangulate(rings, { z = 0, color: tint = '#b7bccb' } = {}) {
    if (!range(z, -1e6, 1e6)) throw new RangeError('Invalid triangulation Z coordinate');
    const { points, triangles } = load('KIT.procedural.geometry.triangulatePolygon')(rings);
    return indexed({ points: points.map(p => [...p, z]), faces: triangles, mats: [{ name: 'surface', rgb: color(tint) }] });
  }

  function measure(source) {
    const { points, faces } = types.topology(source);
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
    const mesh = indexed(source), pose = types.local(options), det = numberValue(I.determinant(pose.axes));
    if (!Number.isFinite(det) || !det) throw new RangeError('Mesh transform must be invertible');
    // Aligned batches keep large typed buffers out of the record ABI.
    for(const data of [mesh.pos,mesh.normals,mesh.tri]){
      if(!data)continue;
      for(let i=0;i<data.length;i+=3072){
        const batch=data.subarray(i,i+3072),count=batch.length/3;
        if(data===mesh.tri)batch.set(I.meshFaces(batch,count,det));
        else {
          const values=I.meshTriples(pose,batch,count,data===mesh.normals);
          if(!values.every(coordinate))throw new RangeError('Mesh transform exceeds the coordinate budget');
          batch.set(values);
        }
      }
    }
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
    const result = make(pos, tri, hasVertexColor ? colors : null, tmat, mats);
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
    if (cap && mesh.mats.length === 65535) throw new RangeError('Convex cap exceeds the material budget');
    return clipMesh(I,mesh,planes,cap,()=>color(capColor));
  }

  function selection(value, count, name) {
    if (value === undefined) return {all:true,ids:[]};
    if (!list(value) || value.length > count)
      throw new RangeError('Invalid mesh scramble ' + name);
    const ids = Array.from(value);
    if (!ids.every(id => integer(id, 0, count - 1))) throw new RangeError('Invalid mesh scramble ' + name);
    if (new Set(ids).size !== value.length) throw new RangeError('Duplicate mesh scramble ' + name);
    return {all:false,ids};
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
    const box = options.bounds === undefined ? {min:[-1e6,-1e6,-1e6],max:[1e6,1e6,1e6]} : bounds(options.bounds);
    const points=Array.from({length:pos.length/3},(_,i)=>vec(pos.subarray(i*3,i*3+3)));
    const requests=Array.from(edits??[],edit=>{
      if(!record(edit)||Object.keys(edit).some(key=>!['face','corner','vertex'].includes(key))||
          !integer(edit.face,0,count-1)||!integer(edit.corner,0,2)||!integer(edit.vertex,0,points.length-1))
        return {valid:false,face:0,corner:0,vertex:0};
      return {valid:true,face:edit.face,corner:edit.corner,vertex:edit.vertex};
    });
    const {indices,changes,error,...report}=I.scramble({points,tri,lo:minDisplacement,hi:maxDisplacement},
      faces,donors,vec(box.min),vec(box.max),edits!==undefined,requests,maxFaces,amount,seed>>>0);
    if(error===1)throw new RangeError('Invalid mesh corner edit or multiple edits on a face');
    if(error===2)throw new RangeError('Corner edit exceeds displacement limits or degenerates the face');
    // Integer indices in the Ink ABI erase the sign of an authored zero.
    if(requests.length){
      const authored=new Map(requests.map(row=>[row.face,row]));
      for(const row of changes){
        const input=authored.get(row.face);
        row.face=input.face;
        row.corner=input.corner;
        row.to=input.vertex;
      }
    }
    if(!requests.length&&edits===undefined&&report.attemptedFaces===0&&
        (Object.is(amount,-0)||Object.is(maxFaces,-0)))report.attemptedFaces=-0;
    tri.set(indices);
    return {value,changes,report};
  }

  function light(kind, options = {}) {
    const { id = kind, ...settings } = options;
    if (typeof id !== 'string' || !id.trim()) throw new TypeError('Lights need a name');
    if (kind === 'sun') {
      const { direction = [-.6, .8, .4], ambient = .34, intensity = .87, shadows = true, ...rest } = settings;
      if (!vector(direction, 3) || length(direction) < 1e-8 || !range(ambient, 0, 4) ||
          !range(intensity, 0, 4) || typeof shadows !== 'boolean') throw new RangeError('Invalid directional light settings');
      return { kind, id, settings: { ...rest, direction: xyz(I.sunDirection(vec(direction))), ambient, intensity, shadows } };
    }
    if (!['point', 'rectangle', 'disk', 'line'].includes(kind)) throw new RangeError('Unknown graph light kind ' + kind);
    const {shape,size,point}=I.lightDefaults(kind);
    const defaults={shape,size,...(point&&{sampleGrid:1,visible:false})};
    const area={...defaults,at:[0,2,3],...settings,id,shape};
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
  return {A,color,integer,range,vector,record,list,types};
}
