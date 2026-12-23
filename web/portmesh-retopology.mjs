import {projections,vector as xyz,id,finite} from './portmesh-projection.mjs';
import {point,xyz as unpack,bounds} from './geometry-values.mjs';
import {pair,record} from './portmesh-subdivision.mjs';

export function retopology(I,P,api,docs,spatial,freeze,field){
  const S=projections(I,api,docs,spatial,field,P);
  const sides=['bottom','right','top','left'];
  const key=(i,j)=>i+'/'+j;
  const coord=({i,j})=>[i,j];
  function samples(raw,length) {
    if (!record(raw,['points','sampling']) || !Array.isArray(raw.points) || raw.points.length<2 || raw.points.length>129 ||
        !Array.from(raw.points).every(xyz) || !['arc','knots'].includes(raw.sampling ?? 'arc'))
      throw new TypeError('A retopology guide needs 2–129 XYZ points and arc or knots sampling');
    const result=I.guide(raw.points.map(point),length,raw.sampling==='knots');
    if(!result.length)throw new RangeError('Consecutive guide points must be distinct');
    if(result.length!==length)throw new RangeError('Knots sampling needs one authored point per grid position');
    return result.map(unpack);
  }

  function prepare(doc,request,options) {
    const {size:[w,h],rails={},rims={},guides=[],pins=[]}=request;
    if (!record(rails,sides) || !record(rims,sides) || !Array.isArray(guides) || guides.length>20 ||
        !Array.isArray(pins) || pins.length>512 || new Set(guides.map(row=>row?.id)).size!==guides.length)
      throw new TypeError('Use named retopology rails and rims, distinct flow guides and bounded pins');
    if (['bottom','top'].some(side=>rails[side]===undefined && rims[side]===undefined))
      throw new RangeError('Supply a bottom and top guide or rim');
    const issues=[], nodes=new Map(), guideRows=new Set([0,h]), guideColumns=new Set([0,w]), paths=[];
    const incidence={edges:docs.inspect(doc).edges,vertices:new Map(doc.vertices.map(v=>[v.id,v])),
      corners:new Map(doc.faces.flatMap(f=>f.corners.map(c=>[c.id,c])))};
    const byPair=new Map(incidence.edges.map(edge=>[pair(...edge.vertices),edge]));
    const rimEdges=new Set(), rimVertices=new Map(), rimUses=[];
    let flip;
    function place(at,position,{source,pin,vertex,synthetic=false}={}) {
      const index=key(...at), prior=nodes.get(index);
      if (!prior) {
        nodes.set(index,{at,position,paths:source ? [source] : [],kinds:pin ? [pin] : [],vertex,synthetic});
        return;
      }
      if (source) prior.paths.push(source);
      if (pin) prior.kinds.push(pin);
      const fixed=!!prior.vertex||prior.kinds.length>Number(Boolean(pin));
      const result=I.place(point(prior.position),point(position),fixed,!!pin,prior.synthetic,synthetic,
        !!(vertex&&prior.vertex&&prior.vertex!==vertex),options.tolerance,options.guideTolerance);
      if(result.conflict)issues.push({kind:'guide-conflict',at,sources:prior.paths.slice(),distance:result.distance});
      prior.position=unpack(result.p);
      prior.vertex ??= vertex;
      prior.synthetic &&= synthetic;
    }
    for (const side of sides) {
      const trace=P.side(sides.indexOf(side),w,h).map(coord),length=trace.length;
      const rim=rims[side], rail=rails[side];
      if (rim!==undefined) {
        if (rail!==undefined || !Array.isArray(rim) || rim.length!==length || new Set(rim).size!==length ||
            Array.from(rim).some(id=>!incidence.vertices.has(id)))
          throw new RangeError('A rim needs distinct existing vertices, one per grid position on '+side);
        for (const [i,vertex] of rim.entries()) {
          const prior=rimVertices.get(vertex), at=trace[i];
          if (prior!==undefined && prior!==key(...at)) throw new RangeError('Rim vertices cannot stitch multiple grid positions');
          rimVertices.set(vertex,key(...at));
          place(at,incidence.vertices.get(vertex).position,{source:side,pin:'rim',vertex});
        }
        for (let i=0;i<rim.length-1;i++) {
          const a=rim[i],b=rim[i+1], edge=byPair.get(pair(a,b));
          if (edge?.uses.length!==1 || rimEdges.has(edge.id))
            throw new RangeError('A stitched rim must follow distinct open boundary edges');
          rimEdges.add(edge.id);
          const forward=side==='bottom' || side==='right', existing=incidence.corners.get(edge.uses[0].from).vertex;
          const reverse=existing===(forward ? a : b);
          if (flip!==undefined && flip!==reverse) issues.push({kind:'inconsistent-rim-winding',side,edge:edge.id});
          flip ??= reverse;
          rimUses.push({side,edge:edge.id,vertices:[a,b]});
        }
      } else if (rail!==undefined) {
        samples(rail,length).forEach((p,i)=>place(trace[i],p,{source:side}));
      } else continue;
      paths.push({id:side,kind:rim ? 'rim' : 'rail',grid:trace});
    }
    for (const raw of guides) {
      if (!record(raw,['id','axis','index','kind','points','sampling']) || !id(raw.id) || sides.includes(raw.id) ||
          !['row','column'].includes(raw.axis) || !['flow','joint','seam','silhouette'].includes(raw.kind) ||
          !Number.isSafeInteger(raw.index) || raw.index<0 || raw.index>(raw.axis==='row' ? h : w))
        throw new TypeError('A guide needs an ID, row or column index, kind and XYZ path');
      const {id:guideId,axis,index,kind,...curve}=raw, row=axis==='row' ? guideRows : guideColumns;
      const trace=P.path(axis==='row',index,w,h).map(coord), pin=['seam','silhouette'].includes(kind) ? kind : undefined;
      row.add(index);
      samples(curve,trace.length).forEach((p,i)=>place(trace[i],p,{source:guideId,pin}));
      paths.push({id:guideId,kind,grid:trace});
    }
    const locked=new Set();
    for (const pin of pins) {
      if (!record(pin,['at','position','kind']) || !Array.isArray(pin.at) || pin.at.length!==2 ||
          !Array.from(pin.at).every((n,i)=>Number.isSafeInteger(n) && finite(n,0,[w,h][i])) ||
          !xyz(pin.position) || !['seam','silhouette'].includes(pin.kind) || locked.has(key(...pin.at)))
        throw new TypeError('Use distinct pinned grid positions with a seam or silhouette and an authored XYZ point');
      locked.add(key(...pin.at));
    }
    function sideProfile(side) {
      if (rails[side] || rims[side]) return;
      const i=side==='left' ? 0 : w, anchors=[...guideRows].sort((a,b)=>a-b);
      const positions=anchors.map(j=>point(nodes.get(key(i,j)).position));
      for(const {j,p} of P.profile(i,anchors,positions))
        if(!nodes.has(key(i,j)))place([i,j],unpack(p),{synthetic:true});
    }
    sideProfile('left');
    sideProfile('right');
    for (const {at,position,kind} of pins) {
      const old=nodes.get(key(...at));
      if (old?.kinds.length) place(at,position,{source:'pin',pin:kind});
      else if (old) { old.position=position.slice(); old.kinds.push(kind); }
      else place(at,position.slice(),{source:'pin',pin:kind});
    }
    const rows=[...guideRows].sort((a,b)=>a-b), columns=[...guideColumns].sort((a,b)=>a-b);
    const seeds=Array.from(nodes.values(),({at:[i,j],position})=>({i,j,p:point(position)}));
    for(const {i,j,p} of I.fillPatch(w,h,columns,rows,seeds))place([i,j],unpack(p));
    return {nodes,paths,rimUses,flip,issues};
  }

  function planRetopology(source,request,context={}) {
    if (!record(request,['id','revision','surface','size','rails','rims','guides','pins','projection','material','maxChecks']) ||
        !id(request.id) || !/^[\w.-]+$/.test(request.id) ||
        !Array.isArray(request.size) || request.size.length!==2 ||
        !Array.from(request.size).every(n=>Number.isSafeInteger(n) && finite(n,1,64)) ||
        request.size[0]*request.size[1]>2048 || !id(request.material))
      throw new TypeError('Retopology needs a patch ID, bounded quad grid and material');
    const doc=docs.read(source), beforeRevision=api.revision(doc);
    if (beforeRevision!==request.revision) throw new RangeError('Stale retopology target revision');
    const {size:[w,h],maxChecks=250000}=request;
    if (!Number.isSafeInteger(maxChecks) || !finite(maxChecks,1,2000000))
      throw new RangeError('Use a valid retopology surface check budget');
    const options=S.settings(request.projection);
    const surface=S.prepare(doc,request.surface,options,context);
    const construction=prepare(doc,request,options);
    const {nodes,paths,rimUses,issues}=construction, ordered=[], vertices=[], faces=[], faceRows=[];
    const ids=new Set([...doc.vertices,...doc.faces,...doc.faces.flatMap(row=>row.corners)].map(row=>row.id));
    function makeId(type,i,j,k='') {
      const id='retopo/'+request.id+'/'+type+'/'+i+'/'+j+k;
      if (ids.has(id)) throw new RangeError('Retopology patch ID is already used: '+request.id);
      ids.add(id);
      return id;
    }
    const tasks=P.schedule(w,h).map(({i,j})=>nodes.get(key(i,j)));
    const hits=surface.batch(tasks.map(node=>({seed:node.position,limit:node.kinds.length?options.pinTolerance:options.maxDistance})));
    for(const [k,node] of tasks.entries()){
      const [i,j]=node.at,pinned=node.kinds.length>0,hit=hits[k];
      node.id=node.vertex??makeId('v',i,j);
      if (!hit) issues.push({kind:pinned ? 'pin-off-surface' : 'projection-miss',at:node.at,position:node.position});
      const position=hit && !pinned ? hit.point : node.position;
      ordered.push({id:node.id,at:node.at,authored:node.position,position,pins:[...new Set(node.kinds)],
        paths:node.paths,...(hit && {hit}),...(node.vertex && {rim:true})});
      if (!node.vertex) vertices.push({id:node.id,position});
    }
    const at=(i,j)=>ordered[j*(w+1)+i], rows=[];
    const grid=I.patch(ordered.map(row=>({p:point(row.position),hit:!!row.hit,normal:point(row.hit?.normal??[0,0,0])})),w,h);
    const flip=construction.flip??grid.flip;
    const samples=P.probes(grid.quads).map(p=>({seed:unpack(p),limit:options.maxDistance}));
    const fit=P.assess(grid.quads,surface.batch(samples).map(hit=>hit?.distance??-1),w,h,flip,
      options.maxDeviation??-1,ordered.map(v=>point(v.position)),ordered.map(v=>v.hit?.distance??0));
    for(const [k,{i,j,ratio:edgeRatio,folded}] of grid.quads.entries()){
      const faceId=makeId('f',i,j);
      const {missing,deviation,exceeds,orientation}=fit.rows[k];
      if(folded)issues.push({kind:'folded-quad',at:[i,j],face:faceId});
      if(missing.length)issues.push({kind:'unsupported-quad',at:[i,j],face:faceId,probes:missing.map(unpack)});
      if(exceeds)issues.push({kind:'surface-deviation',at:[i,j],face:faceId,deviation});
      rows.push({i,j,id:faceId,orientation,edgeRatio,deviation,missing:missing.length});
    }
    for(const row of rows){
      const {i,j,orientation:oriented}=row;
      const score=oriented.score===2?null:oriented.score;
      if(oriented.reversed)issues.push({kind:'reversed-surface-quad',at:[i,j],face:row.id,normalDot:score});
      const corners=oriented.corners.map(({index,u,v},k)=>({id:makeId('c',i,j,'/'+k),vertex:ordered[index].id,uv:[u,v]}));
      faces.push({id:row.id,material:request.material,corners});
      faceRows.push({id:row.id,at:[i,j],vertices:corners.map(row=>row.vertex),normalDot:score,edgeRatio:row.edgeRatio,deviation:row.deviation,missing:row.missing});
    }
    const proposed={vertices,faces}, generated=faces.map(row=>row.id);
    let document=null, health=null;
    if (!issues.length) {
      try { document=api.edit(doc,proposed); }
      catch (error) {
        if (!(error instanceof RangeError)) throw error;
        issues.push({kind:'invalid-polygon',message:error.message});
      }
    }
    if (document) {
      const patchFaces=api.select(document,{domain:'faces',ids:generated});
      health=api.health(document,{selection:patchFaces,maxPairs:maxChecks,duplicateDistance:0,
        sliverQuality:0,intersectionTolerance:options.tolerance,limit:64});
      const check=health.counts.selfIntersections?S.intersections(document,options.tolerance,maxChecks,patchFaces):null;
      if (health.counts.nonManifold || health.counts.winding || check?.findings.length)
        issues.push({kind:'surface-contact',nonManifold:health.counts.nonManifold,winding:health.counts.winding,
          intersections:check?.findings.slice(0,16) ?? []});
      if (!health.work.intersectionsComplete || check?.complete===false) issues.push({kind:'check-budget'});
    }
    const pinned=ordered.filter(row=>row.pins.length), byPair=document && new Map(document.edges.map(row=>[pair(...row.vertices),row.id]));
    const traces=paths.map(({grid,...row})=>{
      const vertices=grid.map(([i,j])=>at(i,j).id);
      const edges=byPair ? vertices.slice(1).map((id,i)=>byPair.get(pair(vertices[i],id))) : [];
      return {...row,vertices,edges};
    });
    const pins={vertices:pinned.map(row=>row.id),edges:traces.filter(row=>
      ['seam','silhouette','rim'].includes(row.kind)).flatMap(row=>row.edges)};
    const report={format:'ink-studio/mesh-retopology',version:1,mesh:doc.id,id:request.id,beforeRevision,
      afterRevision:document ? api.revision(document) : null,surface:surface.label,size:[w,h],flip,
      canCommit:issues.length===0,issues,health,vertices:ordered,quads:faceRows,guides:traces,rims:rimUses,
      pins,bounds:bounds(fit.bounds),maxSnapDistance:fit.maxSnapDistance,maxDeviation:fit.maxDeviation};
    return freeze({document,patch:issues.length ? {} : proposed,report});
  }

  return planRetopology;
}
