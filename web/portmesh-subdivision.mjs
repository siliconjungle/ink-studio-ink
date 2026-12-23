import {point as pack,xyz} from './geometry-values.mjs';

export const pair=(a,b)=>JSON.stringify(a<b?[a,b]:[b,a]);
export const record=(value,keys)=>value&&Object.getPrototypeOf(value)===Object.prototype&&Object.keys(value).every(key=>keys.includes(key));
export const crossesWinding=(a,b,corners)=>corners.get(a.from).vertex===corners.get(b.from).vertex;
export function context(topology,doc,stage){
  const index=rows=>new Map(rows.map(row=>[row.id,row]));
  const corners=index(doc.faces.flatMap(face=>face.corners)),vertices=index(doc.vertices);
  const edges=topology.inspect(doc).edges,byEnds=new Map(edges.map(edge=>[pair(...edge.vertices),edge]));
  const ids=new Set([...vertices.keys(),...corners.keys(),...edges.map(e=>e.id),...doc.faces.map(f=>f.id)]);
  let serial=0;
  function fresh(kind){
    let id;
    do {id='edge-edit/'+stage+'/'+kind+'/'+ ++serial;}while(ids.has(id));
    ids.add(id);
    return id;
  }
  return {doc,vertices,edges,corners,byEnds,fresh};
}

export function subdivision(I,topology){
  const cyclic=(rows,i)=>rows[(i+rows.length)%rows.length];
  const edgeOf=(g,a,b)=>g.byEnds.get(pair(a,b));
  const direction=v=>xyz(I.direction(pack(v)));
  const area=points=>xyz(I.polygon(points.map(pack),pack(points[0])));
  const clamp=n=>I.clamp(n);
  const unit=n=>Number.isFinite(n)&&I.unit(n);
  const neutral=[1,1,1,1],midpoint=[.5,.5,.5,1];
  const read = ({attributes} = {})=>{
    const tint=attributes?.tint;
    return Array.isArray(tint) && [3,4].includes(tint.length) && tint.every(unit) ? tint : undefined;
  };
  const coverage = (corner,tint)=>tint ? corner.attributes.tintCoverage ?? 1 : 0;
  function generic(corner) {
    if (!read(corner)) return corner.attributes;
    const {tint,tintCoverage,...attributes} = corner.attributes;
    return attributes;
  }
  function stream(row,mode){
    const tint=read(row),blank=mode==='midpoint'?midpoint:neutral;
    if(!tint)return blank;
    return [...xyz(I.tint(pack(tint),pack(blank),coverage(row,tint),1,false)),tint[3]??1];
  }
  function sample(rows,weights,mode='multiply') {
    const tints=rows.map(read), exact=weights.indexOf(1);
    if (exact>=0 && weights.every((weight,i)=>i===exact || weight===0)) {
      const tint=tints[exact], tintCoverage=rows[exact].attributes?.tintCoverage;
      return tint ? {tint,...(tintCoverage!==undefined && {tintCoverage})} : {};
    }
    const size=tints.reduce((n,tint,i)=>weights[i]>0 ? Math.max(n,tint?.length ?? 0) : n,0);
    if (!size) return {};
    if (mode==='replace' || mode==='alpha-blend') {
      const effective = tints.map((tint,i)=>I.coverageFactor(weights[i],coverage(rows[i],tint),mode==='alpha-blend' ? tint?.[3] ?? 1 : 1));
      const total = I.weightTotal(effective);
      if (total<=0) return {};
      const channel = k=>clamp(I.linear(effective.map((y,i)=>({x:tints[i]?.[k]??1,y})),total));
      const rgb = [0,1,2].map(channel);
      return mode==='alpha-blend' ? {tint:[...rgb,clamp(total)]} :
        {tint:size===4 ? [...rgb,channel(3)] : rgb,...(total<1-1e-12 && {tintCoverage:clamp(total)})};
    }
    const colors=rows.map(row=>stream(row,mode));
    const tint=Array.from({length:size},(_,k)=>clamp(I.linear(weights.map((y,i)=>({x:colors[i][k]??1,y})),1)));
    return {tint};
  }
  function requireWinding(g, edge) {
    if (edge.uses.length > 2 || edge.uses.length === 2 &&
        crossesWinding(...edge.uses, g.corners))
      throw new RangeError('Edge edit requires manifold, consistently wound edges at ' + edge.id);
  }

  function dot(samples,channel,total=1){
    return I.linear(samples.map(([item,y])=>({x:channel(item),y})),total);
  }
  function point(g,samples){
    const keys=new Set(samples.flatMap(([id])=>Object.keys(g.vertices.get(id).weights??{})));
    const weights=Object.fromEntries([...keys].sort().map(key=>[key,clamp(dot(samples,id=>{
      const row=g.vertices.get(id).weights;
      return row&&Object.hasOwn(row,key)?row[key]:0;
    }))]));
    const position=xyz(I.weightedPoint(samples.map(([id,weight])=>({p:pack(g.vertices.get(id).position),weight}))));
    return {vertex:{id:g.fresh('vertex'),position,...(keys.size&&{weights})}};
  }
  const cornerData=samples=>({samples,uv:[0,1].map(k=>clamp(dot(samples,c=>c.uv[k])))});
  function corners(g, vertices, data, conflicts) {
    const channels = new Map();
    for (const { samples } of data) for (const [corner, influence] of samples) {
      if (!influence) continue;
      for (const [key, value] of Object.entries(generic(corner) ?? {})) {
        if (!channels.has(key)) channels.set(key, new Set());
        channels.get(key).add(Array.isArray(value) ? value.length : 0);
      }
    }
    for (const [key, sizes] of channels) if (sizes.size > 1) {
      channels.delete(key);
      conflicts.add(key);
    }
    return data.map(({ uv, samples }, i) => {
      const attributes = Object.fromEntries([...channels].map(([key, sizes]) => {
        const weighted = samples.filter(([row, influence]) => influence && Object.hasOwn(generic(row) ?? {}, key));
        const sum=I.weightTotal(weighted.map(([,w])=>w));
        const value=axis=>I.channel(weighted.map(([row,y])=>({
          x:axis===undefined?row.attributes[key]:row.attributes[key][axis],y
        })),sum);
        const size = sizes.values().next().value;
        return [key, size ? Array.from({ length: size }, (_, axis) => value(axis)) : value()];
      }));
      const tint = sample(samples.map(([row])=>row),samples.map(([,weight])=>weight),g.doc.tintBlend);
      Object.assign(attributes,tint);
      return { id: g.fresh('corner'), vertex: vertices[i], uv, ...((channels.size || tint.tint) && { attributes }) };
    });
  }

  const one = id => new Map([[id, 1]]);
  const mean = rows => mix(rows.map(row => [row, 1 / rows.length]));
  const between = (a, b, t) => mix([[a, 1 - t], [b, t]]);

  // Keep sparse vertex names and insertion order in the adapter. Ink sums
  // each local stencil before any interpolation of coordinates or weights.
  function mix(rows){
    const slots=new Map(),terms=[];
    for(const [row,factor] of rows)if(factor)for(const [id,weight] of row){
      if(!slots.has(id))slots.set(id,slots.size);
      terms.push({slot:slots.get(id),weight,factor});
    }
    const values=I.stencil(slots.size,terms);
    return new Map([...slots].map(([id,i])=>[id,values[i]]));
  }

  function refine(doc, level, trace, stage) {
    const g = context(topology,doc,(stage ? stage + '.' : '') + 'subdivision-' + level);
    const atVertex = new Map(doc.vertices.map(row => [row.id, { faces: [], edges: [] }]));
    const lineage = trace && { faces: [], edges: [], corners: [] };
    const vertices = [], faces = [], edges = [], centers = new Map(), middle = new Map();
    function add(stencil, keep) {
      const { vertex } = point(g, [...stencil]);
      const row = keep === undefined ? vertex : { ...vertex, id: keep };
      vertices.push(row);
      return row.id;
    }
    for (const face of doc.faces) {
      const at = mean(face.corners.map(({ vertex }) => one(vertex)));
      centers.set(face.id, { at, id: add(at) });
      for (const { vertex } of face.corners) atVertex.get(vertex).faces.push(face.id);
    }
    for (const edge of g.edges) {
      requireWinding(g, edge);
      const [a, b] = edge.vertices;
      const midpoint = mean([one(a), one(b)]), sharp = edge.uses.length === 1 ? 1 : edge.crease ?? 0;
      const smooth = edge.uses.length === 2 ? mean([one(a), one(b), ...edge.uses.map(row => centers.get(row.face).at)]) : midpoint;
      const id = add(between(smooth, midpoint, sharp));
      middle.set(edge.id, id);
      for (const [vertex, other] of [[a, b], [b, a]]) {
        atVertex.get(vertex).edges.push({ midpoint, sharp, other });
        const child = g.fresh('edge');
        lineage?.edges.push({ from: edge.id, to: child });
        edges.push({ id: child, vertices: [vertex, id],
          ...(edge.smooth !== undefined && { smooth: edge.smooth }), ...(edge.crease !== undefined && { crease: edge.crease }),
          ...(edge.uvSeam && { uvSeam: true }), ...(edge.uvSeams && {uvSeams:edge.uvSeams}) });
      }
    }
    for (const [id, row] of atVertex) {
      const n = row.edges.length;
      if (!n) {
        vertices.push(g.vertices.get(id));
        continue;
      }
      const boundary = row.edges.filter(edge => edge.sharp > 0).sort((a, b) => b.sharp - a.sharp);
      const point = one(id), neighbors = mean(row.edges.map(edge => edge.midpoint));
      const face = mean(row.faces.map(id => centers.get(id).at));
      const coefficients=I.smoothMask(n);
      const smooth=n<3?point:mix([[face,coefficients.face],[neighbors,coefficients.neighbors],[point,coefficients.center]]);
      let mask = smooth;
      if (boundary.length >= 2) {
        const crease = mix([[point, .75], [one(boundary[0].other), .125], [one(boundary[1].other), .125]]);
        const split = boundary[1].sharp, corner = boundary[2]?.sharp ?? 0;
        const factors=I.sharpMask(split,corner);
        mask=mix([[smooth,factors.smooth],[crease,factors.crease],[point,factors.corner]]);
      }
      add(mask, id);
    }
    const conflicts = new Set();
    for (const face of doc.faces) {
      const { id } = centers.get(face.id), ring = face.corners, n = ring.length;
      const authored = ring.some(row => row.normal);
      const fallback = authored && direction(area(ring.map(c => g.vertices.get(c.vertex).position)));
      for (const [i, corner] of ring.entries()) {
        const next = cyclic(ring, i + 1), prior = cyclic(ring, i - 1);
        const a = middle.get(edgeOf(g, corner.vertex, next.vertex).id);
        const b = middle.get(edgeOf(g, prior.vertex, corner.vertex).id);
        const samples = [[[corner, 1]], [[corner, .5], [next, .5]], ring.map(row => [row, 1 / n]), [[prior, .5], [corner, .5]]];
        const rows = corners(g, [corner.vertex, a, id, b], samples.map(rows => cornerData(rows)), conflicts);
        if (authored) for (const [j, weights] of samples.entries()) {
          if (!weights.some(([c]) => c.normal)) continue;
          const normal = direction(xyz(I.weightedPoint(weights.map(([c,weight])=>({p:pack(c.normal??fallback),weight})))));
          if (normal.some(Boolean)) rows[j].normal = normal;
        }
        edges.push({ id: g.fresh('edge'), vertices: [a, id], smooth: true });
        const child = g.fresh('face');
        lineage?.faces.push({ from: face.id, to: child });
        lineage?.corners.push({ from: corner.id, to: rows[0].id });
        faces.push({ id: child, material: face.material, smoothingGroup:face.smoothingGroup, corners: rows });
      }
    }
    const next = topology.create({ ...doc, id: doc.id + '/subdivision-' + level, vertices, edges, faces });
    trace?.(next, lineage);
    return next;
  }

  function subdivide(source, options = {}) {
    if (!record(options, ['levels'])) throw new TypeError('Use mesh subdivision levels');
    return run(source, options.levels ?? 1);
  }

  function run(source, levels, trace, stage) {
    if (!Number.isSafeInteger(levels) || levels < 0 || levels > 3)
      throw new RangeError('Use zero to three subdivision levels');
    let doc = topology.create(source);
    for (let level = 1; level <= levels; level++) {
      if (doc.faces.reduce((count, face) => count + face.corners.length * 2, 0) > 250000)
        throw new RangeError('Subdivision exceeds the render triangle budget');
      doc = refine(doc, level, trace, stage);
    }
    return doc;
  }

  return {subdivide,run};
}
