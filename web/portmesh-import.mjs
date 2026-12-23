import {record,pair as edgeKey} from './portmesh-subdivision.mjs';
import {point} from './geometry-values.mjs';

// Preserve opaque attribute signatures and original source IDs while Ink
// decides ordering, welds, face rejection, orientation and unused vertices.
export function importedRepair(I,topology,freeze){
  function intern(){
    const slots=new Map();
    return value=>{
      if(!slots.has(value))slots.set(value,slots.size);
      return slots.get(value);
    };
  }
  const list = value => Array.isArray(value) || ArrayBuffer.isView(value) && Number.isSafeInteger(value.length);
  const finite = values => Array.from(values).every(Number.isFinite);
  const vertex = i => 'v/' + i, face = i => 'f/' + i;
  const cap = 40000;

  function featureIds(value = {}, vertices, faces) {
    if (!record(value, ['vertices', 'edges', 'faces'])) throw new TypeError('Use protected mesh vertices, edges or faces');
    const vertexId = id => Number.isSafeInteger(id) ? vertex(id) : id;
    const faceId = id => Number.isSafeInteger(id) ? face(id) : id;
    const { vertices: held = [], edges = [], faces: painted = [] } = value;
    if (![held, edges, painted].every(rows => Array.isArray(rows) && rows.length <= cap) ||
        !held.every(id => vertices.has(vertexId(id))) || !painted.every(id => faces.has(faceId(id))) ||
        !edges.every(pair => Array.isArray(pair) && pair.length === 2 && vertexId(pair[0]) !== vertexId(pair[1]) &&
          pair.every(id => vertices.has(vertexId(id)))))
      throw new RangeError('Protected mesh features must refer to source elements');
    return { vertices: new Set([...held, ...edges.flat()].map(vertexId)), faces: new Set(painted.map(faceId)),
      edges: new Set(edges.map(pair => edgeKey(...pair.map(vertexId)))) };
  }

  function orient(faces,issues){
    const edges=new Map();
    for(const [i,face] of faces.entries())for(const [j,corner] of face.corners.entries()){
      const next=face.corners[(j+1)%3].vertex,key=edgeKey(corner.vertex,next);
      if(!edges.has(key))edges.set(key,{faces:[],directions:[],vertices:[]});
      const edge=edges.get(key);
      edge.faces.push(i);
      edge.directions.push(corner.vertex<next);
    }
    const keys=[...edges.keys()],rows=[...edges.values()];
    const plan=I.orientFaces(faces.length,rows);
    for(const i of plan.nonManifold)issues.push({kind:'non-manifold-edge',vertices:JSON.parse(keys[i]),
      faces:rows[i].faces.map(j=>faces[j].id)});
    for(const i of plan.conflicts)issues.push({kind:'non-orientable-component',vertices:JSON.parse(keys[i])});
    return plan.flipped.map(i=>faces[i].id);
  }

  function clean(source, options = {}) {
    if (!record(options, ['weld', 'protected']) || options.weld !== undefined && typeof options.weld !== 'boolean')
      throw new TypeError('Use imported mesh repair settings');
    const { id, positions, indices, materials = ['default'], faceMaterials, skin, weights, vertexColors,
      cornerUVs, cornerNormals, uvSets, uvBindings, cornerAttributes } = source ?? {};
    if (!list(positions) || !positions.length || positions.length % 3 || positions.length / 3 > cap * 3 ||
        !list(indices) || !indices.length || indices.length % 3 || indices.length / 3 > cap ||
        !Array.isArray(materials) || !materials.length || new Set(materials).size !== materials.length ||
        !materials.every(name => typeof name === 'string' && name.trim()))
      throw new RangeError('Imported repair needs indexed XYZ and 1–40000 triangles with distinct material names');
    const count = positions.length / 3, total = indices.length / 3;
    const sized = (value, length) => value === undefined || list(value) && value.length === length;
    if (!sized(faceMaterials, total) || !sized(weights, count) || !sized(vertexColors, count * 3) ||
        vertexColors !== undefined && !finite(vertexColors) ||
        ![cornerUVs, cornerNormals, cornerAttributes, ...Object.values(uvSets ?? {})].every(rows => sized(rows, total)))
      throw new RangeError('Imported mesh attributes must match their vertex or triangle domain');
    const held = featureIds(options.protected,
      new Set(Array.from({ length: count }, (_, i) => vertex(i))),
      new Set(Array.from({ length: total }, (_, i) => face(i))));
    const issues = [], invalidVertices = [], welds = [], removedFaces = [];
    const keyOf=intern(),aliases=new Array(count),vertices=[];
    const xyz=Array.from({length:count},(_,i)=>Array.from(positions.slice(i*3,i*3+3)));
    const raster=xyz.map(p=>p.map(Math.fround)),valid=raster.map(finite);
    const keys=xyz.map((p,i)=>{
      if(!valid[i])return 0;
      const row=weights?.[i];
      const channels=row&&Object.entries(row).sort(([a],[b])=>a<b?-1:a>b?1:0);
      return keyOf(JSON.stringify([p,channels]));
    });
    const locked=xyz.map((_,i)=>held.vertices.has(vertex(i)));
    for(const {index:i,kept} of I.weldPlan(keys,locked,valid,options.weld!==false)){
      const name=vertex(i);
      aliases[i]=kept;
      if(kept===count){
        invalidVertices.push(name);
        if(locked[i])issues.push({kind:'protected-vertex-invalid',vertex:name});
      }else if(kept!==i)welds.push({removed:name,kept:vertex(kept),distance:0,weights:'identical'});
      else vertices.push(i);
    }
    const triangles=[],usedFaces=[],shapeKey=intern(),signatureKey=intern();
    function remove(name, kind, other) {
      const row = { face: name, kind, ...(other && { kept: other }) };
      removedFaces.push(row);
      if (held.faces.has(name)) issues.push({ ...row, reason: 'protected-face' });
    }
    const input=Array.from({length:total},(_,i)=>{
      const slot=faceMaterials?.[i]??0;
      return {indices:Array.from(indices.slice(i*3,i*3+3),id=>Number.isSafeInteger(id)&&id>=0&&id<count?id:count),
        validMaterial:Number.isSafeInteger(slot)&&typeof materials[slot]==='string'};
    });
    const decisions=I.importFaces(input,aliases,raster.map((p,i)=>point(valid[i]?p:[0,0,0])));
    const order=I.priority(input.map((_,i)=>held.faces.has(face(i))));
    const candidates=order.map(i=>{
      if(decisions[i].error)return null;
      const name=face(i),ids=input[i].indices,points=decisions[i].ids.map(vertex);
      const material=materials[faceMaterials?.[i]??0];
      const corners = points.map((point, k) => {
        const uv = cornerUVs?.[i]?.[k], normal = cornerNormals?.[i]?.[k];
        const attributes = { ...cornerAttributes?.[i]?.[k] };
        if (vertexColors) attributes.pigmentRgb = Array.from(vertexColors.slice(ids[k] * 3, ids[k] * 3 + 3));
        for (const [set, rows] of Object.entries(uvSets ?? {}))
          if (Number(set) > 0 && rows[i]?.[k]) attributes['uv/' + set] = rows[i][k];
        return { id: 'c/' + (i * 3 + k), vertex: point, ...(uv && { uv }), ...(normal && { normal }),
          ...(Object.keys(attributes).length && { attributes }) };
      });
      return {id:name,material,corners};
    });
    const signatures=candidates.filter(Boolean).map(row=>{
      const data=row.corners.map(({id,...rest})=>rest).sort((a,b)=>a.vertex<b.vertex?-1:a.vertex>b.vertex?1:0);
      return {shape:shapeKey(JSON.stringify(data.map(c=>c.vertex))),signature:signatureKey(JSON.stringify([row.material,data]))};
    });
    const validRows=candidates.filter(Boolean);
    const duplicates=I.duplicateFaces(signatures);
    const reasons=['','invalid-index-or-vertex','collapsed-triangle','zero-area-triangle','invalid-material-slot'];
    let cursor=0;
    for(const [index,i] of order.entries()){
      const row=candidates[index];
      if(!row){remove(face(i),reasons[decisions[i].error]);continue;}
      const {first,action}=duplicates[cursor++];
      if(action===1){remove(row.id,'duplicate-triangle',validRows[first].id);continue;}
      if(action===2)issues.push({kind:'coincident-triangle-attribute-conflict',faces:[validRows[first].id,row.id]});
      triangles.push(row);
      usedFaces.push(decisions[i].ids);
    }
    const flipped=orient(triangles,issues),reversed=new Set(flipped);
    const unused=new Set(I.unusedVertices(vertices,locked,usedFaces)),unusedVertices=[...unused].map(vertex);
    const before=triangles.length?topology.create({id,skin,uvBindings,
      vertices:vertices.filter(i=>!unused.has(i)).map(i=>({id:vertex(i),position:xyz[i],
        ...(weights?.[i]!==undefined&&{weights:weights[i]})})),
      faces: triangles.map(row => reversed.has(row.id) ? { ...row, corners: row.corners.slice().reverse() } : row)
    }) : null;
    if (!before) issues.push({ kind: 'no-usable-triangles' });
    else {
      const boundaries = new Set(before.edges.map(row => edgeKey(...row.vertices)));
      for (const key of held.edges) if (!boundaries.has(key)) issues.push({ kind: 'protected-edge-missing', vertices: JSON.parse(key) });
    }
    const report = { inputVertices: count, inputTriangles: total, invalidVertices, unusedVertices,
      welds, removedFaces, flipped, issues, repairedRevision: before && topology.revision(before) };
    return freeze({ document: before, report });
  }

  return {clean,featureIds};
}
