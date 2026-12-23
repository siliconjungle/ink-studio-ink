// Keep arbitrary Studio payloads and UTF-16 keys outside the numerical ABI.
// Signatures use the same property order as the Studio scene editor.
function elements(g){
  const vertices=g.vertices,faces=new Map(),corners=new Map(),edges=new Map();
  const position=id=>vertices.get(id).position;
  for(const face of g.faces.values()){
    for(const c of face.corners)corners.set(c.id,{...c,face:face.id,position:position(c.vertex)});
    faces.set(face.id,{...face,positions:face.corners.map(c=>position(c.vertex))});
  }
  for(const e of g.edges)edges.set(e.id,{...e,positions:e.vertices.map(position)});
  return {vertices,faces,corners,edges};
}
function domain(I,before,after,links,weights){
  const keys=new Set([...before.keys(),...after.keys()]);
  for(const step of links)for(const {from,to} of step){keys.add(from);keys.add(to);}
  const ids=[...keys].sort(),slots=new Map(ids.map((id,i)=>[id,i]));
  const slot=id=>slots.get(id);
  const signatures=new Map();
  function signature(value){
    if(value===undefined)return 0;
    const key=JSON.stringify(value);
    if(!signatures.has(key))signatures.set(key,signatures.size+1);
    return signatures.get(key);
  }
  const delta=I.domainDelta({prior:ids.map(id=>signature(before.get(id))),after:ids.map(id=>signature(after.get(id))),
    order:Array.from(after.keys(),slot),steps:links.map(step=>step.map(row=>({source:slot(row.from),target:slot(row.to)}))),
    weights:weights?ids.map(id=>signature(before.get(id)?.weights)):[],
    afterWeights:weights?ids.map(id=>signature(after.get(id)?.weights)):[]});
  const changed=delta.changed.map(i=>({id:ids[i],before:before.get(ids[i])??null,after:after.get(ids[i])??null}));
  const lineage=delta.lineage.map(({source,target})=>({from:ids[source],to:ids[target]}));
  return {slot,ids,delta,changed,lineage};
}

export function repairReceipt(I,before,after,links,edgeSeam){
  const a=elements(before),b=elements(after);
  const patches={},lineage={},groups={};
  for(const name of ['vertices','faces','corners','edges']){
    const group=domain(I,a[name],b[name],links[name]??[],name==='vertices');
    groups[name]=group;
    const {delta,ids}=group;
    if(group.lineage.length)lineage[name]=group.lineage;
    if(name!=='vertices'&&name!=='faces')continue;
    if(delta.updated.length)patches[name]=delta.updated.map(i=>{
      const id=ids[i],value=after[name].get(id);
      return name==='vertices'&&before.vertices.get(id)?.weights!==undefined&&value.weights===undefined?
        {...value,weights:null}:value;
    });
    if(delta.removed.length)patches[name==='vertices'?'removeVertices':'removeFaces']=delta.removed.map(i=>ids[i]);
  }
  if(Object.keys(lineage).length)patches.lineage=lineage;
  const {vertices,faces,edges,corners}=groups;
  const weights=vertices.delta.weights.map(i=>{
    const id=vertices.ids[i];
    return {id,before:a.vertices.get(id)?.weights??null,after:b.vertices.get(id)?.weights??null};
  });
  const materials=faces.changed.map(({id,before,after})=>({id,before:before?.material??null,after:after?.material??null}));
  const prior=edges.ids.map(id=>a.edges.get(id)?.uses.length??0);
  function affected(g){
    const rows=g.edges.map(e=>({id:edges.slot(e.id),faces:e.uses.map(u=>faces.slot(u.face))}));
    const {seams,blocked}=I.affectedEdges(rows,edges.delta.affected,faces.delta.changed,faces.ids.length,prior);
    return {seams:seams.map(i=>edgeSeam(g.edges[i],g.corners)),blocked};
  }
  const left=affected(before),right=affected(after);
  const blockers=right.blocked.map(i=>{
    const edge=after.edges[i];
    return {code:'new-non-manifold-edge',edge:edge.id,faces:edge.uses.map(u=>u.face).sort()};
  });
  return {patch:patches,blockers,changes:{vertices:vertices.changed,edges:edges.changed,faces:faces.changed,
    corners:corners.changed,weights,materials,seams:{before:left.seams,after:right.seams}}};
}
