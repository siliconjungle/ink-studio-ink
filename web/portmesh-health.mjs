import {point,xyz} from './geometry-values.mjs';
import {record,pair} from './portmesh-subdivision.mjs';

export function healthAPI(I,docs,topology,kernel){
  // Retained documents are immutable. Edits get a new document identity.
  // Keep one packed incidence table and at most one unscoped pair scan per document.
  const states=new WeakMap();
  function prepare(doc){
    const edges=docs.inspect(doc).edges;
    const index=rows=>new Map(rows.map(({id},i)=>[id,i]));
    // Preserve Studio's UTF-16 order for arbitrary authored names.
    const sorted=doc.vertices.slice().sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
    const vs=index(sorted),fs=index(doc.faces);
    const corners=new Map(doc.faces.flatMap(f=>f.corners.map(c=>[c.id,c.vertex])));
    const edgeIds=new Map(edges.map((e,i)=>[pair(...e.vertices),i+1]));
    const checks=edges.map(e=>({vertices:e.vertices.map(id=>vs.get(id)),faces:e.uses.map(u=>fs.get(u.face)),
      directions:e.uses.map(u=>corners.get(u.from)===e.vertices[0])}));
    const rings=doc.faces.map(f=>f.corners.map((c,i)=>edgeIds.get(pair(c.vertex,f.corners[(i+1)%f.corners.length].vertex))));
    const triangles=[],sources=[];
    for(const {face,local} of docs.trianglesOf(doc)){
      const ring=local.map(i=>face.corners[i]);
      triangles.push({face:fs.get(face.id),corners:local,ids:ring.map(c=>vs.get(c.vertex))});
      sources.push({face:face.id,corners:ring.map(c=>c.id)});
    }
    const state={edges,sorted,rings,positions:sorted.map(v=>point(v.position)),triangles,checks,sources,
      revision:topology.revision(doc)};
    states.set(doc,state);
    return state;
  }
  return function health(source,options={}){
    if(!record(options,['selection','duplicateDistance','sliverQuality','intersectionTolerance','maxPairs','limit']))
      throw new TypeError('Use mesh health settings');
    const {selection,duplicateDistance=1e-6,sliverQuality=.02,intersectionTolerance=1e-8,maxPairs=250000,limit=512}=options;
    if(!Number.isFinite(duplicateDistance)||duplicateDistance<0||!Number.isFinite(intersectionTolerance)||
       intersectionTolerance<=0||!Number.isFinite(sliverQuality)||!I.unit(sliverQuality)||
       !Number.isSafeInteger(maxPairs)||maxPairs<1||maxPairs>2000000||
       !Number.isSafeInteger(limit)||limit<1||limit>20000)
      throw new RangeError('Use bounded mesh health distances, sliver quality, and work limits');

    const doc=docs.read(source),state=states.get(doc)??prepare(doc);
    const scoped=domain=>selection===undefined?null:new Set(topology.select(doc,{from:selection,convert:domain}).ids);
    const vertices=scoped('vertices'),faces=scoped('faces'),domain=selection?.domain;
    const selected=domain==='edges'?scoped('edges'):domain==='faces'?faces:vertices;
    const {edges,sorted,rings,positions,triangles,checks,sources,revision}=state;
    const mask=(rows,scope)=>scope?rows.map(row=>scope.has(row.id)):[];
    const cfg={duplicates:duplicateDistance,intersections:intersectionTolerance,slivers:sliverQuality,cap:maxPairs,limit};
    const prior=selection===undefined&&state.scan;
    let analysis;
    if(prior&&prior.cfg.duplicates===duplicateDistance&&prior.cfg.intersections===intersectionTolerance&&
       prior.cfg.cap===maxPairs&&prior.cfg.limit>=limit){
      analysis=prior.analysis;
    }else{
      const mesh={rings,triangles,positions,vertices:mask(sorted,vertices),faces:mask(doc.faces,faces)};
      analysis=kernel().analyze(mesh,checks,['vertices','edges','faces',undefined].indexOf(domain),
        domain==='vertices'?mesh.vertices:mask(doc[domain],selected),cfg);
      if(selection===undefined)state.scan={analysis,cfg};
    }
    const result=kernel().classify(analysis,cfg);
    const edge=({a})=>{
      const e=edges[a];
      return {edge:e.id,vertices:e.vertices,faces:e.uses.map(u=>u.face).sort()};
    };
    const findings={nonManifold:result.nonManifold.hits.map(edge),
      duplicates:result.duplicates.hits.map(({a,b,distance})=>({vertices:[sorted[a].id,sorted[b].id],distance})),
      winding:result.winding.hits.map(edge),
      slivers:result.slivers.hits.map(({a,distance})=>({face:sources[a].face,triangle:sources[a].corners,quality:distance})),
      selfIntersections:result.contacts.hits.map(({a,b,kind,p})=>({kind:kind===1?'coplanar':'crossing',
        faces:[sources[a].face,sources[b].face],triangles:[sources[a].corners,sources[b].corners],point:xyz(p)}))};
    const groups={...result,selfIntersections:result.contacts};
    const counts=Object.fromEntries(Object.keys(findings).map(k=>[k,groups[k].total]));
    const work={duplicatePairs:result.duplicates.checked,trianglePairs:result.contacts.checked,
      duplicatesComplete:result.duplicates.complete,intersectionsComplete:result.contacts.complete};
    return freeze({format:'ink-studio/mesh-health',version:1,mesh:doc.id,revision,
      scope:selection===undefined?null:topology.select(doc,{from:selection}),findings,counts,work,
      complete:result.complete,truncated:Object.keys(counts).filter(k=>groups[k].truncated)});
  };
}

export function freeze(value){
  if(value&&typeof value==='object'&&!Object.isFrozen(value)){
    for(const child of Object.values(value))freeze(child);
    Object.freeze(value);
  }
  return value;
}

export function overlapAPI(docs,topology,kernel){
  return function reviewOverlaps(source,settings={}){
    if(!record(settings,['selection','tolerance','maxPairs','limit']))
      throw new TypeError('Use overlap review settings with selection, tolerance, maxPairs or limit');
    const {selection,tolerance=1e-8,maxPairs=250000,limit=512}=settings;
    if(!Number.isFinite(tolerance)||tolerance<0||
        ![maxPairs,limit].every(v=>Number.isSafeInteger(v)&&v>=1))
      throw new RangeError('Overlap review needs nonnegative mesh tolerance and positive integer pair and report limits');
    const doc=docs.read(source);
    const scope=selection===undefined?null:topology.select(doc,{from:selection,convert:'faces'});
    const included=scope&&new Set(scope.ids);
    const rows=doc.faces.filter(f=>!included||included.has(f.id)).sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
    const vertices=new Map(doc.vertices.map(v=>[v.id,point(v.position)]));
    const triangles=new Map(rows.map(f=>[f.id,[]]));
    for(const {face,local} of docs.trianglesOf(doc))triangles.get(face.id)?.push(local);
    const result=kernel().review(rows.map(f=>({points:f.corners.map(c=>vertices.get(c.vertex)),
      triangles:triangles.get(f.id)})),tolerance,maxPairs,limit);
    const summary=i=>({id:rows[i].id,material:rows[i].material});
    const groups=result.groups.map(({id,matches})=>({survivor:summary(id),
      duplicates:matches.map(i=>({...summary(i),distance:result.distance[i]}))}));
    return freeze({format:'ink-studio/mesh-overlap-review',version:1,mesh:doc.id,
      revision:topology.revision(doc),tolerance,scope,groups,
      selection:topology.select(doc,{domain:'faces',ids:result.ids.map(i=>rows[i].id)}),
      counts:{faces:rows.length,groups:result.count,duplicates:result.duplicates},
      comparisons:result.checked,complete:result.complete,truncated:result.truncated});
  };
}
