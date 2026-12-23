import {point,xyz} from './geometry-values.mjs';
import {record,pair} from './portmesh-subdivision.mjs';

export function healthAPI(I,docs,topology,spatial,freeze){
  function pairs(rows,padding,cap,visit){
    const tree=spatial.pointIndex(rows);
    let count=0;
    for(const a of rows){
      if(!a.included)continue;
      const complete=tree.box(spatial.expand(a.bounds,padding),b=>{
        const state=I.pairState(a.index,b.index,b.included,a.face!==undefined&&a.face===b.face,count,cap);
        if(state===2)return false;
        if(state===1){count++;visit(a,b);}
      });
      if(!complete)return {count,complete:false};
    }
    return {count,complete:true};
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

    const doc=docs.read(source),edges=docs.inspect(doc).edges;
    const scoped=domain=>selection===undefined?null:new Set(topology.select(doc,{from:selection,convert:domain}).ids);
    const vertices=scoped('vertices'),faces=scoped('faces'),domain=selection?.domain;
    const selected=domain==='edges'?scoped('edges'):domain==='faces'?faces:vertices;
    const findings={nonManifold:[],duplicates:[],winding:[],slivers:[],selfIntersections:[]};
    const counts=Object.fromEntries(Object.keys(findings).map(k=>[k,0]));
    function add(key,value){
      if(++counts[key]<=limit)findings[key].push(value);
    }

    const index=rows=>new Map(rows.map(({id},i)=>[id,i]));
    const vs=index(doc.vertices),fs=index(doc.faces);
    const corners=new Map(doc.faces.flatMap(f=>f.corners.map(c=>[c.id,c.vertex])));
    const edgeIds=new Map(edges.map((e,i)=>[pair(...e.vertices),i+1]));
    const checks=edges.map(e=>({vertices:e.vertices.map(id=>vs.get(id)),faces:e.uses.map(u=>fs.get(u.face)),
      directions:e.uses.map(u=>corners.get(u.from)===e.vertices[0])}));
    const flags=I.edgeIssues(checks,['vertices','edges','faces',undefined].indexOf(domain),
      selected?doc[domain].map(row=>selected.has(row.id)):[]);
    for(const [i,flag] of flags.entries())if(flag){
      const e=edges[i];
      add(flag===1?'nonManifold':'winding',{edge:e.id,vertices:e.vertices,faces:e.uses.map(u=>u.face).sort()});
    }

    const sorted=doc.vertices.slice().sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
    const points=sorted.map(({id,position},index)=>({id,index,included:!vertices||vertices.has(id),
      p:point(position),bounds:spatial.boxOf([position])}));
    const duplicates=pairs(points,duplicateDistance,maxPairs,(a,b)=>{
      const distance=I.duplicateDistance(a.p,b.p,duplicateDistance);
      if(distance>=0)add('duplicates',{vertices:[a.id,b.id].sort(),distance});
    });

    const triangles=[];
    for(const {face,local} of docs.trianglesOf(doc)){
      const ring=local.map(i=>face.corners[i]),ids=ring.map(c=>vs.get(c.vertex));
      const positions=ids.map(i=>doc.vertices[i].position.map(Math.fround));
      // Zero means a tessellation diagonal, never an authored shared edge.
      const boundary=local.map((i,k)=>{
        const j=local[(k+1)%3],n=face.corners.length;
        return (i+1)%n===j||(j+1)%n===i?edgeIds.get(pair(face.corners[i].vertex,face.corners[j].vertex)):0;
      });
      const plane=I.healthPlane(positions.map(point),ids,boundary);
      const included=!faces||faces.has(face.id),corners=ring.map(c=>c.id);
      if(included&&plane.quality<sliverQuality)add('slivers',{face:face.id,triangle:corners,quality:plane.quality});
      triangles.push({face:face.id,corners,plane,index:triangles.length,included,bounds:spatial.boxOf(positions)});
    }
    const contacts=pairs(triangles,intersectionTolerance,maxPairs,(a,b)=>{
      const hit=I.crossing(a.plane,b.plane,intersectionTolerance);
      if(hit.kind)add('selfIntersections',{kind:hit.kind===1?'coplanar':'crossing',faces:[a.face,b.face],
        triangles:[a.corners,b.corners],point:xyz(hit.point)});
    });
    const work={duplicatePairs:duplicates.count,trianglePairs:contacts.count,
      duplicatesComplete:duplicates.complete,intersectionsComplete:contacts.complete};
    return freeze({format:'ink-studio/mesh-health',version:1,mesh:doc.id,revision:topology.revision(doc),
      scope:selection===undefined?null:topology.select(doc,{from:selection}),findings,counts,work,
      complete:duplicates.complete&&contacts.complete,truncated:Object.keys(counts).filter(k=>counts[k]>findings[k].length)});
  };
}
