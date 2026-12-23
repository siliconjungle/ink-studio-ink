import {point as pack,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function modelAPI(I,load,topology,PAL_HEX){
  const geometry=name=>(...args)=>load('KIT.procedural.geometry.'+name)(...args);
  const G=Object.fromEntries(['adaptiveSurface','surfaceNets','dualContour','implicitSurface','toKitMesh',
    'guideModelTopology','analyticModelPart','simplifyQEM','modelFur'].map(name=>[name,geometry(name)]));
  G.modelSkin={blend:geometry('modelSkin.blend'),interpolate:geometry('modelSkin.interpolate')};
  const unpack=v=>xyz(v).map(numberValue);
  const rgb=hex=>unpack(I.color(pack([hex>>16,(hex>>8)&255,hex&255])));
  const emptySurface = message => Object.assign(new Error(message ?? 'No zero surface in the model bounds'), { code: 'EMPTY_MODEL_SURFACE' });

  function fromSdf(field, { bounds, resolution = 0.08, maxCells = 500000, method = 'auto', ...options } = {}) {
    const fn = typeof field === 'function' ? field : field?.sd?.bind(field);
    const box = bounds ?? (field?.lo && field?.hi ? { min: field.lo, max: field.hi } : null);
    if (!fn || !box) throw new Error('Model export requires an SDF and sampling bounds');
    if (!['auto', 'adaptive', 'dualContour', 'surfaceNets', 'tetrahedra'].includes(method))
      throw new Error('Unknown model meshing method');
    const { min, max } = load('KIT.procedural.spatial.bounds')(box);
    if (!Number.isFinite(resolution) || resolution <= 0 || !Number.isSafeInteger(maxCells) || maxCells < 8)
      throw new Error('Model meshing needs a positive resolution and a sampling budget');
    const cfg=I.settings(min,max,resolution,maxCells,method==='adaptive');
    const counts=cfg.counts.map(numberValue);
    if(cfg.over)throw new Error('Model bounds need '+counts.join(' × ')+' cells at this resolution. Use larger --res or tighter bounds.');
    for(const {a,b,c,sides,rows,columns} of I.borders(min,max,counts)){
      const p=[];
      for(const side of sides)for(const row of rows)for(const col of columns){
        p[a]=side;p[b]=row;p[c]=col;
        const distance=fn(...p);
        if(!Number.isFinite(distance)||distance<=0)
          throw new Error('The SDF must be positive at the sampling bounds. Enlarge the bounds or use a finite sculpt.');
      }
    }
    if(method==='adaptive'){
      const {depth:maxDepth,minDepth,maxNodes,tolerance}=cfg;
      const dual=G.adaptiveSurface(fn,{min,max},{maxDepth,minDepth,maxNodes,tolerance,lipschitz:0});
      const failure = 'Adaptive field extraction did not produce a closed surface; use regular meshing for this field';
      if (!dual.triangles.length) throw emptySurface(failure);
      if (!I.manifold(dual.triangles,dual.points.length)) throw new Error(failure);
      return { points: dual.points, faces: dual.triangles, closed: true, ...options };
    }
    if (method !== 'tetrahedra') {
      const dual = G[method === 'auto' ? 'surfaceNets' : method](fn, { min, max }, { cell: resolution, maxCells });
      if (!dual.quads.length) throw emptySurface();
      if (method !== 'auto' || I.manifold(dual.quads,dual.points.length))
        return { points: dual.points, faces: dual.quads, closed: true, ...options };
    }
    const mesh = G.implicitSurface(p => fn(...p), { min, max }, { resolution, maxCells });
    if (!mesh.positions.length) throw emptySurface();
    const indexed = G.toKitMesh(mesh, () => [0.45, 0.45, 0.45]);
    const output = fromMesh(indexed, { closed: true, ...options });
    const welded=I.weld(output.points.map(pack),output.faces,pack(min),pack(max));
    output.points=welded.keep.map(i=>output.points[i]);
    output.faces=welded.faces;
    if(!I.manifold(output.faces,output.points.length))throw new Error('Sculpt extraction left an open seam. Adjust the sampling resolution.');
    return output;
  }

  function triangulate(mesh){
    if(mesh.faces.some(f=>f.length!==3&&f.length!==4))throw new Error('Runtime topology needs indexed triangles or quads');
    const triangles=I.tessellate(mesh.points.map(pack),mesh.faces);
    const gather=rows=>rows&&triangles.map(t=>t.local.map(j=>rows[t.source][j]));
    return {faces:triangles.map(t=>t.ids),uvs:gather(mesh.uvs),cornerNormals:gather(mesh.cornerNormals),
      chartGroups:mesh.chartGroups&&triangles.map(t=>mesh.chartGroups[t.source])};
  }

  function bakeMaterial(palette, material, p, n) {
    const [x, y, z] = p;
    const ramp = material?.rf?.(x, y, z) || material?.r;
    const t = material?.em ? (material.v ?? 1) : I.shade(material?.mod?.(x,y,z)||0);
    const sampled = material?.tex?.(x, y, z, n[1], t, n[0], n[2], null);
    const index = Number.isInteger(sampled) ? sampled : ramp?.[I.ramp(ramp.length,t)];
    const color = rgb(palette[index] ?? 0xa8a8a8);
    const authored = typeof material?.model === 'function' ? material.model(p, n) : material?.model;
    const sample = {
      name: material?.exportName,
      color,
      roughness: 0.8,
      metallic: 0,
      emission: material?.em ? color : [0, 0, 0],
      normal: n,
      ...authored,
      ...(material?.opacityAt&&{opacity:I.opacity(material.opacityAt(x,y,z),authored?.opacity??material.a??1)})
    };
    const row=material?.paintFinishSample;
    if(row?.[0]&1)sample.color=unpack(I.grade(pack(sample.color),pack(row.slice(1,4)),row[4]||0));
    if(row?.[0]&2)sample.roughness=I.roughness(sample.roughness,row[5],row[6]);
    if(row?.[0]&8)sample.emission=unpack(I.emission(pack(sample.emission),pack(row.slice(10,13))));
    return sample;
  }

  function cageSource(sculpt, { palette } = {}) {
    const { field, maskNames = [], palette: authored } = sculpt.modelSource();
    const colors = palette ?? authored?.map(row=>I.palette(pack(row))) ?? PAL_HEX;
    if (!field) throw new RangeError('A cage needs an unbaked signed sculpt surface');
    function surface(point, normal) {
      const { material } = field.surfaceAt(...point);
      return bakeMaterial(colors, sculpt.materialAt(material, point, normal), point, normal);
    }
    return { sdf:field.sdf, partAt(point) {
      const { tag, owner, target } = field.surfaceAt(...point, true);
      return tag ?? target?.part ?? owner;
    }, sampleSurface:surface, maskNames };
  }

  function fromSculpt(sculpt, { palette = PAL_HEX, bounds, resolution = 0.08, targetTriangles = 16000,
      guides = [], topology, simplifyTopology = false, fur = {}, ...options } = {}) {
    const { field, parts, paintLayers = [], noise,maskNames=[],paintedOpacity } = sculpt.modelSource();
    if (!(targetTriangles === Infinity || Number.isInteger(targetTriangles) && targetTriangles >= 4))
      throw new Error('Target triangles must be an integer of at least four');
    if (!Array.isArray(guides) || guides.some(g => !Array.isArray(g.center) || g.center.length !== 3 ||
      !g.center.every(Number.isFinite) || !Number.isFinite(g.radius) || g.radius <= 0 ||
      (g.axis && (!Array.isArray(g.axis) || g.axis.length !== 3 || !g.axis.every(Number.isFinite) || I.length3(pack(g.axis)) <= 1e-6))))
      throw new Error('Topology guides need a center and positive radius');
    const sample = (material, p, n) => bakeMaterial(palette, sculpt.materialAt(material, p, n), p, n);
    const attachments = parts.map(part => G.analyticModelPart(part, sample));
    for (const layer of paintLayers) {
      const spec=I.layer(resolution,layer.resolution,pack(layer.bounds.min),pack(layer.bounds.max));
      const detail=spec.resolution,bounds={min:unpack(spec.lo),max:unpack(spec.hi)};
      try {
        const { attachments: nested, ...mesh } = fromSculpt(layer.sculpt, { ...options, palette, targetTriangles,
          name: layer.name, bounds, resolution: detail, fur: false });
        attachments.push(mesh, ...nested);
      } catch (error) {
        if (!layer.clipped || error.code !== 'EMPTY_MODEL_SURFACE') throw error;
      }
    }
    if (!field) {
      const [root, ...rest] = attachments;
      return { ...root, attachments: rest };
    }
    const raw = topology || fromSdf(field.sdf, { bounds: bounds ?? field.modelBounds(resolution * 2), resolution, ...options });
    const projected = triangulate(raw);
    let faces = projected.faces, points = raw.points;
    let protectedSeams = raw.protectedSeams;
    const sourceTriangles = faces.length;
    let locked = [];
    if (!topology && guides.length) ({ points, faces, locked } = G.guideModelTopology({ points, faces }, guides));
    if ((!topology || simplifyTopology) && faces.length > targetTriangles) {
      const probes=I.probes(points.map(pack),faces);
      const groups = faces.map((face,i) => ({ owner: field.surfaceAt(...unpack(probes[i].center)).tag || '',
        ...(projected.chartGroups?.[i] !== undefined && {surface:projected.chartGroups[i]}) }));
      const result = G.simplifyQEM({ points, triangles: faces, uvs:projected.uvs, protectedSeams },
        { target: targetTriangles, groups, locked,
        ...I.simplifySettings(resolution) });
      points = result.points;
      faces = result.triangles;
      projected.uvs = result.uvs;
      if (projected.cornerNormals) projected.cornerNormals = result.sourceFaces.map(i=>projected.cornerNormals[i]);
      if (projected.chartGroups) projected.chartGroups = result.sourceFaces.map(i=>projected.chartGroups[i]);
      protectedSeams = result.protectedSeams;
    }
    const mesh = { ...raw, ...projected, points, faces, sourceTriangles, ...(protectedSeams && {protectedSeams}),
      name: options.name || raw.name };
    const color = i => rgb(palette[i] ?? 0x504644);
    if (fur !== false) attachments.push(...G.modelFur(mesh, field, noise, color, fur));
    const tagAt = p => field.surfaceAt(...p).tag;
    const partTags = mesh.points.map(tagAt);
    const materials = [], shades = new Map();
    const faceMaterials=I.probes(points.map(pack),faces).map(({center,normal})=>{
      const p=unpack(center),n=unpack(normal);
      const value = sample(field.surfaceAt(...p).material, p, n);
      const key = JSON.stringify([value.name, value.color, value.roughness, value.metallic, value.emission, value.masks,value.opacity]);
      if (!shades.has(key)) {
        shades.set(key, materials.length);
        const { normal, ...material } = value;
        materials.push(material);
      }
      return shades.get(key);
    });
    function sampleSurface(point,fallback){
      const value=field.surfaceAt(...point);
      const samples=I.gradient(pack(point),resolution).map(p=>field.sdf(...unpack(p)));
      const snap=I.snap(pack(point),pack(fallback),resolution,value.distance,pack(samples));
      const p=snap.valid?unpack(snap.point):point;
      return sample((snap.valid?field.surfaceAt(...p):value).material||value.material,p,snap.valid?unpack(snap.normal):fallback);
    }
    // An explicit topology can carry its own seams through the high-to-low bake.
    return { ...mesh, bakeUVs: !!mesh.uvs, materials, faceMaterials, partTags, tagAt, sampleSurface, attachments,
      ...(maskNames.length&&{maskNames}),...(paintedOpacity&&{paintedOpacity}) };
  }

  function mapModelMeshes(mesh, transform) {
    const {attachments=[]}=mesh;
    const keys=Reflect.ownKeys(Object(mesh)).filter(k=>Object.prototype.propertyIsEnumerable.call(mesh,k));
    const {baseFields}=I.baseOrder(keys.map(k=>k==='attachments'));
    const base=Object.fromEntries(baseFields.map(i=>[keys[i],mesh[keys[i]]]));
    const root=transform(base);
    if(!Array.isArray(attachments)||attachments.map!==Array.prototype.map)
      return [root,...attachments.map(transform)];
    const out=[root];
    for(const i of I.attachedOrder(attachments.length))
      out.push(i in attachments?transform(attachments[i],i,attachments):undefined);
    return out;
  }

  function fromMesh(mesh, options = {}) {
    const group=values=>I.triples(values.length).map(ids=>ids.map(i=>values[i]));
    const points=group(mesh.pos),faces=group(mesh.tri),colors=mesh.vcol?group(mesh.vcol):[];
    return {
      points,
      faces,
      ...(colors.length ? { colors } : {}),
      faceMaterials: Array.from(mesh.tmat),
      materials: mesh.mats.map(({ name, rgb, texture }) => ({ name, color: rgb, texture })),
      ...(mesh.uvs ? { uvs: mesh.uvs } : {}),
      ...(mesh.cornerNormals ? { cornerNormals: mesh.cornerNormals } : {}),
      ...options
    };
  }

  function fromTopology(source, { name, materials, ...settings } = {}) {
    const doc=topology.create(source);
    const derived = topology.triangulate(doc), slots = new Map(derived.materials.map((id, i) => [id, i]));
    const ids = new Map(doc.vertices.map((row, i) => [row.id, i]));
    const corners = new Map(doc.faces.flatMap(row => row.corners.map(corner => [corner.id, corner])));
    const byFace = new Map(doc.faces.map(row => [row.id, row]));
    const authored = new Map((materials ?? []).map(row => [row.id, row]));
    const points = doc.vertices.map(row => row.position);
    const faces = derived.triangleSources.map(row => row.corners.map(id => ids.get(corners.get(id).vertex)));
    const uvs = derived.triangleSources.map(row => row.corners.map(id => corners.get(id).uv));
    const sets=Object.keys(derived.uvSets??{});
    const uvSets=derived.uvSets&&Object.fromEntries(sets.map(set=>[set,derived.triangleSources.map(row=>
      row.corners.map(id=>corners.get(id).attributes?.['uv/'+set]))]));
    const edges=topology.inspect(doc).edges.map(e=>({vertices:e.vertices.map(id=>ids.get(id)),
      materials:e.uses.map(u=>slots.get(byFace.get(u.face).material)),seams:[!!e.uvSeam,...sets.map(set=>!!e.uvSeams?.[set])]}));
    const [uvCuts,...extra]=I.cuts(edges,1+sets.length);
    const uvCutsBySet=uvSets&&Object.fromEntries(sets.map((set,i)=>[set,extra[i]]));
    if(!faces.length)throw new RangeError('Topology export needs at least one face');
    const ns=derived.normals;
    const cornerNormals=ns&&I.normals(points.map(pack),faces,I.triples(ns.length).map(row=>pack(row.map(i=>ns[i]))),
      derived.indices).map(face=>face.map(unpack));
    return { ...settings, name: name ?? doc.id, points, faces, uvs, uvCuts, ...(uvSets && {uvSets,uvCutsBySet}),
      ...(doc.uvBindings && {uvBindings:doc.uvBindings}), bakeUVs: true,
      vertexIds: doc.vertices.map(row => row.id), faceIds: derived.triangleSources.map(row => row.face),
      faceMaterials: derived.triangleSources.map(row => slots.get(byFace.get(row.face).material)),
      materials: derived.materials.map(id => ({ name: id, ...authored.get(id) })),
      ...(cornerNormals && { cornerNormals }) };
  }

  function sampleClips(clips, sample) {
    return clips.map(({ name, duration, fps = 30, pose }) => {
      if (
        !Number.isFinite(duration) ||
        duration <= 0 ||
        !Number.isInteger(fps) ||
        fps < 1 ||
        fps > 240 ||
        duration * fps > 7200 ||
        typeof pose !== 'function'
      )
        throw new Error('Each model clip needs a duration, sample rate and pose function');
      const frames=I.times(duration,fps).map(({time,dt})=>({time,matrices:sample(pose,time,dt)}));
      return { name, frames };
    });
  }

  /* Use the same cell influences and deformation matrices as the rendered puppet. */
  function fromPuppet(mesh, puppet, { clips = [], tags = {}, defaultPart } = {}) {
    if (!mesh.partTags || mesh.partTags.length !== mesh.points.length)
      throw new Error('Puppet mesh export needs a tagged sculpt');
    const anchor = new Map(),
      cells = new Map(),
      joints = [];
    for (const name of puppet.order) {
      const part = puppet.parts[name];
      if (!part.ids.length || !part.skin.n) throw new Error('No splats were bound for puppet part ' + name);
      const parent = part.parent === null ? null : anchor.get(part.parent);
      const pivot = part.pivot,
        axis = part.axis;
      const tails=I.tails([pivot,...part.skin.cells].map(pack),pack(axis),part.height,part.skin.n).map(unpack);
      anchor.set(name, joints.length);
      joints.push({ name, parent, head: pivot, tail: tails[0] });
      cells.set(
        name,
        part.skin.cells.map((point, index) => {
          const id = joints.length;
          joints.push({
            name: name + '.deform.' + (index + 1),
            parent: anchor.get(name),
            head: point,
            tail: tails[index+1]
          });
          return id;
        })
      );
    }
    const weightsFor = part => (part.skinPoints || part.points).map((point, i) => {
      const tag = part.partTags[i],
        name = (Object.hasOwn(tags, tag) ? tags[tag] : tag) ?? defaultPart;
      if (!anchor.has(name)) throw new Error('Tag ' + String(tag) + ' does not map to a puppet part');
      const [a, b, w] = puppet.parts[name].skin.weightsAt(point),
        ids = cells.get(name);
      return I.puppetWeight(a,w>0?b:0,w).map(({id,weight})=>[ids[id],weight]);
    });
    const animations = sampleClips(clips, (pose, time, dt) => {
      puppet.time = time;
      puppet.clear();
      pose(time, dt, puppet);
      puppet.flush();
      return puppet.order.flatMap(name => {
        const part = puppet.parts[name];
        return [
          [...part.A, ...part.t],
          ...I.boneSlices(part.first,part.skin.cells.length).map(k=>{
            return Array.from(puppet.bones.slice(k, k + 12));
          })
        ];
      });
    });
    const baseWeights = weightsFor(mesh);
    return { meshes: mapModelMeshes(mesh, part => ({
      ...part, weights: part.skinAnchors ? part.skinAnchors.map(anchor => G.modelSkin.interpolate(baseWeights, anchor)) :
        part.points === mesh.points ? baseWeights : weightsFor(part)
    })), joints, animations };
  }

  function fromCreature(mesh, creature, { clips = [], parents = {}, bones = {}, weightZones = [], seamPasses = 7, defaultPart } = {}) {
    if (!Array.isArray(weightZones) || weightZones.some(z => !z || typeof z.a !== 'string' || typeof z.b !== 'string' ||
      !Array.isArray(z.center) || z.center.length !== 3 || !z.center.every(Number.isFinite) ||
      !Array.isArray(z.axis) || z.axis.length !== 3 || !z.axis.every(Number.isFinite) || I.length3(pack(z.axis)) <= 1e-6 ||
      !Number.isFinite(z.radius) || z.radius <= 0)) throw new Error('Invalid creature weight zone');
    const used = new Map();
    function weightsFor(part) {
      if (!part.partTags || part.partTags.length !== part.points.length)
        throw new Error('Creature meshes need a part tag per vertex');
      return (part.skinPoints || part.points).map((p, i) => {
        const tag = part.partTags[i] ?? defaultPart;
        if (!tag) throw new Error('Assign a creature part to every deforming surface');
        let influences = creature.modelWeights(tag, p);
        if (part.rigidPart) return influences;
        for (const zone of weightZones) {
          const { center, radius, a, b, axis } = zone;
          if(tag!==a&&tag!==b)continue;
          const z=I.zone(pack(p),pack(center),pack(axis),radius);
          if(!z.active)continue;
          const left=creature.modelWeights(a,p),right=creature.modelWeights(b,p);
          const values=rows=>rows.map(row=>row[1]);
          const blended=I.blend(z,values(influences),values(left),values(right));
          influences=[...influences,...left,...right].map(([name],i)=>[name,blended[i]]);
        }
        return influences;
      });
    }
    const base = G.modelSkin.blend(mesh, weightsFor(mesh), weightZones, seamPasses);
    const attached = mapModelMeshes(mesh, part => {
      const namedWeights = part.skinAnchors ? part.skinAnchors.map(anchor => G.modelSkin.interpolate(base, anchor)) :
        part.points === mesh.points ? base : weightsFor(part);
      for(const row of namedWeights)for(const [name,w] of row)if(w>0&&!used.has(name))used.set(name,used.size);
      return {...part,namedWeights};
    });
    const ps=attached.flatMap(part=>part.namedWeights.map((_,i)=>pack(part.skinPoints?.[i]||part.points[i])));
    const influences=attached.flatMap(part=>part.namedWeights.map(row=>row.map(([name,weight])=>({id:used.get(name)??0,weight}))));
    const heads=I.heads(ps,influences,used.size).map(unpack);
    const takes = sampleClips(clips.map(clip => ({ ...clip, pose: clip.pose || ((t, dt) => creature.modelFrame(t, dt)) })), (pose, time, dt) => {
      return pose(time, dt, creature);
    });
    const labels = [], jointIndices = new Map(), visited = new Set();
    const parentOf = name => Object.hasOwn(parents, name) ? parents[name] : creature.modelJoint(name).parent ?? null;
    function add(name) {
      if (jointIndices.has(name)) return;
      if (visited.has(name)) throw new Error('Creature joint parent cycle at ' + name);
      visited.add(name);
      const parent = parentOf(name);
      if (parent !== null) add(parent);
      jointIndices.set(name, labels.length);
      labels.push(name);
    }
    for (const name of used.keys()) add(name);
    const joints = labels.map(name => {
      const parent = parentOf(name), entry = used.get(name);
      const bind = { ...creature.modelJoint(name), ...(bones[name] || {}) };
      const head = bind.head || (entry!==undefined?heads[entry]:null);
      if (!head) throw new Error('Missing rest position for creature joint ' + name);
      const tail = bind.tail || unpack(I.tail(pack(head)));
      return { name, head, tail, parent: parent === null ? null : jointIndices.get(parent) };
    });
    const identity = [1,0,0,0,1,0,0,0,1,0,0,0];
    const animations = takes.map(clip => ({ ...clip, frames: clip.frames.map(frame => ({
      time: frame.time, matrices: labels.map(name => {
        if (!frame.matrices) throw new Error('Creature clip needs a named matrix sample');
        const matrix = frame.matrices[name];
      if (!matrix && used.has(name)) throw new Error('Missing pose for ' + name);
      return matrix || identity;
      })
    })) }));
    const meshes = attached.map(({ namedWeights, ...part }) => ({
      ...part, weights: namedWeights.map(weights => weights.filter(([, w]) => w > 0).map(([name, w]) => [jointIndices.get(name), w]))
    }));
    return { meshes, joints, animations };
  }

  return {mapModelMeshes,fromSdf,fromSculpt,cageSource,fromMesh,fromTopology,fromPuppet,fromCreature,sampleClips};
}
