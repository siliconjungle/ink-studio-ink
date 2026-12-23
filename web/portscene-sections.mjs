// Host mesh identity, retained edits and validation follow p59a-section-meshes.
import {point,xyz,axes} from './geometry-values.mjs';

export function sections(I,load){
  const K=load('KIT'),uv=([x,y])=>({x,y});
  const P=K.procedural,Topology=K.meshTopology;
  const distance=(a,b)=>I.stationDistance(point(a),point(b));
  // The validated source contains only owned containers. Freezing them
  // directly keeps the identity used by the source and revision caches.
  function freezeSource(value){
    if(value&&typeof value==='object'){
      for(const child of Object.values(value))freezeSource(child);
      Object.freeze(value);
    }
    return value;
  }
  function copyPose(pose){
    // transforms.local already validated the shape of non-default values.
    // Explicit undefineds and sparse vectors are invalid authored JSON.
    function copy(value,path){
      if(Array.isArray(value))return Array.from(value,(v,i)=>copy(v,path+'['+i+']'));
      if(value===null||Number.isFinite(value)||typeof value==='boolean'||typeof value==='string')return value;
      throw Error(path+': expected finite JSON data');
    }
    return Object.fromEntries(Object.entries(pose).map(([key,value])=>[key,copy(value,'$.'+key)]));
  }
  const format = 'ink-studio/section-mesh';
  const epsilon = 1e-8;
  const sources = new WeakMap(), generated = new WeakMap(), revisions = new WeakMap();
  const names = ['sweep','loft','revolve'];
  const sectionFields = {
    sweep:['position','right','up','w','h','roll'],
    loft:['y','profile','center','scale','roll'],
    revolve:['y','radius']
  };
  const common = ['material','crease'];
  const record = row => row && Object.getPrototypeOf(row)===Object.prototype;
  const fields = (row, keys) => record(row) && Object.keys(row).every(key=>keys.includes(key));
  const name = value => typeof value==='string' && /^[a-zA-Z0-9_.-]{1,96}$/.test(value);
  const finite = n => Number.isFinite(n) && Math.abs(n)<=1e5;
  const positive = n => finite(n) && n>epsilon;
  const unit = n => Number.isFinite(n) && n>=0 && n<=1;
  const vec = (v,n) => Array.isArray(v) && v.length===n && Array.from(v).every(finite);
  const same = (a,b) => JSON.stringify(a)===JSON.stringify(b);
  const vertexId = (section, column) => 'ring/'+section+'/'+column;
  const edgeId = (a,b) => 'edge/'+JSON.stringify(a<b ? [a,b] : [b,a]);
  function need(ok, message) {
    if (!ok) throw new RangeError('Section mesh: '+message);
  }

  function area(points) {
    return I.sectionArea(points.map(uv),points.length);
  }

  function polygon(profile) {
    need(Array.isArray(profile) && profile.length>=3 && profile.length<=128 &&
      Array.from(profile).every(p=>vec(p,2)) && Math.abs(area(profile))>epsilon,'need a bounded, nonzero polygon profile');
    return profile.map(p=>p.slice());
  }

  function section(row, kind) {
    need(fields(row,['id',...common,...sectionFields[kind]]) && name(row.id), 'invalid section or ID');
    const {id,material='default',crease=0}=row;
    need(name(material) && unit(crease),'invalid material or crease on '+id);
    const base={id,material,crease};
    if (kind==='sweep') {
      const {position,right,up,w=.1,h=.02,roll=0}=row;
      need(vec(position,3) && vec(right,3) && vec(up,3) && I.frameValid(point(right),point(up)) && positive(w) && positive(h) && finite(roll), 'invalid sweep frame or profile on '+id);
      return {...base,position:position.slice(),right:right.slice(),up:up.slice(),w,h,roll};
    }
    const {y}=row;
    need(finite(y),'invalid height on '+id);
    if (kind==='loft') {
      const {center=[0,0],scale=1,roll=0}=row;
      need(vec(center,2) && positive(scale) && finite(roll),'invalid loft placement on '+id);
      return {...base,y,profile:polygon(row.profile),center:center.slice(),scale,roll};
    }
    need(finite(row.radius) && (row.radius===0 || row.radius>epsilon),'radius must be zero or positive on '+id);
    return {...base,y,radius:row.radius};
  }

  function shape(raw) {
    need(fields(raw,['shape','fold','cup','round']),'invalid sweep profile options');
    const {shape='flat',fold=0,cup=0,round=.3}=raw;
    need(['flat','round','rect'].includes(shape) && finite(fold) && Math.abs(fold)<Math.PI/2 &&
      finite(cup) && unit(round),'invalid sweep shape, fold, cup, or roundness');
    return {shape,fold,cup,round};
  }

  function sectionColumns(kind, sections, sides) {
    const columns=I.columns([sides,...(kind==='loft'?sections.map(s=>s.profile.length):[])]);
    need(columns.length<=128,'profile correspondence exceeds 128 columns');
    return columns;
  }

  function create(raw) {
    if (sources.has(raw)) return raw;
    need(fields(raw,['format','version','kind','id','sections','sides','profile','closed','caps','capMaterial',
      'pose','origin','loops','profileCreases','attachments']) && raw.format===format && raw.version===1 &&
      names.includes(raw.kind) && name(raw.id) && Array.isArray(raw.sections) &&
      raw.sections.length>=2 && raw.sections.length<=256,'expected a version 1 sweep, loft, or revolve source');
    const {kind,id, capMaterial, sides=kind==='loft' ? 0 : 32, closed=false, caps=kind!=='revolve'&&!closed}=raw;
    need(typeof closed==='boolean' && (kind==='sweep' || !closed) && typeof caps==='boolean' &&
      (!(closed || kind==='revolve') || !caps) && (capMaterial===undefined || caps && name(capMaterial)) &&
      Number.isSafeInteger(sides) && (sides>=3 && sides<=128 || kind==='loft' && sides===0),'invalid sampling or cap settings');
    need((kind==='sweep' || raw.profile===undefined) && (kind==='loft' || raw.pose===undefined) &&
      (kind==='revolve' || raw.origin===undefined && raw.loops===undefined),'source fields must match the generator');
    const sections=Array.from(raw.sections,row=>section(row,kind)), byId=new Map(sections.map(row=>[row.id,row]));
    need(byId.size===sections.length && (!closed || sections.length>=3),'section IDs must be unique and a loop needs three rings');
    if (kind==='loft') {
      need(sections.every((row,i)=>i===0 || row.y-sections[i-1].y>epsilon),'loft elevations must increase');
      const sign=Math.sign(area(sections[0].profile));
      need(sections.every(row=>Math.sign(area(row.profile))===sign),'loft profiles need matching winding');
      for (const {profile} of sections) checkProfiles([profile]);
    }
    if (kind==='sweep')
      need(I.distinctStations(sections.map(row=>point(row.position)),closed),'sweep stations need distinct adjacent positions');
    const columns=sectionColumns(kind,sections,sides);
    const profileCreases=raw.profileCreases ?? [];
    need(Array.isArray(profileCreases) && Array.from(profileCreases).every(x=>Number.isInteger(x)&&x>=0&&x<columns.length) &&
      new Set(profileCreases).size===profileCreases.length,'profile crease columns must be distinct and in range');
    const source={format,version:1,id,kind,sides,closed,caps,sections,profileCreases:I.creaseOrder(profileCreases).map(i=>profileCreases[i]),
      ...(capMaterial!==undefined && {capMaterial})};
    let chains, contourSignature;
    if (kind==='sweep') source.profile=shape(raw.profile ?? {});
    else if (kind==='loft' && raw.pose!==undefined) {
      need(fields(raw.pose,['position','rotation','scale']),'invalid loft pose settings');
      load('KIT.procedural.transforms.local')(raw.pose);
      source.pose=copyPose(raw.pose);
    }
    if (kind==='revolve') {
      const origin=raw.origin ?? [0,0,0], loops=raw.loops;
      need(vec(origin,3) && Array.isArray(loops) && loops.length>=1 && loops.length<=16 &&
        Array.from(loops).every(loop=>Array.isArray(loop)&&loop.length>=3),'revolve needs an origin and 1–16 closed meridians');
      const used=loops.flat();
      need(used.length===sections.length && new Set(used).size===used.length &&
        used.every(id=>byId.has(id)),'revolve meridians must name each section exactly once');
      const profiles=loops.map(loop=>polygon(loop.map(id=>{
        const {radius,y}=byId.get(id);
        return [radius,y];
      })));
      checkProfiles(profiles);
      const layout=I.meridians(profiles.map(path=>path.map(uv)));
      contourSignature=layout.map(({sign,depth})=>[sign,depth]);
      chains=layout.map(({reverse,lo,hi},i)=>({ids:loops[i],closed:true,reverse,lo,hi}));
      source.origin=origin.slice();
      source.loops=loops.map(loop=>loop.slice());
    } else {
      chains=[{ids:sections.map(row=>row.id),closed,...I.straightChain(caps,kind==='loft'?area(sections[0].profile):0)}];
    }
    const anchors=raw.attachments??[], attachmentIds=new Set();
    need(Array.isArray(anchors) && anchors.length<=4096,'too many section attachments');
    source.attachments=Array.from(anchors,row=>{
      need(fields(row,['id','section','u']) && name(row.id) && !attachmentIds.has(row.id) &&
        byId.has(row.section) && unit(row.u),'invalid or duplicate section attachment');
      attachmentIds.add(row.id);
      return {id:row.id,section:row.section,u:row.u};
    });
    freezeSource(source);
    sources.set(source,{byId,columns,chains,contourSignature});
    return source;
  }

  function checkProfiles(profiles) {
    const error=I.checkContours(profiles.map(path=>path.map(uv)));
    need(error!==1,'a profile edge collapsed');
    need(error!==2,'profile contours cross or touch');
  }

  function revision(input) {
    const src=create(input);
    if (!revisions.has(src)) {
      const text=JSON.stringify(src);
      let digest={first:2166136261,second:0x9e3779b9};
      for(let start=0;start<text.length;start+=4096){
        const units=text.slice(start,start+4096).split('').map(c=>c.charCodeAt(0));
        digest=I.sectionDigest(units,digest);
      }
      revisions.set(src,[text.length,digest.first,digest.second].map(n=>n.toString(36)).join('-'));
    }
    return revisions.get(src);
  }

  function ring(src,row,columns) {
    const posed=src.pose && P.transforms.local(src.pose);
    const pole=src.kind==='revolve' && row.radius===0;
    let positions;
    if(src.kind==='sweep'){
      const shape={...src.profile,w:row.w,h:row.h};
      positions=I.sweptSection(point(row.position),point(row.right),point(row.up),row.roll,shape,columns).map(xyz);
    }else if(src.kind==='loft'){
      positions=I.loftRing(row.profile.map(uv),columns,row.y,row.center,row.scale,row.roll);
      if(posed)positions=positions.map(p=>P.transforms.point(posed,p));
    }else positions=I.turnedRing(point(src.origin),row.radius,row.y,columns).map(xyz);
    // Normalize generated coordinates before deriving a mesh revision. Browser and
    // Node math libraries can differ in the last bits of rotated profile samples.
    return {pole,vertices:positions.map((position,i)=>({
      id:vertexId(row.id,i),position:position.map(n=>{
        const rounded=Number(n.toFixed(9));
        return rounded===0 ? 0 : rounded;
      })
    }))};
  }

  function sample(src,mesh,{section,u}) {
    const {columns,byId}=sources.get(src);
    need(byId.has(section) && unit(u),'attachment needs a section and a unit perimeter position');
    const vertices=mesh instanceof Map ? mesh : new Map(mesh.vertices.map(row=>[row.id,row.position]));
    if (src.kind==='revolve' && byId.get(section).radius===0) {
      const key=vertexId(section,0);
      need(vertices.has(key),'attachment section no longer has its pole or ring');
      return {section,u,p:vertices.get(key),vertices:[key],weights:[1]};
    }
    const {first,second,t:fraction,weights}=I.segment(columns,columns.length,u);
    const keys=[vertexId(section,first),vertexId(section,second)];
    need(keys.every(id=>vertices.has(id)),'attachment section no longer has its ring');
    return {section,u,p:xyz(I.anchorPosition(...keys.map(key=>point(vertices.get(key))),fraction)),vertices:keys,weights};
  }

  function layout(src) {
    const meta=sources.get(src), {columns,byId,chains}=meta, n=columns.length;
    const rings=new Map(src.sections.map(row=>[row.id,ring(src,row,columns)]));
    const faceOwners=new Map(), rimSections=new Set();
    const edges=new Map(),faces=[];
    const creases=columns.map((_,i)=>src.profileCreases.includes(i));
    function edge(a,b,{from,to,seam,crease}) {
      const first=vertexId(a,from),last=vertexId(b,to),id=edgeId(first,last);
      edges.set(id,{id,vertices:[first,last],...edges.get(id),
        ...(seam&&{uvSeam:true}),...(crease&&{crease,smooth:false})});
    }
    const mirror=!!src.pose && I.determinant(axes(P.transforms.local(src.pose).R))<0;
    for(const {ids,closed,reverse,lo,hi} of chains){
      const stations=ids.map(id=>({pole:rings.get(id).pole,crease:byId.get(id).crease}));
      const layout=I.sectionLayout(stations,closed,src.caps,reverse,mirror,lo,hi);
      function face(id,owner,material,items){
        const corners=items.map(({row,column,uv})=>{
          const vertex=vertexId(ids[row],column);
          return {id:id+'/'+vertex,vertex,uv};
        });
        faces.push({id,material,corners});
        faceOwners.set(id,owner);
      }
      for(const band of layout.bands){
        const a=ids[band.a],b=ids[band.b],material=byId.get(a).material;
        const strip=I.bandStrip(band,columns,creases,src.kind==='loft');
        for(const {column,part,corners} of strip.tiles)
          face('band/'+a+'/'+column+part,a,material,corners);
        for(const seam of strip.edges)edge(a,b,seam);
      }
      for(const end of layout.ends){
        const key=ids[end.row],id='cap/'+key;
        face(id,id,src.capMaterial??byId.get(key).material,I.capCorners(end,columns));
        rimSections.add(key);
      }
      for(const rim of layout.rims){
        const key=ids[rim.row];
        for(const seam of I.rimEdges(rim,n))edge(key,key,seam);
      }
    }
    need(faces.length>0,'the source produced no side or cap faces');
    const mesh=Topology.create({id:src.id,vertices:[...rings.values()].flatMap(row=>row.vertices),faces,edges:[...edges.values()],
      shading:{smooth:true,weighting:'area-angle'}});
    return {mesh,faceOwners,rimSections};
  }

  function result(src,mesh) {
    const {columns}=sources.get(src), vertex=new Map(mesh.vertices.map(row=>[row.id,row.position]));
    return P.data.freeze({source:src,mesh,report:{revision:revision(src),meshRevision:Topology.revision(mesh),
      columns:columns.length,sections:src.sections.map(({id,material,crease,radius})=>({id,material,crease,
        vertices:(radius===0 ? [0] : columns).map((_,i)=>vertexId(id,i))})),
      attachments:src.attachments.map(row=>({id:row.id,...sample(src,vertex,row)}))}});
  }

  function compile(input) {
    const src=create(input);
    if (!generated.has(src)) {
      const {mesh,faceOwners,rimSections}=layout(src);
      generated.set(src,{mesh,faceOwners,rimSections});
    }
    return result(src,generated.get(src).mesh);
  }

  function plan(input, request, { mesh:authored } = {}) {
    const before=compile(input), src=before.source, beforeState=sources.get(src);
    need(fields(request,['revision','meshRevision','sections']) && Array.isArray(request.sections) &&
      request.sections.length>=1 && request.sections.length<=256,'edit one or more existing sections');
    const old=authored===undefined ? before.mesh : Topology.create(authored);
    need(old.id===before.mesh.id,'editable mesh ID must match its generated source');
    need(request.revision===undefined || before.report.revision===request.revision,'source revision changed');
    need(request.meshRevision===undefined || Topology.revision(old)===request.meshRevision,'editable mesh revision changed');
    const edits=new Map();
    for (const row of request.sections) {
      const from=beforeState.byId.get(row?.id);
      need(from && !edits.has(row.id) && fields(row,['id',...common,...sectionFields[src.kind]]) &&
        Object.keys(row).length>1,'choose a distinct retained section with editable fields');
      if (row.profile!==undefined)
        need(Array.isArray(row.profile) && row.profile.length===from.profile.length &&
          Array.from(row.profile).every(p=>vec(p,2)) && Math.sign(area(row.profile))===Math.sign(area(from.profile)),
          'local loft edits must keep profile count and winding');
      if (row.radius!==undefined) need((row.radius===0)===(from.radius===0),'local revolve edits must retain axis poles');
      edits.set(row.id,{...from,...row});
    }
    const candidate=create({...src,sections:src.sections.map(row=>edits.get(row.id)??row)});
    const next=sources.get(candidate);
    need(same(beforeState.contourSignature,next.contourSignature),'local revolve edits must retain meridian winding and nesting');
    const expected=new Map(before.mesh.vertices.map(row=>[row.id,row]));
    const vertices=new Map(old.vertices.map(row=>[row.id,row]));
    const faces=new Map(old.faces.map(row=>[row.id,row]));
    const baseFaces=new Map(before.mesh.faces.map(row=>[row.id,row]));
    const edges=new Map(old.edges.map(row=>[row.id,row]));
    const {faceOwners,rimSections}=generated.get(src), patch={vertices:[],faces:[],edges:[]};
    const changedSections=[], dirtyFaces=new Set(), changedVertices=new Set(), creaseVertices=new Set();
    for (const id of edits.keys()) {
      const a=beforeState.byId.get(id), b=next.byId.get(id);
      if (same(a,b)) continue;
      changedSections.push(id);
      for (const {id:vertex,position} of ring(candidate,b,next.columns).vertices) {
        const base=expected.get(vertex), actual=vertices.get(vertex);
        need(actual,'missing editable ring vertex '+vertex);
        if (same(position,base.position)) continue;
        const changed=same(base.position,actual.position) ? position : xyz(I.movedVertex(point(actual.position),point(position),point(base.position)));
        patch.vertices.push({id:vertex,position:changed});
        changedVertices.add(vertex);
      }
      if (a.crease!==b.crease && !rimSections.has(id) && b.radius!==0)
        for (let i=0;i<next.columns.length;i++) {
          const key=edgeId(vertexId(id,i),vertexId(id,(i+1)%next.columns.length));
          need(edges.has(key),'missing editable crease edge '+key);
          patch.edges.push({id:key,smooth:b.crease ? false : null,crease:b.crease || null});
          for (const vertex of edges.get(key).vertices) creaseVertices.add(vertex);
        }
    }
    for (const [id,owner] of faceOwners) {
      const cap=owner.startsWith('cap/'), section=cap ? owner.slice(4) : owner;
      const base=baseFaces.get(id), face=faces.get(id), material=next.byId.get(section).material;
      const dirty=base.corners.some(row=>changedVertices.has(row.vertex));
      const rebinding=!(cap&&src.capMaterial) && material!==beforeState.byId.get(section).material;
      if (!dirty && !rebinding && !base.corners.some(row=>creaseVertices.has(row.vertex))) continue;
      need(face && same(base.corners.map(row=>row.vertex),face.corners.map(row=>row.vertex)),
        'affected generated face changed connectivity '+id);
      if (rebinding) patch.faces.push({...face,material});
      dirtyFaces.add(id);
    }
    const mesh=Object.values(patch).some(rows=>rows.length) ? Topology.edit(old,patch) : old;
    if (old===before.mesh) generated.set(candidate,{mesh,faceOwners,rimSections});
    const output=result(candidate,mesh), prior=old===before.mesh ? before : result(src,old);
    return P.data.freeze({...output,patch,report:{...output.report,inputRevision:before.report.revision,inputMeshRevision:prior.report.meshRevision,
      changedSections,dirtyFaces:[...dirtyFaces],reusedFaces:old.faces.length-dirtyFaces.size,
      changedVertices:[...changedVertices],changedCreases:patch.edges.map(row=>row.id),
      attachments:output.report.attachments.map((row,i)=>({...row,before:prior.report.attachments[i].p,
        displacement:distance(row.p,prior.report.attachments[i].p)}))}});
  }

  function sweep(path, profile={}, options={}) {
    const points=(Array.isArray(path) ? path : path?.points);
    need(Array.isArray(points) && points.length>=2 && points.length<=257 &&
      Array.from(points).every(p=>vec(p,3)),'sweep mesh needs 2–256 sections, plus an optional repeated seam');
    const {id='sweep', sections:authored, up, material='default', closed=path?.closed ??
      (points.length>3 && distance(points[0],points.at(-1))<epsilon), ...settings}=options;
    const repeated=closed && distance(points[0],points.at(-1))<epsilon;
    const frames=K.curve.frames(closed && !repeated ? [...points,points[0]] : points,up,closed);
    const rings=closed ? frames.slice(0,-1) : frames;
    need(authored===undefined || Array.isArray(authored)&&authored.length===rings.length,'section settings must match sweep rings');
    const {w=.1,h=.02,twist=0,...profileOptions}=profile;
    const at=(value,t)=>typeof value==='function' ? value(t) : value;
    const sections=rings.map(({p,B,N,t},i)=>({id:'section-'+i,material,w:at(w,t),h:at(h,t),roll:I.roll(+at(twist,t),t),
      ...authored?.[i],position:p,right:B,up:N}));
    return compile({format,version:1,id,kind:'sweep',sections,closed,profile:profileOptions,...settings});
  }

  function loft(sections, options={}) {
    const {id='loft',material='default',...settings}=options;
    need(Array.isArray(sections),'loft needs a list of polygon sections');
    return compile({format,version:1,id,kind:'loft',sections:sections.map((row,i)=>({id:'section-'+i,material,...row})),...settings});
  }

  function revolve(outline,origin=[0,0,0],options={}) {
    const {id='revolve',material='default',sections:authored,...settings}=options;
    need(Array.isArray(outline) && Array.from(outline).every(loop=>Array.isArray(loop) &&
      Array.from(loop).every(p=>vec(p,2))),'revolve needs closed loops of radius and height pairs');
    need(authored===undefined || Array.isArray(authored) && authored.length===outline.length,
      'section settings must match the meridians');
    const rings=outline.map((loop,i)=>{
      const points=loop.length>1 && same(loop[0],loop.at(-1)) ? loop.slice(0,-1) : loop;
      need(!authored || Array.isArray(authored[i])&&authored[i].length===points.length,'section settings must match meridian rings');
      return points.map(([radius,y],j)=>({id:'section-'+i+'-'+j,material,...authored?.[i]?.[j],radius,y}));
    });
    return compile({format,version:1,id,kind:'revolve',origin,sections:rings.flat(),loops:rings.map(loop=>loop.map(row=>row.id)),...settings});
  }

  return Object.freeze({format,create,compile,plan,revision,sweep,loft,revolve,
    anchor:(input,location,{mesh}={})=>{
      const src=create(input);
      return sample(src,mesh ? Topology.create(mesh) : compile(src).mesh,location);
    }});
}
