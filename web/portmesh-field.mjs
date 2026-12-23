import {point,xyz,box,bounds as unpackBox} from './geometry-values.mjs';

const zero=point([0,0,0]);
const statuses=['matched','thickness-changed','lost-wall','new-wall'];
const range=w=>w.entry.t<0?null:[w.entry.t,w.exit.t];

// Keep the service calls at the mesh/field and dual contour boundaries. The
// sampled callbacks use the same op code as the polygon and probe solvers.
export function booleanField(I,load,spatial,S,vertexData,cornerData){
  function lookup(triangles){
    const index=spatial.pointIndex(triangles);
    const query=region=>{
      const rows=[];
      index.box(unpackBox(region),row=>{rows.push(row.t);});
      return rows;
    };
    return {
      nearest(seed,limit){
        const q={seed,limit,directed:false,along:zero,facing:zero,minFacing:0,tolerance:0};
        const hit=I.project(q,query(I.search(q)),[]);
        return hit.distance<0?null:{...hit,row:triangles[hit.id]};
      },
      trace(ray,tol){return I.traceEvents(ray,query(I.traceBounds(ray,tol)),tol);}
    };
  }
  function field(operand,{cell,maxCells}){
    const {cells,allowed}=I.fieldGrid(box(operand.bounds),cell,maxCells);
    if(!allowed)throw new RangeError('Mesh-to-field conversion exceeds its sample budget');
    const positions=[],indices=[],slots=new Map();
    for(const {authored,t} of operand.triangles){
      const points=[t.a,t.b,t.c];
      for(const [i,v] of authored.entries()){
        if(!slots.has(v.id)){slots.set(v.id,slots.size);positions.push(...xyz(points[i]));}
        indices.push(slots.get(v.id));
      }
    }
    const mesh=load('KIT.mesh.make')(positions,indices);
    const sampled=load('KIT.mesh.field')(mesh,{cells,thick:0});
    return {sampled,triangles:operand.triangles,...lookup(operand.triangles)};
  }
  function convert({doc,left,right,sameDocument,config,bounds}){
    const {op,cell,maxCells}=config;
    const a=field(left,config),b=field(right,config);
    const signed=(x,y,z)=>I.booleanValue(op,a.sampled.sd(x,y,z),b.sampled.sd(x,y,z));
    const surface=load('KIT.procedural.geometry.dualContour')(signed,spatial.expand(bounds,cell*2.37),{cell,maxCells,refine:3});
    if(surface.triangles.length>48000)throw new RangeError('Mesh Boolean fallback exceeds its face budget');
    const taken=new Set([...left.ids,...(sameDocument?right.ids:[])]);
    const untouched=doc.faces.filter(f=>!taken.has(f.id));
    const used=new Set([...doc.vertices,...doc.faces,...doc.faces.flatMap(f=>f.corners)].map(row=>row.id));
    const faces=[],owners=[],vertices=new Map(),unmapped=[];
    let serial=0;
    function fresh(kind){
      let id;
      do{id='boolean/'+config.id+'/field-'+kind+'/'+ ++serial;}while(used.has(id));
      used.add(id);
      return id;
    }
    const triangles=I.fieldFaces(surface.points.map(point),surface.triangles,config.tolerance);
    for(const {p,center} of triangles){
      const at=xyz(center),tool=I.toolWins(op,a.sampled.sd(...at),b.sampled.sd(...at));
      const source=tool?b:a,flipped=tool&&op===1;
      const near=source.nearest(center,cell*3);
      const meta=near?.row??source.triangles[source.sampled.tri(...at)];
      if(!meta)throw new RangeError('A field face has no source material');
      const id=fresh('face'),material=flipped&&config.cutMaterial||meta.source.material;
      if(!near)unmapped.push(id);
      const weights=I.fieldWeights(meta.t,p).map(xyz);
      const corners=p.map((v,i)=>{
        const position=xyz(v),key=position.join('/');
        if(!vertices.has(key))vertices.set(key,{id:fresh('vertex'),position,...vertexData(meta,weights[i])});
        return {id:fresh('corner'),vertex:vertices.get(key).id,...cornerData(meta,weights[i],flipped,false)};
      });
      faces.push({id,material,corners});
      owners.push({face:id,operand:meta.side,sourceFace:meta.source.id,material});
    }
    return {untouched,faces,newVertices:[...vertices.values()],lineage:{},owners,
      field:{cell,spacing:surface.spacing,operands:[a,b].map(({sampled})=>({spacing:sampled.h,dimensions:sampled.n})),
        cells:surface.work.cells,samples:surface.work.samples,farFromSource:unmapped}};
  }

  function review({api,left,right,config,bounds},native,candidate){
    const {op,cell,tolerance,edgeTolerance,thicknessTolerance}=config;
    const reference=native?.side;
    const model=candidate.side.faces.length?S.input(candidate.side,undefined,'result'):{triangles:[]};
    const out=lookup(model.triangles),a=lookup(left.triangles),b=lookup(right.triangles);
    const owners=new Map(candidate.owners.map(({face,...owner})=>[face,owner]));
    const candidates=[];
    function addEdges(doc,input,tool,other){
      const vertices=new Map(doc.vertices.map(v=>[v.id,point(v.position)]));
      const normals=new Map(input.triangles.map(row=>[row.source.id,row.t.normal]));
      for(const e of api.inspect(doc).edges)if(e.uses.length===2){
        const [u,v]=e.uses.map(use=>normals.get(use.face));
        const f={a:vertices.get(e.vertices[0]),b:vertices.get(e.vertices[1]),u,v};
        const n=reference?0:other.trace(I.featureProbe(f,box(bounds)),tolerance).length;
        const row=I.feature(f,op,!!reference,tool,n);
        if(row.valid)candidates.push({id:e.id,row});
      }
    }
    if(reference?.faces.length)addEdges(reference,S.input(reference,undefined,'reference'),false);
    else if(!reference){addEdges(left.doc,left,false,b);addEdges(right.doc,right,true,a);}
    candidates.sort((x,y)=>x.id<y.id?-1:x.id>y.id?1:0);
    const edgeSamples=I.featureSamples(candidates.map(c=>c.row)).map(({index,p,t})=>{
      const {id,row}=candidates[index],hit=out.nearest(p,cell*3);
      const result=I.featureAlignment(row.edge,hit?.row.t.normal??zero,hit?.distance??-1,edgeTolerance);
      return {id,t,point:xyz(p),...(hit&&{projected:xyz(hit.p)}),distance:hit?.distance??null,
        normalDot:hit?result.dot:null,changed:result.changed};
    });
    const shell=[],material=[],invalidProbes=[],codes=[];
    const probes=config.probes.map(q=>({id:q.id,ray:{origin:point(q.origin),direction:point(q.direction),distance:q.distance}}));
    for(const ray of I.fieldProbes(box(bounds),cell))probes.push({ray});
    for(const {id,ray} of probes){
      const result=I.compareProbe(a.trace(ray,tolerance),b.trace(ray,tolerance),out.trace(ray,tolerance),
        op,tolerance,cell,thicknessTolerance,id!==undefined);
      if(result.invalid){invalidProbes.push({id,reason:'ray-needs-outside-endpoints'});continue;}
      const probe=id===undefined?{}:{probe:id};
      const location={...probe,origin:xyz(ray.origin),direction:xyz(ray.direction)};
      for(const row of result.rows){
        const {prior,actual,delta,status}=row;
        codes.push(status);
        shell.push({...location,expected:range(prior),fallback:range(actual),delta:status<2?delta:null,status:statuses[status]});
        for(const endpoint of ['entry','exit'])if(row[endpoint]){
          const event=prior[endpoint],hit=actual[endpoint];
          const src=(event.tool?right:left).triangles[event.id];
          const expected={operand:src.side,sourceFace:src.source.id,material:op===1&&event.tool&&config.cutMaterial||src.source.material};
          const fallback=owners.get(model.triangles[hit.id].source.id);
          material.push({...probe,point:xyz(I.along(ray.origin,ray.direction,hit.t)),endpoint,expected,fallback,
            changedMaterial:expected.material!==fallback.material,
            changedOwner:expected.operand!==fallback.operand||expected.sourceFace!==fallback.sourceFace});
        }
      }
    }
    const stats=I.statistics(edgeSamples.map(s=>s.distance??-1),edgeSamples.map(s=>s.changed),codes,
      shell.flatMap(s=>s.delta===null?[]:[s.delta]),material.map(s=>s.changedMaterial),material.map(s=>s.changedOwner));
    return {
      edgeShape:{reference:reference?'mesh-boolean':'eligible-input-edges',available:candidates.length,tolerance:edgeTolerance,
        changed:stats.edges,maxDistance:stats.maxDistance<0?null:stats.maxDistance,samples:edgeSamples},
      shellThickness:{reference:'operand-ray-intervals',tolerance:thicknessTolerance,invalidProbes,changed:stats.changes,
        lost:stats.lost,new:stats.extra,maxAbsoluteDelta:stats.maxDelta<0?null:stats.maxDelta,samples:shell},
      materialOwnership:{reference:'operand-ray-boundaries',changedMaterial:stats.materials,changedOwner:stats.owners,samples:material}
    };
  }
  return {convert,review};
}
