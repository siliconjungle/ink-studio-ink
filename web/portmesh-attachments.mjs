import {point,xyz} from './geometry-values.mjs';
import {frames} from './portmesh-pivot.mjs';
import {record} from './portmesh-subdivision.mjs';

export function attachments(I,docs,topology,native,load){
  const format='ink-studio/mesh-attachments';
  const name=v=>typeof v==='string'&&v.trim().length>0&&v.length<=256;
  const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
  const key=ids=>JSON.stringify([...ids].sort());
  const unit=n=>Number.isFinite(n)&&n>=0&&n<=1;
  const S=frames(I);
  const identities=world=>load('SplatProvenance.identities')(world);
  // Curve rows reserve motion payloads even when their native kind is zero.
  function curve(data,at){
    const value=data[at+15],code=-161291.375-value,packed=-value-1048576;
    const encoded=Number.isInteger(code)&&code>=0&&code<=5||
      Number.isInteger(packed)&&packed>=4&&packed<=4194302&&(packed&3)<3;
    return encoded&&(data[at+11]&15)===0&&data[at+12]>0&&data[at+13]>0;
  }
  function catalog(doc){
    const vertices=new Map(doc.vertices.map(v=>[v.id,v.position])),triangles=new Map();
    for(const {face,local} of docs.trianglesOf(doc)){
      const ring=local.map(i=>face.corners[i]),corners=ring.map(c=>c.id),labels=ring.map(c=>c.vertex);
      triangles.set(key(corners),{face:face.id,corners,labels,p:labels.map(v=>vertices.get(v))});
    }
    return {doc,triangles};
  }
  function resolve(catalog, anchor) {
    if (!record(anchor,['face','corners','weights']) || !vector(anchor.weights) || !anchor.weights.every(unit) ||
        !I.attachmentWeights(anchor.weights,[0,1,2]).length ||
        !Array.isArray(anchor.corners) || anchor.corners.length!==3 || !Array.from(anchor.corners).every(name) ||
        new Set(anchor.corners).size!==3) throw new RangeError('An attachment needs three named triangle corners and normalized barycentrics');
    const tri = catalog.triangles.get(key(anchor.corners));
    if (tri?.face!==anchor.face || !tri) throw new RangeError('Attachment corners do not form a triangle on face '+anchor.face);
    return {tri,weights:I.attachmentWeights(anchor.weights,tri.corners.map(id=>anchor.corners.indexOf(id)))};
  }
  function manifest(index, raw = {format,version:1,mesh:index.doc.id,revision:topology.revision(index.doc),attachments:[]}) {
    if (!record(raw,['format','version','mesh','revision','attachments']) || raw.format!==format || raw.version!==1 ||
        raw.mesh!==index.doc.id || raw.revision!==topology.revision(index.doc) ||
        !Array.isArray(raw.attachments) || raw.attachments.length>4096)
      throw new RangeError('Use a mesh attachment manifest pinned to this topology revision');
    const ids = new Set(), sockets = new Set(), groups = new Set(), splats = new Set();
    const rows = [];
    for (const row of raw.attachments) {
      const base=['id','kind','anchor','tangent','offset'];
      if (!name(row?.id) || ids.has(row.id) || !['socket','curve-root','splat-group'].includes(row.kind) ||
          row.tangent!==undefined && (!vector(row.tangent) || I.vectorLength(point(row.tangent))<=1e-10) ||
          row.offset!==undefined && !vector(row.offset))
        throw new RangeError('Invalid or duplicate mesh attachment');
      if (row.kind==='socket') {
        if (!record(row,[...base,'node','socket']) || !name(row.node) || !name(row.socket) || sockets.has(key([row.node+'\0'+row.socket])))
          throw new RangeError('Mesh sockets need distinct node and socket references');
        sockets.add(key([row.node+'\0'+row.socket]));
      } else if (row.kind==='splat-group') {
        if (!record(row,[...base,'group','members','reference']) || !name(row.group) || groups.has(row.group) ||
            !Array.isArray(row.members) || !row.members.length || row.members.length>32768 ||
            !Array.from(row.members).every(id=>typeof id==='string'&&id.trim().length>0&&id.length<=4096 && !splats.has(id)) ||
            new Set(row.members).size!==row.members.length)
          throw new RangeError('Mesh splat groups need distinct stable member IDs and group names');
        if (row.reference!==undefined) S.transform(row.reference);
        groups.add(row.group);
        for (const id of row.members) splats.add(id);
      } else if (!record(row,base)) throw new RangeError('Invalid mesh curve-root fields');
      ids.add(row.id);
      rows.push({row,hit:resolve(index,row.anchor)});
    }
    return rows;
  }

  function frame(hit,row,points=hit.tri.p){
    if(points.some(p=>!p))return null;
    const live=I.attachment(hit.tri.p.map(point),points.map(point),hit.weights,
      point(row.tangent??[1,0,0]),point(row.offset??[0,0,0]));
    if(!live.valid)return null;
    const tangent=xyz(live.axes.x),bitangent=xyz(live.axes.y),normal=xyz(live.axes.z);
    const matrix=[0,1,2].flatMap(i=>[tangent[i],bitangent[i],normal[i]]);
    return {position:xyz(live.position),matrix,tangent,bitangent,normal};
  }

  function points(mesh) {
    const {positions}=native.geometry(mesh);
    return new Map(Array.from({length:mesh.vertices},(_,i)=>[topology.sourceVertex(mesh,i),
      Array.from(positions.subarray(i*3,i*3+3))]));
  }

  function bind(mesh, raw) {
    const doc=topology.sourceDocument(mesh);
    if (!doc) throw new TypeError('Mesh attachments need retained topology geometry');
    const rows=manifest(catalog(docs.read(doc)),raw), byId=new Map(rows.map(item=>[item.row.id,item]));
    let revision, current;
    function at(id) {
      const item=byId.get(id);
      if (!item) return null;
      const tick=native.revision(mesh);
      if (tick!==revision) { current=points(mesh); revision=tick; }
      return frame(item.hit,item.row,item.hit.tri.labels.map(label=>current.get(label)));
    }
    function root(id) {
      const live=byId.get(id)?.row.kind==='curve-root' && at(id);
      return live ? {p:live.position,n:live.normal,tangent:live.tangent,bitangent:live.bitangent} : null;
    }
    function poseSockets(graph) {
      const items=rows.filter(({row})=>row.kind==='socket').map(({row})=>{
        graph.frame({node:row.node,socket:row.socket});
        const live=at(row.id);
        if (!live) throw new RangeError('Collapsed mesh socket '+row.id);
        let depth=0, node=row.node;
        while (graph.node(node).parent) { node=graph.node(node).parent.node; depth++; }
        return {row,live,depth};
      });
      for (const {row,live} of items.sort((a,b)=>a.depth-b.depth))
        graph.setSocket(row.node,row.socket,load('KIT.sceneGraph.compose')(S.inverse(graph.frame(row.node)),live));
      return items.length;
    }
    function bindSplats(world) {
      const identity=identities(world);
      const groups=rows.filter(({row})=>row.kind==='splat-group').map(({row,hit})=>{
        const indices=row.members.map(id=>identity.rowOf(id));
        if (indices.some(i=>i<0 || Math.round(world.data[i*16+11])%16!==0 || curve(world.data,i*16)))
          throw new RangeError('Splat group '+row.group+' needs available static member rows');
        const {position,matrix}=row.reference ? S.transform(row.reference) : frame(hit,row);
        const original=S.inverse(S.transform({position,matrix}));
        return {row,indices,original,rest:load('KIT.deform.rest')(world,indices)};
      });
      return Object.freeze({pose() {
        const next=groups.map(group=>{
          const live=at(group.row.id);
          if (!live) throw new RangeError('Collapsed mesh splat group '+group.row.group);
          const {indices}=group;
          if (indices.some((i,k)=>identities(world).rowOf(group.row.members[k])!==i))
            throw new RangeError('Mesh splat group rows changed since binding');
          const transform=load('KIT.sceneGraph.compose')(live,group.original);
          return {group,map:Object.assign(p=>S.apply(transform,p),{jacobian:()=>transform.matrix})};
        });
        for (const {group,map} of next) load('KIT.deform.apply')(world,group.indices,group.rest,map);
        return groups.length;
      }});
    }
    return Object.freeze({mesh,frame:at,root,poseSockets,bindSplats,revision:()=>native.revision(mesh)});
  }

  function create(source, attachments) {
    const doc=docs.read(source), raw={format,version:1,mesh:doc.id,revision:topology.revision(doc),attachments};
    manifest(catalog(doc),raw);
    return load('KIT.procedural.data.freeze')(load('KIT.procedural.data.clone')(raw));
  }

  return {create,bind};
}
