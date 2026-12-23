import {booleanField} from './portmesh-field.mjs';
import {point as pack,xyz as unpack} from './geometry-values.mjs';
import {subdivision,record,pair} from './portmesh-subdivision.mjs';
import {projections} from './portmesh-projection.mjs';

export function booleanAPI(I,C,api,docs,spatial,freeze,load){
  const S=projections(I,api,docs,spatial);
  const meshCornerTint=subdivision(C,api,docs.read);
  const index=rows=>new Map(rows.map(row=>[row.id,row]));
  const unit=n=>C.clamp(n);
  const combine=(rows,weights)=>C.linear(rows.map((x,i)=>({x,y:weights[i]})),1);
  const vector=(rows,weights)=>rows[0].map((_,i)=>combine(rows.map(row=>row[i]),weights));
  const blend=(rows,weights)=>Object.fromEntries(Object.keys(rows[0]??{}).map(k=>
    [k,Array.isArray(rows[0][k])?vector(rows.map(row=>row[k]),weights):combine(rows.map(row=>row[k]),weights)]));
  const mix=(a,b,t)=>({p:unpack(I.interpolate(pack(a.p),pack(b.p),t)),
    weights:unpack(I.interpolate(pack(a.weights),pack(b.weights),t))});
  const V={norm:v=>unpack(I.unitVector(pack(v))),len:v=>I.vectorLength(pack(v)),
    mul:(v,k)=>unpack(I.along(pack([0,0,0]),pack(v),k))};
  function cornerData(meta,weights,flipped,shade,mode) {
    const rows=meta.attributes;
    const uv=vector(rows.map(row=>row.uv),weights).map(unit);
    const attributes=blend(rows.map(meshCornerTint.generic),weights), tint=meshCornerTint.sample(rows,weights,mode);
    Object.assign(attributes,tint);
    const normal=shade && rows.some(row=>row.normal) &&
      V.norm(vector(rows.map(row=>row.normal ?? meta.normal),weights));
    return {uv,...((rows[0].attributes || tint.tint) && {attributes}),...(normal && V.len(normal)>.99 && {normal:flipped ? V.mul(normal,-1) : normal})};
  }
  function vertexData(meta,weights) {
    const rows=meta.authored, channels=[...new Set(rows.flatMap(row=>Object.keys(row.weights ?? {})))].sort();
    return channels.length ? {weights:Object.fromEntries(channels.map(id=>
      [id,unit(combine(rows.map(row=>row.weights?.[id] ?? 0),weights))]))} : {};
  }

  function output({api,doc,left,right,sameDocument,config,polys}) {
    const {tolerance:eps}=config, used=new Set([...doc.vertices,...doc.faces,...doc.faces.flatMap(face=>face.corners)].map(row=>row.id));
    const selected=new Set([...left.ids,...(sameDocument ? right.ids : [])]);
    const untouched=doc.faces.filter(row=>!selected.has(row.id));
    const original=index(doc.vertices), buckets=new Map(), points=[];
    let serial=0;
    function fresh(kind) {
      let id;
      do { id='boolean/'+config.id+'/'+kind+'/'+ ++serial; } while (used.has(id));
      used.add(id);
      return id;
    }
    function weld(point,poly) {
      const p=pack(point.p),cells=I.weldCells(p,eps).map(v=>unpack(v).join('/'));
      const candidates=cells.flatMap(key=>buckets.get(key)??[]);
      const found=I.weldPoint(p,eps,candidates,points.length);
      if(found!==points.length)return points[found];
      const corner=point.weights.indexOf(1), meta=poly.meta;
      const keep=corner>=0 && (meta.side==='target' || sameDocument) && meta.authored[corner].id;
      const source=keep && original.get(keep);
      const row={p:point.p,order:points.length,vertex:source || {id:fresh('vertex'),position:point.p,...vertexData(meta,point.weights)}};
      points.push(row);
      const key=cells[13];
      if(!buckets.has(key))buckets.set(key,[]);
      buckets.get(key).push({p,id:row.order});
      return row;
    }
    const rows=polys.flatMap(poly=>{
      const all=poly.points.map(point=>({...point,node:weld(point,poly)}));
      const ids=I.cleanPolygon(all.map(({node})=>({p:pack(node.p),id:node.order})),pack(poly.normal),eps);
      return ids.length?[{...poly,corners:ids.map(i=>all[i])}]:[];
    });
    const tree=spatial.pointIndex(points.map(node=>({node,bounds:spatial.boxOf([node.p])})));
    let checks=0;
    for (const poly of rows) {
      poly.corners=poly.corners.flatMap((a,i,ring)=>{
        const b=ring[(i+1)%ring.length], interior=[];
        tree.box(spatial.expand(spatial.boxOf([a.node.p,b.node.p]),eps),({node})=>{
          if (++checks>config.maxWork) throw new RangeError('Mesh Boolean boundary stitching exceeded its budget');
          if (node===a.node || node===b.node) return;
          const t=I.stitch(pack(node.p),pack(a.node.p),pack(b.node.p),eps);
          if(t>=0)interior.push({...mix(a,b,t),node,t});
        });
        return [a,...interior.sort((p,q)=>p.t-q.t || p.node.order-q.node.order)];
      });
    }
    const groups=new Map();
    for (const row of rows) {
      const key=row.meta.side+'/'+row.meta.source.id;
      if (!groups.has(key)) groups.set(key,[]);
      groups.get(key).push(row);
    }
    const faceLinks=[],cornerLinks=[],owners=[],faces=[],cornersUsed=new Set(), faceMaterial=poly=>
      config.operation==='difference' && poly.meta.side==='tool' && config.cutMaterial || poly.meta.source.material;
    for (const group of groups.values()) {
      const first=group[0], {meta}=first, side=meta.side, original=meta.source;
      const local=side==='target' || sameDocument;
      const intact=group.length===(side==='target' ? left : right).counts.get(original.id) &&
        new Set(group.map(poly=>poly.meta.i)).size===group.length && group.every(poly=>!poly.flipped &&
          poly.corners.length===3 && poly.corners.every((row,i)=>row.weights[i]===1 &&
            (!local || row.node.vertex.id===poly.meta.authored[i].id))) && faceMaterial(first)===original.material;
      if (intact) {
        const vertexMap=new Map(group.flatMap(poly=>poly.corners.map((row,i)=>
          [poly.meta.authored[i].id,row.node.vertex.id])));
        let face = original;
        if (!local) {
          const id = fresh('face'), corners = original.corners.map(row=>
            ({...row,id:fresh('corner'),vertex:vertexMap.get(row.vertex)}));
          const diagonal = original.diagonal?.map(key=>corners[original.corners.findIndex(c=>c.id===key)].id);
          face = {...original,id,corners,...(diagonal && {diagonal})};
        }
        faces.push(face);
        face.corners.forEach(row=>cornersUsed.add(row.id));
        owners.push({face:face.id,operand:side,sourceFace:original.id,material:face.material});
        continue;
      }
      for (const [i,poly] of group.entries()) {
        const id=local && i===0 ? original.id : fresh('face'), material=faceMaterial(poly);
        if (local && i) faceLinks.push({from:original.id,to:id});
        const corners=poly.corners.map(row=>{
          const match=row.weights.indexOf(1), from=local && match>=0 && poly.meta.attributes[match].id;
          const id=from && !cornersUsed.has(from) ? from : fresh('corner');
          cornersUsed.add(id);
          if (from && id!==from) cornerLinks.push({from,to:id});
          return {id,vertex:row.node.vertex.id,...cornerData(poly.meta,row.weights,poly.flipped,true,doc.tintBlend)};
        });
        faces.push({id,material,corners,...(original.smoothingGroup !== undefined && {smoothingGroup:original.smoothingGroup})});
        owners.push({face:id,operand:side,sourceFace:original.id,material});
      }
    }
    const newVertices=points.map(row=>row.vertex), lineage={faces:faceLinks,corners:cornerLinks};
    return {untouched,faces,newVertices,lineage,owners};
  }

  function assemble(api,doc,result,activeVertices,config) {
    const {untouched,faces,newVertices,lineage,owners}=result;
    const used=new Set([...untouched,...faces].flatMap(face=>face.corners.map(row=>row.vertex)));
    const known=index(doc.vertices), oldFaces=index(doc.faces);
    const updates=faces.filter(face=>face!==oldFaces.get(face.id));
    const patch={};
    const kept=new Set([...untouched,...faces].map(row=>row.id));
    const deleted=doc.faces.filter(face=>!kept.has(face.id)).map(row=>row.id);
    const dropped=doc.vertices.filter(row=>activeVertices.has(row.id) && !used.has(row.id)).map(row=>row.id);
    if (updates.length) patch.faces=updates;
    if (deleted.length) patch.removeFaces=deleted;
    if (dropped.length) patch.removeVertices=dropped;
    const vertices=newVertices.filter(row=>!known.has(row.id) && used.has(row.id));
    if (vertices.length) patch.vertices=vertices;
    const document=Object.keys(patch).length ? api.edit(doc,patch) : doc;
    if (!result.field && Object.keys(patch).length) {
      const originals=new Set(doc.edges.map(row=>row.id)), eps=config.tolerance;
      const index=spatial.pointIndex(doc.edges.filter(row=>row.vertices.every(id=>activeVertices.has(id))).map(row=>{
        const ends=row.vertices.map(id=>known.get(id).position);
        return {id:row.id,ends,bounds:spatial.boxOf(ends)};
      }));
      const positions=new Map(document.vertices.map(row=>[row.id,row.position]));
      let checks=0;
      lineage.edges=document.edges.flatMap(edge=>{
        if (originals.has(edge.id)) return [];
        const ends=edge.vertices.map(id=>positions.get(id)), matches=[];
        index.box(spatial.expand(spatial.boxOf(ends),eps),row=>{
          if (++checks>config.maxWork) throw new RangeError('Mesh Boolean edge correspondence exceeded its budget');
          if(I.corresponds(ends.map(pack),...row.ends.map(pack),eps))matches.push(row.id);
        });
        return matches.length===1 ? [{from:matches[0],to:edge.id}] : [];
      });
    }
    if (Object.values(lineage).some(rows=>rows.length)) patch.lineage=lineage;
    const sideVertices=new Set(faces.flatMap(face=>face.corners.map(row=>row.vertex)));
    const side=docs.read({id:doc.id,faces,tintBlend:doc.tintBlend,vertices:document.vertices.filter(row=>sideVertices.has(row.id))});
    return {document,patch,owners,side};
  }


  function closed(input,tolerance){
    const {edges}=docs.inspect(input.doc);
    const corners=new Map(input.doc.faces.flatMap(f=>f.corners.map(c=>[c.id,c.vertex])));
    const boundaries=edges.filter(edge=>edge.uses.length!==2||corners.get(edge.uses[0].from)===corners.get(edge.uses[1].from));
    if(boundaries.length)return {code:'operand-open-or-winding',edges:boundaries.slice(0,64).map(e=>e.id),count:boundaries.length};
    const fans=new Map();
    for(const edge of edges)for(const v of edge.vertices){
      if(!fans.has(v))fans.set(v,[]);
      fans.get(v).push(edge.uses);
    }
    const bad=[];
    for(const [vertex,uses] of fans){
      const slots=new Map();
      function slot(row){
        if(!slots.has(row.face))slots.set(row.face,slots.size);
        return slots.get(row.face);
      }
      const pairs=uses.map(([a,b])=>({a:slot(a),b:slot(b)}));
      if(C.partition(slots.size,pairs).some(n=>n!==0))bad.push(vertex);
    }
    if(bad.length)return {code:'operand-nonmanifold-vertex',vertices:bad.slice(0,64),count:bad.length};
    const volume=I.signedVolume(input.triangles.map(row=>row.t),input.triangles[0].t.a);
    if(volume<=tolerance**3)return {code:'operand-winding-or-zero-volume',signedVolume:volume};
    return null;
  }

  const name=value=>typeof value==='string' && value.trim().length>0;
  const positive=n=>Number.isFinite(n) && n>0;
  const xyz=row=>Array.isArray(row) && row.length===3 && Array.from(row).every(Number.isFinite);
  function probes(raw) {
    if (!Array.isArray(raw) || raw.length>64 || new Set(raw.map(row=>row?.id)).size!==raw.length)
      throw new RangeError('Use up to 64 Boolean wall probes with unique IDs');
    return raw.map(row=>{
      if (!record(row,['id','origin','direction','distance']) || !name(row.id) || row.id.length>96 || !xyz(row.origin) ||
          !xyz(row.direction) || !positive(V.len(row.direction)) || !positive(row.distance))
        throw new TypeError('A Boolean wall probe needs an ID, ray origin, direction and length');
      return {id:row.id,origin:row.origin.slice(),direction:V.norm(row.direction),distance:row.distance};
    });
  }

  const fieldSolver=booleanField(I,load,spatial,S,vertexData,cornerData);
  function planBoolean(source,request){
    if (!record(request,['id','revision','operation','selection','operand','solver','cutMaterial','tolerance','maxWork']) ||
        typeof request.id!=='string' || !/^[\w.-]{1,96}$/.test(request.id) ||
        !['union','difference','intersection'].includes(request.operation) ||
        !record(request.operand,['document','revision','selection']) ||
        request.cutMaterial!==undefined && (request.operation!=='difference' || !name(request.cutMaterial)))
      throw new TypeError('Use a Boolean edit ID, operation, revisions and two closed mesh operands');
    const doc=api.create(source), beforeRevision=api.revision(doc);
    if (beforeRevision!==request.revision) throw new RangeError('Stale mesh Boolean target revision');
    const sameDocument=request.operand.document===undefined, tool=sameDocument ? doc : api.create(request.operand.document);
    const toolRevision=api.revision(tool);
    if (request.operand.revision!==toolRevision) throw new RangeError('Stale mesh Boolean operand revision');
    if (sameDocument && (request.selection===undefined || request.operand.selection===undefined))
      throw new TypeError('A same-mesh Boolean needs distinct target and tool selections');
    const left=S.input(doc,request.selection,'target'),right=S.input(tool,request.operand.selection,'tool');
    if (sameDocument && [...left.ids].some(id=>right.ids.has(id))) throw new RangeError('Mesh Boolean operands cannot share selected faces');
    const bounds=spatial.boxOf([left.bounds.min,left.bounds.max,right.bounds.min,right.bounds.max]);
    const span=Math.max(...bounds.max.map((n,i)=>n-bounds.min[i]));
    const {operation,id,cutMaterial,tolerance=Math.max(span*1e-7,1e-8),maxWork=1500000,solver={kind:'mesh'}}=request;
    if (!record(solver,['kind','cell','maxCells','edgeTolerance','thicknessTolerance','probes']) ||
        !['mesh','sdf'].includes(solver.kind) || !positive(tolerance) || tolerance>span*.01 ||
        !Number.isSafeInteger(maxWork) || maxWork<1 || maxWork>5000000)
      throw new RangeError('Use a bounded mesh Boolean solver and positive tolerance');
    const {cell,maxCells=250000,edgeTolerance=cell*.08,thicknessTolerance=cell*.16}=solver;
    if (solver.kind==='sdf' ? !positive(cell) || cell<tolerance*8 || cell>span ||
        !Number.isSafeInteger(maxCells) || maxCells<64 || maxCells>1000000 ||
        !positive(edgeTolerance) || !positive(thicknessTolerance) :
        Object.keys(solver).some(key=>key!=='kind')) throw new RangeError('An SDF Boolean needs an explicit cell size and valid diagnostic limits');
    const config={id,operation,op:['union','difference','intersection'].indexOf(operation),cutMaterial,tolerance,maxWork,cell,maxCells,edgeTolerance,thicknessTolerance,probes:probes(solver.probes ?? [])};
    const original={format:'ink-studio/mesh-boolean',version:1,mesh:doc.id,operand:tool.id,beforeRevision,operandRevision:toolRevision,
      operation,solver:solver.kind,bounds,selections:{target:[...left.ids],tool:[...right.ids]},sameDocument};
    const blocked=(issues,extra)=>freeze({document:null,patch:{},report:{...original,...extra,canCommit:false,issues}});
    const problems=[left,right].flatMap((row,i)=>{
      const issue=closed(row,tolerance);
      return issue ? [{...issue,operand:i===0 ? 'target' : 'tool'}] : [];
    });
    if (problems.length) return blocked(problems);
    if (left.triangles.length+right.triangles.length>16000)
      return blocked([{code:'operand-face-budget'}]);
    const checks=[left,right].flatMap(operand=>{
      const check=S.intersections(operand.doc,tolerance,maxWork);
      return check.findings.length || !check.complete ?
        [{code:check.findings.length ? 'operand-self-intersection' : 'operand-validation-budget',
          operand:operand.triangles[0].side,findings:check.findings.slice(0,16)}] : [];
    });
    if(checks.length&&solver.kind==='mesh')return blocked(checks);
    const activeVertices=new Set([...left.vertexIds,...(sameDocument ? right.vertexIds : [])]);
    const context={api,doc,left,right,sameDocument,config,bounds};
    function validate(result) {
      const candidate=assemble(api,doc,result,activeVertices,config);
      if (candidate.side.faces.length) {
        const output=S.input(candidate.side,undefined,'result'), issue=closed(output,tolerance);
        if (issue) throw new RangeError('Boolean result is not an oriented closed mesh ('+issue.code+')');
        if(result.field)return candidate;
        const health=S.intersections(output.doc,tolerance,maxWork);
        if(health.findings.length||!health.complete)
          throw Object.assign(new RangeError('Mesh Boolean result intersection check failed or exceeded its budget'),
            {findings:health.findings.slice(0,16)});
      }
      return candidate;
    }
    const meta=[...left.triangles,...right.triangles];
    let mesh,meshIssue=checks[0],chosen,field;
    if(!meshIssue)try{
      const pieces=meta.map(({t},i)=>I.poly(t,i));
      const count=left.triangles.length;
      const solution=I.solve(pieces.slice(0,count),pieces.slice(count),config.op,
        {tol:tolerance,cap:maxWork},spatial.overlap(left.bounds,right.bounds));
      if(solution.error===1)throw new RangeError('Mesh Boolean polygon work exceeded its budget');
      if(solution.error===2)throw new RangeError('Mesh Boolean plane tree exceeded its depth budget');
      const polys=solution.rows.map(row=>({meta:meta[row.id],normal:unpack(row.n),flipped:row.flipped,
        points:row.points.map(({p,w})=>({p:unpack(p),weights:unpack(w)}))}));
      mesh={...validate(output({...context,polys})),work:solution.work};
    }catch(error){
      meshIssue={code:'mesh-solve-failed',message:error.message,...(error.findings&&{findings:error.findings})};
    }
    if(solver.kind==='mesh'){
      if(!mesh)return blocked([meshIssue]);
      chosen=mesh;
    }else{
      try{
        const sampled=fieldSolver.convert(context);
        field=sampled.field;
        chosen=validate(sampled);
      }catch(error){
        return blocked([...(meshIssue?[meshIssue]:[]),{code:'field-solve-failed',message:error.message}],field&&{field});
      }
    }
    const {document,patch,owners}=chosen;
    const diagnostics=field && fieldSolver.review(context,mesh,chosen);
    const report={...original,afterRevision:api.revision(document),canCommit:true,issues:[],
      work:{inputTriangles:left.triangles.length+right.triangles.length,polygonChecks:mesh?.work ?? null},
      faces:owners,empty:document.faces.length===0,...(field && {field,diagnostics,meshReference:meshIssue ?? 'available'})};
    return freeze({document,patch,report,...(field && mesh && {reference:mesh.document})});
  }

  return planBoolean;
}
