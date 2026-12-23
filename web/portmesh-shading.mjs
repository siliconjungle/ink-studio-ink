import {point,xyz} from './geometry-values.mjs';

export function shading(I,topology,inspect,freeze,triangulate2D,read){
  const index=rows=>new Map(rows.map(row=>[row.id,row]));
  const area=points=>xyz(I.polygon(points.map(point),point(points[0])));
  const direction=value=>xyz(I.direction(point(value)));
  const triangleNormal=points=>direction(area(points));

  function edgeRule(edge, defaultSmooth, groups, vertices) {
    if (edge.uses.length !== 2) return edge.uses.length === 1 ? 'boundary' : 'non-manifold';
    const [a,b] = edge.uses;
    if (vertices.get(a.from) !== vertices.get(b.to)) return 'winding';
    const first = groups.get(a.face), second = groups.get(b.face);
    if (first === undefined && second === undefined)
      return (edge.smooth ?? defaultSmooth) ? 'smooth' : 'flat';
    if (first !== second) return 'group-boundary';
    if (edge.smooth === false) return 'hard-edge';
    if (edge.crease === 1) return 'crease';
    if (edge.uvSeam || edge.uvSeams) return 'uv-seam';
    return 'smooth-group';
  }

  const isSmooth = rule => rule === 'smooth' || rule === 'smooth-group';
  const faceGroups = doc => new Map(doc.faces.filter(face=>face.smoothingGroup !== undefined)
    .map(({id,smoothingGroup})=>[id,smoothingGroup]));

  function resolve(doc, edges, vertices) {
    const hasCustom = doc.faces.some(face => face.smoothingGroup !== undefined || face.corners.some(row => row.normal));
    const defaultSmooth = doc.shading?.smooth ?? false, mode = doc.shading?.weighting ?? 'angle';
    if (!hasCustom && !defaultSmooth && !edges.some(edge => edge.smooth)) return null;
    const cornerRows = new Map(), uses = new Map(), links = new Map(), result = new Map();
    const at = id => vertices.get(id).position.map(Math.fround);
    for (const face of doc.faces) {
      const points = face.corners.map(row => at(row.vertex)), vector = area(points);
      const normal = direction(vector);
      for (const [i, corner] of face.corners.entries()) {
        const n=points.length;
        const {cosine,reflex}=I.corner(point(points[(i+n-1)%n]),point(points[i]),point(points[(i+1)%n]),point(normal));
        // Match JS acos exactly: identical normals share a render vertex.
        const weighted=I.weighted(point(normal),point(vector),Math.acos(cosine),reflex,
          mode==='area'||mode==='area-angle',mode==='angle'||mode==='area-angle');
        cornerRows.set(corner.id,weighted);
        links.set(corner.id, []);
        if (corner.normal) result.set(corner.id, corner.normal);
        uses.set(corner.id, corner.vertex);
      }
    }
    const groups = faceGroups(doc);
    for (const edge of edges) {
      if (!isSmooth(edgeRule(edge,defaultSmooth,groups,uses))) continue;
      const [a, b] = edge.uses;
      for (const [one, two] of [[a.from, b.to], [a.to, b.from]]) {
        links.get(one).push(two);
        links.get(two).push(one);
      }
    }
    const visited = new Set();
    for (const [id, siblings] of links) {
      if (!siblings.length || visited.has(id)) continue;
      const fan = [id];
      visited.add(id);

      for (const item of fan) {
        for (const next of links.get(item)) if (!visited.has(next)) {
          visited.add(next);
          fan.push(next);
        }
      }
      const normal=xyz(I.combine(fan.map(id=>cornerRows.get(id))));
      if(!normal.some(Boolean))continue;
      for (const item of fan) if (!result.has(item)) result.set(item, normal);
    }
    return result.size ? result : null;
  }

  function groupEdges(doc,edges,groups) {
    if (!groups.size) return edges.map(({id,smooth,crease,uses})=>({id,smooth:smooth ?? doc.shading?.smooth ?? false,
      authoredSmooth:smooth ?? null,crease:crease ?? 0,boundary:uses.length===1}));
    const vertices = new Map(doc.faces.flatMap(face=>face.corners.map(({id,vertex})=>[id,vertex])));
    const defaultSmooth = doc.shading?.smooth ?? false;
    return edges.map(edge=>{
      const {id,smooth,crease,uses} = edge, rule = edgeRule(edge,defaultSmooth,groups,vertices);
      const faces = uses.map(use=>use.face);
      return {id,smooth:isSmooth(rule),authoredSmooth:smooth ?? null,crease:crease ?? 0,boundary:uses.length===1,rule,faces};
    });
  }

  function inspectShading(source) {
    const doc = topology.create(source), vertices = index(doc.vertices), edges = inspect(doc).edges;
    const normal = resolve(doc, edges, vertices), defaultSmooth = doc.shading?.smooth ?? false;
    const groups = faceGroups(doc), membership = new Map();
    for (const [face,group] of groups) {
      if (!membership.has(group)) membership.set(group,[]);
      membership.get(group).push(face);
    }
    return freeze({ format: 'ink-studio/mesh-shading-inspection', version: 1, revision: topology.revision(doc),
      settings: { smooth: defaultSmooth, weighting: doc.shading?.weighting ?? 'angle' },
      ...(groups.size && {groups:[...membership].map(([group,faces])=>({group,faces}))}),
      edges: groupEdges(doc,edges,groups),
      faces: doc.faces.map(face => {
        const geometric = direction(area(face.corners.map(row => vertices.get(row.vertex).position.map(Math.fround))));
        return { id: face.id, geometric, ...(groups.has(face.id) && {smoothingGroup:groups.get(face.id)}),
          corners: face.corners.map(({ id, normal: authored }) => ({
          id, shading: normal?.get(id) ?? geometric, authored: authored ?? null
        })) };
      }) });
  }

  // The document builder has already checked winding, simplicity and diagonals.
  function* trianglesOf(doc,vertices){
    for(const face of doc.faces){
      const ring=face.corners;
      if(ring.length===3){
        yield {face,local:[0,1,2]};
      }else if(face.diagonal){
        const start=ring.findIndex(c=>c.id===face.diagonal[0]);
        const [a,b,c,d]=[0,1,2,3].map(i=>(start+i)%4);
        yield {face,local:[a,b,c]};
        yield {face,local:[a,c,d]};
      }else{
        const points=ring.map(c=>point(vertices.get(c.vertex).position.map(Math.fround)));
        const projected=I.project(points,points[0]);
        const uv=projected.points.map(({x,y})=>[x,y]);
        for(const local of triangulate2D(uv,{retainBoundary:true}))
          yield {face,local:projected.reverse?local.reverse():local};
      }
    }
  }
  const neutral=[1,1,1,1],midpoint=[.5,.5,.5,1],clear=[0,0,0,0];
  function stream(attributes,mode,blank){
    const tint=read({attributes});
    if(!tint)return blank;
    const coverage=attributes.tintCoverage??1;
    const replace=mode!=='midpoint'&&mode!=='multiply';
    const alpha=mode==='alpha-blend'?(tint[3]??1):1;
    return [...xyz(I.tint(point(tint),point(blank),coverage,alpha,replace)),coverage*alpha];
  }
  function setsOf(corner){
    return Object.keys(corner.attributes??{}).filter(key=>/^uv\/[1-9]\d*$/.test(key)&&+key.slice(3)<=31).map(key=>+key.slice(3));
  }
  function triangulate(source){
    const doc=topology.create(source),vertices=index(doc.vertices);
    const directions=resolve(doc,inspect(doc).edges,vertices);
    const positions = [], uvs = [], normals = [], indices = [], materials = [], faceMaterials = [], triangleSources = [];
    const sets=new Set(doc.faces.flatMap(row=>setsOf(row.corners[0])));
    const uvSets=Object.fromEntries([...sets].sort((a,b)=>a-b).map(set=>[set,[]]));
    const renderVertices = new Map(), slots = new Map();
    let cornerTints;
    const mode = doc.tintBlend ?? 'multiply', channels = mode==='multiply' ? 3 : 4;
    const blank = mode==='multiply' ? neutral : mode==='midpoint' ? midpoint : clear;
    for (const { face, local } of trianglesOf(doc,vertices)) {
      if (!slots.has(face.material)) {
        slots.set(face.material, materials.length);
        materials.push(face.material);
      }
      faceMaterials.push(slots.get(face.material));
      const corners = local.map(i => face.corners[i]);
      const active = directions && corners.some(row => directions.has(row.id));
      const geometric = active && triangleNormal(corners.map(row => vertices.get(row.vertex).position));
      for (const { id, vertex, uv, attributes } of corners) {
        const normal = active && (directions.get(id) ?? geometric);
        const alternate=Object.keys(uvSets).map(set=>attributes?.['uv/'+set] ?? null);
        const key = JSON.stringify([vertex,...uv,...(normal || []),...alternate]);
        if (!renderVertices.has(key)) {
          renderVertices.set(key, positions.length / 3);
          positions.push(...vertices.get(vertex).position);
          uvs.push(...uv);
          Object.values(uvSets).forEach((rows,i)=>rows.push(...(alternate[i] ?? [0,0])));
          if (directions) normals.push(...(normal || [0, 0, 0]));
        }
        const color = stream(attributes,mode,blank);
        if (!cornerTints && blank.some((value,k)=>k<(mode==='midpoint' ? 3 : channels) && value!==color[k])) {
          cornerTints = new Array(indices.length*channels);
          for (let i=0;i<cornerTints.length;i++) cornerTints[i]=blank[i%channels];
        }
        if (cornerTints) {
          cornerTints.push(color[0],color[1],color[2]);
          if (channels===4) cornerTints.push(mode==='midpoint' ? 1 : color[3]);
        }
        indices.push(renderVertices.get(key));
      }
      triangleSources.push(Object.freeze({ face: face.id, corners: Object.freeze(corners.map(corner => corner.id)) }));
    }
    return { positions, uvs, ...(sets.size && {uvSets}), ...(doc.uvBindings && {uvBindings:doc.uvBindings}), ...(directions && { normals }), ...(cornerTints && {cornerTints}), ...(doc.tintBlend && {tintBlend:doc.tintBlend}), indices, materials, faceMaterials, triangleSources };
  }

  return {inspectShading,triangulate};
}
