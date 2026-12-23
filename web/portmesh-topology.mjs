import {shading} from './portmesh-shading.mjs';

export function topology(I,T,freeze,MeshUV,triangulate2D){
  const list=value=>Array.isArray(value)||ArrayBuffer.isView(value)&&!(value instanceof DataView);
  const unit=n=>Number.isFinite(n)&&I.unit(n);
  const meshCornerTint={
    modes:['multiply','replace','alpha-blend','midpoint'],
    read({attributes}){
      const tint=attributes?.tint;
      if(Array.isArray(tint)&&[3,4].includes(tint.length)&&tint.every(unit))return tint;
    },
    matches:(tint,color,t)=>tint!==undefined&&color.every((x,i)=>I.matches(x,tint[i]??1,+t))
  };
  // Rebuild directed corner uses without reaching into Studio's document WeakMap.
  // Numeric vertex slots keep arbitrary Unicode IDs outside the Ink value ABI.
  const cache=new WeakMap();
  function inspect(source){
    const doc=T.create(source);
    if(!cache.has(doc)){
      const slots=new Map(doc.vertices.map((row,i)=>[row.id,i]));
      const key=(a,b)=>a<b?a+'/'+b:b+'/'+a;
      const edges=doc.edges.map(edge=>({...edge,uses:[]}));
      const lookup=new Map(edges.map(edge=>[key(...edge.vertices.map(id=>slots.get(id))),edge]));
      let triangles=0;
      for(const {id:face,corners} of doc.faces){
        triangles+=I.triangles(corners.length);
        const ids=corners.map(c=>slots.get(c.vertex));
        const sides=I.ring(ids,ids.at(-1));
        corners.forEach(({id:from},i)=>{
          const j=(i+1)%corners.length,{a,b}=sides[j];
          lookup.get(key(a,b)).uses.push(Object.freeze({face,from,to:corners[j].id}));
        });
      }
      cache.set(doc,{edges,triangles});
    }
    const {edges,triangles}=cache.get(doc);
    return {id:doc.id,vertices:doc.vertices.length,faces:doc.faces.length,triangles,
      edges:edges.map(({uses,...edge})=>({...edge,uses:uses.slice()}))};
  }

  function fromIndexed({ id, positions, indices, uvs, normals, materials = ['default'], faceMaterials, weights, skin } = {}) {
    const length=value=>value===undefined?-1:list(value)?value.length:NaN;
    if (!list(positions)||!list(indices)||!I.indexed(positions.length,indices.length,
        length(normals),length(uvs),weights===undefined?-1:Array.isArray(weights)?weights.length:NaN,length(faceMaterials)) ||
        !Array.isArray(materials) || !materials.length || !Array.from(materials).every(name) ||
        new Set(materials).size !== materials.length ||
        !Array.from(indices).every(i => Number.isSafeInteger(i) && I.index(i,positions.length/3)))
      throw new RangeError('Use indexed triangle positions, indices, optional UVs and face material slots');
    const vertices = Array.from({ length: positions.length / 3 }, (_, i) =>
      ({ id: 'v/' + i, position: positions.slice(i * 3, i * 3 + 3), weights:weights?.[i] }));
    const faces = Array.from({ length: indices.length / 3 }, (_, i) => {
      const slot = faceMaterials === undefined ? 0 : faceMaterials[i];
      if (!Number.isSafeInteger(slot) || !materials[slot]) throw new RangeError('Missing material slot for triangle ' + i);
      return { id: 'f/' + i, material: materials[slot], corners: [0, 1, 2].map(j => {
        const offset = i * 3 + j, vertex = indices[offset];
        return { id: 'c/' + offset, vertex: vertices[vertex].id, uv: uvs?.slice(vertex * 2, vertex * 2 + 2),
          normal: normals?.slice(vertex * 3, vertex * 3 + 3) };
      }) };
    });
    return T.create({ id, vertices, faces, skin });
  }

  const object = value=>value && Object.getPrototypeOf(value)===Object.prototype;
  const fields = (value,keys)=>object(value) && Object.keys(value).every(key=>keys.includes(key));
  const name = value=>typeof value==='string' && !!value.trim();
  const format = 'ink-studio/mesh-tint-edit';

  function pigment(value) {
    if (typeof value==='string' && /^#[a-f\d]{6}$/i.test(value))
      return [1,3,5].map(i=>I.byte(parseInt(value.slice(i,i+2),16)));
    if (Array.isArray(value) && value.length===3 && Array.from(value).every(unit))
      return value.slice();
    throw new RangeError('Mesh tint needs normalized RGB or a six-digit hex color');
  }

  function target(doc,request) {
    const {corner,face,vertex,selection} = request;
    if ([corner,face,vertex,selection].filter(value=>value!==undefined).length!==1 ||
        [corner,face,vertex].some(id=>id!==undefined && !name(id)))
      throw new TypeError('Choose one corner, face, vertex, or component selection');
    if (corner!==undefined) return {domain:'corners',ids:T.uv.select(doc,{domain:'corners',ids:[corner]}).ids};
    if (face!==undefined) return T.select(doc,{domain:'faces',ids:[face]});
    if (vertex!==undefined) return T.select(doc,{domain:'vertices',ids:[vertex]});
    if (!object(selection)) throw new TypeError('Use a saved mesh or UV selection, or component IDs');
    if (selection.format==='ink-studio/uv-selection' || selection.format===undefined && selection.domain==='corners') {
      if (selection.format===undefined && !fields(selection,['domain','ids']))
        throw new TypeError('Choose a corner selection by ID');
      const selected = T.uv.select(doc,{domain:selection.domain,...(selection.format===undefined ?
        {ids:selection.ids} : {from:selection})});
      return {domain:'corners',ids:selected.corners};
    }
    if (selection.format===undefined && (!fields(selection,['domain','ids']) || !Array.isArray(selection.ids)))
      throw new TypeError('Choose face, vertex, or edge IDs');
    const selected = T.select(doc,selection.format===undefined ? selection : {from:selection});
    if (selected.domain==='edges') return {domain:'corners',ids:T.uv.select(doc,{domain:'edges',topology:selected}).corners};
    return selected;
  }

  function planTint(source,request) {
    const doc = T.create(source), {tool,mode,opacity} = request ?? {};
    const revision = T.revision(doc), beforeMode = doc.tintBlend ?? 'multiply';
    const header = {format,version:1,mesh:doc.id,tool,beforeRevision:revision};
    if (tool==='blend') {
      if (!fields(request,['tool','mode']) || !meshCornerTint.modes.includes(mode))
        throw new TypeError('Use blend with multiply, replace, alpha-blend, or midpoint mode');
      const patch = mode===beforeMode ? {} : {tintBlend:mode};
      const document = mode===beforeMode ? doc : T.edit(doc,patch);
      return {patch,document,report:freeze({...header,beforeMode,mode,afterRevision:T.revision(document),changedCorners:0})};
    }
    if (!fields(request,['tool','color','corner','vertex','face','selection','opacity']) ||
        !['paint','eyedropper','erase'].includes(tool) || tool!=='paint' && (request.color!==undefined || opacity!==undefined) ||
        opacity!==undefined && (!unit(opacity)))
      throw new TypeError('Choose a tint paint, eyedropper, or erase request. Paint accepts opacity in [0, 1]');
    const color = tool==='paint' ? pigment(request.color) : undefined;
    const {domain,ids} = target(doc,request), selected = new Set(ids);
    const samples = [], changes = [], faces = [];
    for (const face of doc.faces) {
      let dirty = false;
      const corners = face.corners.map(corner=>{
        const id = domain==='faces' ? face.id : domain==='vertices' ? corner.vertex : corner.id;
        if (!selected.has(id)) return corner;
        const {attributes,...rest} = corner, before = meshCornerTint.read(corner) ?? null;
        const hit = {face:face.id,corner:corner.id,vertex:corner.vertex};
        if (tool==='eyedropper') {
          samples.push({...hit,tint:before,color:(before ?? (beforeMode==='midpoint' ? [.5,.5,.5] : [1,1,1])).slice(0,3),
            ...(attributes?.tintCoverage!==undefined && {coverage:attributes.tintCoverage})});
          return corner;
        }
        if (tool==='paint' && attributes?.tint!==undefined && before===null)
          throw new RangeError('Corner '+corner.id+' uses tint as a generic attribute');
        const alpha = opacity ?? before?.[3];
        const after = tool==='erase' ? null : alpha===undefined ? color : [...color,alpha];
        const beforeCoverage = attributes?.tintCoverage;
        if (JSON.stringify(before)===JSON.stringify(after) && beforeCoverage===undefined) return corner;
        changes.push({...hit,before,after,...(beforeCoverage!==undefined && {beforeCoverage})});
        dirty=true;
        const {tint,tintCoverage,...other} = attributes ?? {};
        if (after) other.tint=after;
        return {...rest,...(Object.keys(other).length && {attributes:other})};
      });
      if (dirty) faces.push({...face,corners});
    }
    const patch = faces.length ? {faces} : {};
    const document = faces.length ? T.edit(doc,patch) : doc;
    const report = {...header,domain,ids,...(doc.tintBlend && {mode:doc.tintBlend}),
      afterRevision:T.revision(document),
      ...(tool==='eyedropper' ? {samples,coveredCorners:samples.length} : {changes,changedCorners:changes.length})};
    return {patch,document,report:freeze(report)};
  }

  function tintRemapSettings(request) {
    if (!fields(request,['from','to','tolerance']) || request.from===undefined &&
        (request.to!==undefined || request.tolerance!==undefined))
      throw new TypeError('Use a source tint, optional replacement RGB and tolerance, or an empty inspection request');
    const {tolerance=0} = request;
    if (!unit(tolerance))
      throw new RangeError('Tint remap tolerance must be in [0, 1]');
    return {...(request.from!==undefined && {from:pigment(request.from),tolerance}),
      ...(request.to!==undefined && {to:pigment(request.to)})};
  }

  function remapTint(source,{from,to,tolerance}) {
    const doc=T.create(source), faces=[], matches=[];
    let matchedCorners=0, changedCorners=0;
    for (const face of doc.faces) {
      const hits=[];
      let changed=0;
      const corners=face.corners.map(corner=>{
        const before=meshCornerTint.read(corner);
        if (!meshCornerTint.matches(before,from,tolerance)) return corner;
        const different=to!==undefined && to.some((value,k)=>value!==before[k]);
        const after=different ? [...to,...before.slice(3)] : before;
        hits.push({id:corner.id,vertex:corner.vertex,before,...(to!==undefined && {after})});
        if (!different) return corner;
        changed++;
        return {...corner,attributes:{...corner.attributes,tint:after}};
      });
      if (!hits.length) continue;
      matchedCorners+=hits.length;
      changedCorners+=changed;
      matches.push({face:face.id,material:face.material,corners:hits,changedCorners:changed});
      if (changed) faces.push({...face,corners});
    }
    const document=faces.length ? T.edit(doc,{faces}) : doc;
    return {document,faces:matches,matchedCorners,changedCorners,
      beforeRevision:T.revision(doc),afterRevision:T.revision(document)};
  }

  const tuple=(row,length,check)=>Array.isArray(row)&&row.length===length&&Array.from(row).every(check);
  const order=values=>[...new Set(values)].sort();
  function fromTriangles(source, { id, joinCoincident = false } = {}) {
    const { points, triangles, uvs, uvSets, uvBindings, groupsByFace, tints, cutSeams = [], uvCuts } = source ?? {};
    if (typeof id !== 'string' || !id.trim() || typeof joinCoincident !== 'boolean')
      throw new TypeError('UV import needs a mesh ID and an optional coincident vertex policy');
    MeshUV.validate(points, triangles, uvs, true);
    if (!uvs?.length || uvs.some(row => !row || row.some(uv => !uv.every(unit))))
      throw new RangeError('UV import needs a normalized UV pair for every triangle corner');
    if (groupsByFace !== undefined && (!Array.isArray(groupsByFace) || groupsByFace.length !== triangles.length))
      throw new TypeError('UV face groups must match the imported triangles');
    if (tints !== undefined && (!Array.isArray(tints) || tints.length !== triangles.length ||
        Array.from(tints).some(row => row !== null && !(Array.isArray(row) && row.length === 3 &&
          Array.from(row).every(color => tuple(color, row[0]?.length, unit) && [3, 4].includes(color.length))))))
      throw new RangeError('Imported vertex tints need one normalized RGB or RGBA value per tinted triangle corner');
    const vertices = [], aliases = new Map();
    const ids = points.map((position, i) => {
      const key = joinCoincident ? position.join('/') : i;
      if (!aliases.has(key)) {
        const id = 'v/' + i;
        aliases.set(key, id);
        vertices.push({ id, position });
      }
      return aliases.get(key);
    });
    const faces = triangles.map((row, i) => ({ id: 'f/' + i, material: groupsByFace?.[i]?.material ?? 'default',
      corners: row.map((vertex, j) => ({ id: 'c/' + i + '/' + j, vertex: ids[vertex], uv: uvs[i][j],
        ...((uvSets || tints?.[i]) && { attributes: {
          ...(uvSets && Object.fromEntries(Object.entries(uvSets).filter(([set,rows])=>Number(set)>0&&rows[i])
            .map(([set,rows])=>['uv/'+set,rows[i][j]]))),
          ...(tints?.[i] && { tint: tints[i][j] })
        } }) })) }));
    const cuts = new Map();
    for (const [set, pairs] of [[0, cutSeams], ...Object.entries(uvCuts ?? {})]) {
      if (!I.index(+set,32) || !Array.isArray(pairs)) throw new TypeError('Imported UV cuts need triangle edge pairs');
      for (const pair of pairs) {
        if (!tuple(pair, 2, i => Number.isSafeInteger(i) && I.index(i,ids.length)) || ids[pair[0]] === ids[pair[1]])
          throw new RangeError('Imported UV seams need distinct physical endpoints');
        const vertices = order(pair.map(i => ids[i])), key = 'edge/' + JSON.stringify(vertices);
        const edge = cuts.get(key) ?? { id: key, vertices };
        if (+set === 0) edge.uvSeam = true;
        else edge.uvSeams = { ...edge.uvSeams, [set]: true };
        cuts.set(key, edge);
      }
    }
    return T.create({ id, vertices, faces, uvBindings, edges: [...cuts.values()] });
  }

  return {...shading(I,T,inspect,freeze,triangulate2D,meshCornerTint.read),'uv.fromTriangles':fromTriangles,inspect,fromIndexed,planTint,tintRemapSettings,remapTint};
}
