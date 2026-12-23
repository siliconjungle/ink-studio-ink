import {freeze,json} from './portfield-data.mjs';
import {xyz,array} from './portfield-sample.mjs';
import {numberValue} from './numeric-values.mjs';

export function installAttributes({ink,load,provide}){
  const I=ink('portfield_attributes');
  const V={dist:(a,b)=>numberValue(I.distance(xyz(a),xyz(b)))};
  const geometry={topology:mesh=>load('KIT.procedural.geometry.topology')(mesh)};
  const topology=()=>load('KIT.meshTopology');
  const domains = Object.freeze(['vertex', 'face', 'edge', 'corner', 'point', 'curve', 'curve-control', 'instance', 'splat']);
  const meshDomains = ['vertex', 'face', 'corner', 'edge'];
  const format = 'ink-studio/geometry-attributes';
  const order = (a,b) => a < b ? -1 : a > b ? 1 : 0;
  const sizes={number:1,label:1,vec2:2,vec3:3,vec4:4};
  const sizeOf=type=>Object.hasOwn(sizes,type) ? sizes[type] : 0;
  const validId = value => typeof value==='string' && value.trim().length>0 || Number.isSafeInteger(value)&&value>=0;
  const point = p => Array.isArray(p) && p.length === 3 && p.every(Number.isFinite);
  const position = value => Array.isArray(value) ? value : value?.point || value?.at || value?.position;

  function table(domain, entities, specifications = {}, {allowMissing=false}={}) {
    if (!domains.includes(domain) || !Array.isArray(entities) || entities.length > 250000 || !Array.from(entities).every(e => point(position(e))))
      throw new TypeError('Attribute tables need a recognized domain with finite positions');
    const channels = new Map();
    for (const [name, spec] of Object.entries(specifications)) {
      const { type = 'label', values, interpolation = type==='label' ? 'dominant' : 'linear', missing=[] } = spec;
      const size = sizeOf(type);
      if (!name || ['__proto__','constructor','prototype'].includes(name) || !size ||
          !['linear','dominant','constant'].includes(interpolation) || type==='label'&&interpolation==='linear' ||
          (!Array.isArray(values) && !ArrayBuffer.isView(values)) || values.length !== entities.length * size ||
          !Array.isArray(missing)||new Set(missing).size!==missing.length||
          !Array.from(missing).every(i=>Number.isSafeInteger(i)&&i>=0&&i<entities.length))
        throw new RangeError('Invalid attribute channel ' + name);
      const validate = type === 'label' ? v => v === null || typeof v === 'string' || typeof v === 'boolean' || Number.isFinite(v) : Number.isFinite;
      const rows=Array.from(values);
      for(let i=0;i<rows.length;i+=size) {
        const value=rows.slice(i,i+size);
        if (!value.every(validate) && !(allowMissing && value.every(v=>v===null)))
          throw new RangeError('Invalid values for attribute channel ' + name);
      }
      channels.set(name, { type, size, interpolation, values: rows, missing:new Set(missing) });
    }
    const points = entities.map(value => position(value).slice());
    function read(index) {
      if (!Number.isSafeInteger(index) || index < 0 || index >= points.length) throw new RangeError('Unknown attribute sample');
      return Object.fromEntries([...channels].flatMap(([name, item]) => {
        const value=at(item,index);
        return value===undefined ? [] : [[name,value]];
      }));
    }
    return { domain, entities: entities.slice(), points, channels, read };
  }

  function at({type,size,values,missing},index) {
    if (missing.has(index)) return;
    const value=values[index*size];
    return value===null&&type!=='label' ? undefined : size===1 ? value : values.slice(index*size,(index+1)*size);
  }

  // Labels use the same tie order as the incoming barycentric or lineage list.
  function blend(channel,indices,weights) {
    const w=indices.map((_,i)=>+weights[i]),keys=new Map();
    const values=indices.map((index,k)=>w[k]>1e-10?at(channel,index):undefined);
    const ids=values.map(value=>{
      if(value===undefined)return 0;
      const key=channel.interpolation==='constant'?JSON.stringify(value):1;
      if(!keys.has(key))keys.set(key,keys.size+1);
      return keys.get(key);
    });
    const q=I.selectRows(w,ids);
    if(!q.valid||!q.count)return;
    if(q.count===1)return values[q.first];
    if(channel.interpolation==='constant')return q.constant?values[q.first]:undefined;
    if(channel.interpolation==='dominant')return values[q.strong];
    const rows=values.map(value=>value===undefined?[]:channel.size===1?[+value]:Array.from(value,Number));
    const result=I.linear(rows,w,channel.size,q.total).map(numberValue);
    return channel.size===1?result[0]:result;
  }

  function asset(domain,entities,channels = {}) {
    const definitions=Object.fromEntries(Object.entries(channels).map(([name,spec])=>{
      if(spec.values!==undefined)return [name,spec];
      const size=sizeOf(spec.type??'label'), missing=[];
      if(!size||!Array.isArray(entities)||entities.length>250000)throw new RangeError('Invalid channel '+name);
      const values=entities.flatMap((row,i)=>{
        const fields=row?.attributes;
        if(!Object.hasOwn(fields??{},name)) {
          missing.push(i);
          return Array(size).fill(null);
        }
        const value=fields[name];
        if(size===1&&!Array.isArray(value))return [value];
        if(size>1&&Array.isArray(value)&&value.length===size)return value;
        throw new RangeError('Attribute '+name+' needs the declared shape');
      });
      return [name,{...spec,values,missing}];
    }));
    const source=table(domain,entities,definitions,{allowMissing:true}), ids=new Set();
    const rows=source.entities.map((row,i)=>{
      const id=row.id??i;
      if(!validId(id)||ids.has(id))throw new RangeError('Attribute assets need stable, distinct element IDs');
      ids.add(id);
      return {id,point:source.points[i],...(row.source&&{source:json(row.source)})};
    });
    const specifications=Object.fromEntries([...source.channels].map(([name,{type,interpolation,values,missing}])=>
      [name,{type,interpolation,values,...(missing.size&&{missing:[...missing].sort((a,b)=>a-b)})}]));
    return freeze({format,version:1,domain,entities:rows,channels:specifications});
  }

  function open(source) {
    if(source?.format!==format||source.version!==1||!source.channels)
      throw new TypeError('Use a version 1 geometry attribute asset');
    const result=table(source.domain,source.entities,source.channels,{allowMissing:true});
    if(!result.entities.every(row=>validId(row?.id))||new Set(result.entities.map(row=>row.id)).size!==result.entities.length)
      throw new RangeError('Attribute assets need stable, distinct element IDs');
    return result;
  }

  function nearestRows(source) {
    if (!source || !Array.isArray(source.points) || typeof source.read !== 'function')
      throw new TypeError('Expected a captured attribute table');
    const { points } = source;
    const search=ink('portfield_search'),tree=search.build(points.map(xyz));
    return { sample(p, accept) {
      if (!point(p)) throw new TypeError('Attribute queries need a finite XYZ point');
      let state=search.start(tree.length),accepted=false;
      const data=points.map(xyz);
      do {
        state=search.query(data,tree,xyz(p),state,!!accept,accepted);
        if(state.ask){
          accepted=!!accept(state.candidate);
          if(!accepted)state.distance=numberValue(state.distance);
        }
      } while(state.ask);
      const {id:index,distance}=state;
      return index===tree.length ? null : {point:points[index].slice(),distance:numberValue(distance),
        sourceId: source.entities[index]?.id ?? index, values: source.read(index) };
    } };
  }

  function meshLayout(mesh,edgeData=false) {
    const binding=topology().sourceDocument(mesh);
    const retained=binding??(mesh?.format==='ink-studio/mesh-topology' && topology().create(mesh));
    const render=binding || Number.isSafeInteger(mesh?.vertices)&&Number.isSafeInteger(mesh?.triangles) ?
      load('KIT.sceneMeshes.geometry')(mesh) : null;
    const posed=new Map();
    if(binding) for(let i=0;i<mesh.vertices;i++)
      posed.set(topology().sourceVertex(mesh,i),Array.from(render.positions.subarray(i*3,i*3+3)));
    const native=retained ? null : geometry.topology(render??mesh);
    const positions=retained ? retained.vertices.map(row=>posed.get(row.id)??row.position) : native.points;
    const vertex=positions.map((point,i)=>({id:retained ? retained.vertices[i].id : i,point}));
    const vslots=new Map(vertex.map(({id},i)=>[id,i]));
    const rings=retained ? retained.faces.map(face=>face.corners.map(row=>vslots.get(row.vertex))) : native.faces;
    const initial=edgeData&&retained?retained.edges.map(row=>row.vertices.map(id=>vslots.get(id))):[];
    const layout=ink('portfield_topology').layout(positions.map(xyz),rings,initial,edgeData,!retained);
    const face=layout.faces.map(({point},i)=>({id:retained?retained.faces[i].id:i,point:array(point)}));
    const fslots=new Map(face.map(({id},i)=>[id,i])),corner=[],cslots=new Map();
    const edge=layout.edges.map(({lo,hi,point},i)=>{
      const row=retained?.edges?.[i];
      return {id:row?.id??'edge/'+lo+'/'+hi,point:array(point),vertices:row?row.vertices.slice():[lo,hi]};
    });
    const eRows=layout.faces.map(({corners,boundary},f)=>{
      const ring=rings[f];
      corners.forEach((slot,i)=>{
        const id=retained?retained.faces[f].corners[i].id:'corner/'+f+'/'+i;
        cslots.set(id,slot);
        corner[slot]={id,point:positions[ring[i]],face:face[f].id,vertex:vertex[ring[i]].id};
      });
      return boundary.map((index,i)=>({index,a:positions[ring[i]],b:positions[ring[(i+1)%ring.length]]}));
    });
    function triangleRows() {
      if(retained) return topology().triangulate(retained).triangleSources.map(row=>{
        const corners=row.corners.map(id=>cslots.get(id));
        return {f:fslots.get(row.face),corners,vertices:corners.map(i=>vslots.get(corner[i].vertex))};
      });
      return layout.triangles;
    }
    return {positions,entities:{vertex,face,corner,edge},boundaries:eRows,triangleRows};
  }

  function meshSampler(mesh, { vertex, face, edge, corner, maxDistance = Infinity, edgeMaxDistance = Infinity } = {}) {
    if (!(maxDistance>=0) || !(edgeMaxDistance>=0)) throw new RangeError('Invalid mesh sampling distance');
    const layout=meshLayout(mesh,edge!==undefined);
    const declarations={vertex,face,edge,corner}, tables={};
    for(const domain of meshDomains) {
      const source=declarations[domain];
      if(source===undefined) continue;
      const entities=layout.entities[domain];
      if(source.format===format) {
        const captured=open(source), byId=new Map(captured.entities.map(({id},i)=>[id,i]));
        if(captured.domain!==domain) throw new RangeError('Attribute asset belongs to a different mesh domain');
        const channels=Object.fromEntries([...captured.channels].map(([name,item])=>{
          const missing=[];
          const values=entities.flatMap(({id},i)=>{
            const value=byId.has(id) ? at(item,byId.get(id)) : undefined;
            if(value!==undefined)return [].concat(value);
            missing.push(i);
            return Array(item.size).fill(null);
          });
          return [name,{type:item.type,interpolation:item.interpolation,values,missing}];
        }));
        tables[domain]=table(domain,entities,channels,{allowMissing:true});
      } else tables[domain]=table(domain,entities,source);
    }
    const triangles=layout.triangleRows(),B=ink('portfield_bvh');
    const tree=B.build(layout.positions.map(xyz),triangles);
    const slots=rows=>new Map(rows.map(({id},i)=>[id,i+1]));
    const faces=slots(layout.entities.face),edges=slots(layout.entities.edge);
    const addresses=layout.boundaries.map(rows=>rows.map(row=>row.index));
    const addressSlot=(slots,key)=>key===undefined?0:slots.get(key)??slots.size+1;
    function sample(p, address = {}) {
      if (!point(p)) throw new TypeError('Attribute queries need a finite XYZ point');
      if (address?.domain!==undefined&&!meshDomains.includes(address.domain))
        throw new RangeError('Choose a source mesh attribute domain');
      const hit=B.closest(tree,{p:xyz(p),face:addressSlot(faces,address.face),edge:addressSlot(edges,address.edge),
        faces:address.edge===undefined?[]:addresses},+maxDistance);
      if(!hit.valid)return null;
      const t=triangles[hit.id],weights=array(hit.weights),at=array(hit.point);
      const channels=(domain,indices,w)=>Object.fromEntries([...(tables[domain]?.channels??[])].flatMap(([name,data])=>{
        const value=blend(data,indices,w);
        return value===undefined ? [] : [[name,value]];
      }));
      let boundary;
      if(tables.edge) for(const row of layout.boundaries[t.f]) {
        const {index,a,b}=row, id=layout.entities.edge[index].id;
        if(address.edge!==undefined&&address.edge!==id)continue;
        const {valid,t:parameter,d:distance}=I.edge(xyz(a),xyz(b),xyz(at));
        if(!valid)continue;
        if(distance>edgeMaxDistance)continue;
        if(!boundary||distance<boundary.distance||distance===boundary.distance&&order(id,boundary.id)<0)
          boundary={id,index,distance,parameter};
      }
      const domains={
        vertex:channels('vertex',t.vertices,weights),
        face:channels('face',[t.f],[1]),
        corner:channels('corner',t.corners,weights),
        edge:boundary ? channels('edge',[boundary.index],[1]) : {}
      };
      const sourceId=layout.entities.face[t.f].id;
      return {point:at,normal:array(hit.normal),sourceId,distance:numberValue(hit.d),weights,
        values:address.domain ? domains[address.domain] : Object.assign({},...Object.values(domains)),
        ...((corner!==undefined||edge!==undefined)&&{source:{face:sourceId,corners:t.corners.map(i=>layout.entities.corner[i].id),
          ...(boundary&&{edge:boundary.id,edgeDistance:boundary.distance})}})
      };
    }
    return {sample,sampleAddress:sample};
  }

  function sdfSampler(field, channels, { interval = .012, steps = 6, reach = 2 } = {}) {
    const sdf = typeof field === 'function' ? field : field?.sdf?.bind(field) || field?.sd?.bind(field);
    if (typeof sdf !== 'function' || !Number.isFinite(interval) || interval <= 0 || !Number.isFinite(reach) || reach < 0 ||
        !Number.isSafeInteger(steps) || steps < 1 || steps > 32 || (channels !== undefined && typeof channels !== 'function'))
      throw new TypeError('Invalid SDF attribute sampler');
    return {
      sample(query) {
        if (!point(query)) throw new TypeError('Attribute queries need a finite XYZ point');
        let at = query.slice(), normal = [0, 0, 0];
        for (let i = 0; i < steps; i++) {
          const distance = sdf(...at);
          if (!Number.isFinite(distance) || V.dist(at, query) > reach) return null;
          const derivative = at.map((_, axis) => {
            const a = at.slice(), b = at.slice();
            a[axis] += interval;
            b[axis] -= interval;
            return numberValue(I.derivative(+sdf(...a),+sdf(...b),interval));
          });
          const step=I.advance(xyz(at),xyz(derivative),distance,interval);
          if(!step.valid)return null;
          normal=array(step.normal);
          if(step.done)break;
          at=array(step.p);
        }
        const distance = V.dist(at, query);
        if (distance > reach || Math.abs(sdf(...at)) > interval) return null;
        return { point: at, normal, distance, values: channels?.(at, normal, field) || {} };
      }
    };
  }

  function carrierSampler(carrier, channels) {
    if (typeof carrier?.closest !== 'function' || (channels !== undefined && typeof channels !== 'function'))
      throw new TypeError('Expected a sampled carrier and optional attribute function');
    return { sample(p) {
      if (!point(p)) throw new TypeError('Attribute queries need a finite XYZ point');
      const hit = carrier.closest(p), at = position(hit) || hit?.p;
      if (!point(at)) return null;
      return { point: at, normal: hit.normal || hit.n, distance: V.dist(p, at), sourceId: hit.id || carrier.id,
        values: channels?.(hit, carrier) || {} };
    } };
  }

  function transfer(source, domain, entities, { maxDistance = Infinity, fallback = {}, sourceDomain } = {}) {
    if (typeof source?.sample !== 'function' || !domains.includes(domain) || !Array.isArray(entities) ||
        entities.length > 250000 || !(maxDistance >= 0))
      throw new TypeError('Attribute transfer needs a source sampler and a bounded target domain');
    return entities.map((entity, index) => {
      const at = position(entity);
      if (!point(at)) throw new TypeError('Target position must be finite');
      const candidate=entity.source;
      const address=source.sampleAddress&&candidate&&typeof candidate==='object'&&!Array.isArray(candidate) ? candidate : undefined;
      if (sourceDomain!==undefined&&!source.sampleAddress)
        throw new RangeError('This attribute sampler cannot resolve an explicit source domain');
      const hit=address!==undefined||sourceDomain!==undefined ?
        source.sampleAddress(at,{...address,...(sourceDomain!==undefined&&{domain:sourceDomain})}) : source.sample(at);
      const match = hit && I.match(+hit.distance,+maxDistance);
      return { domain, id: entity.id ?? index, point: at.slice(), sourceId: match ? hit.sourceId ?? null : null,
        attributes: match ? { ...fallback, ...hit.values } : { ...fallback }, ...(match&&hit.source&&{source:hit.source}) };
    });
  }

  function paths(source, curves, options) {
    if (!Array.isArray(curves) || curves.length > 10000) throw new RangeError('Expected a bounded list of paths');
    let nodes = 0;
    return curves.map((curve, index) => {
      const id = curve.id ?? index, points = Array.isArray(curve) ? curve : curve.points;
      if (!Array.isArray(points) || (nodes += points.length) > 250000) throw new RangeError('Path attribute budget exceeded');
      const samples = transfer(source, 'curve', points.map((p, i) => ({ point: position(p), id: String(id) + '/' + i })), options);
      return { id, points: samples.map(sample => sample.point), samples };
    });
  }

  function entities(domain,source) {
    if(meshDomains.includes(domain)) return meshLayout(source,domain==='edge').entities[domain];
    if(domain==='curve-control') return load('KIT.curve.retained.create')(source).splines.flatMap(row=>
      row.points.map(({id,position})=>({id,point:position.slice()})));
    if(domain==='splat') {
      const stable=load('SplatProvenance.identities')(source);
      return Array.from({length:source.count},(_,i)=>{
        const id=stable.idAt(i);
        if(id===undefined) throw new RangeError('Stable splat attributes need an unambiguous ID on row '+i);
        return {id,point:Array.from(source.data.subarray(i*16,i*16+3))};
      });
    }
    throw new RangeError('No native elements for attribute domain '+domain);
  }

  function splats(world, source, {identity='slot',...options}={}) {
    if(identity!=='stable'&&identity!=='slot')throw new RangeError('Splat identity must be stable or slot');
    const rows=identity==='stable' ? entities('splat',world) : Array.from({ length: world.count }, (_, i) => ({
      id: i + 1, at: Array.from(world.data.subarray(i * 16, i * 16 + 3))
    }));
    return transfer(source, 'splat', rows, options);
  }

  const stable=(a,b)=>order(JSON.stringify(a.id),JSON.stringify(b.id));
  const record=row=>row&&Object.getPrototypeOf(row)===Object.prototype;
  const sum=rows=>numberValue(I.total(rows.map(r=>r.weight)));

  function contributors(rows) {
    if (!Array.isArray(rows)||rows.length>250000||!Array.from(rows).every(row=>record(row)&&validId(row.id)&&
      Number.isFinite(row.weight)&&row.weight>0)||new Set(rows.map(row=>row.id)).size!==rows.length)
      throw new RangeError('Attribute lineage needs distinct stable IDs and positive finite weights');
    const total=sum(rows);
    if (!Number.isFinite(total)) throw new RangeError('Attribute lineage weight total exceeds numeric precision');
    const weights=I.normalize(rows.map(r=>r.weight),total);
    return rows.map(({id},i)=>({id,weight:weights[i]})).sort(stable);
  }

  function remap(source,domain,entities,lineage=[],{retain=true}={}) {
    const input=open(source), target=asset(domain,entities);
    if (!Array.isArray(lineage)||lineage.length>250000||typeof retain!=='boolean')
      throw new RangeError('Attribute remap needs a bounded lineage and an optional retain flag');
    const mappings=new Map();
    for(const row of lineage) {
      if(!record(row)||!validId(row.id)||mappings.has(row.id)||row.reason!==undefined&&
        (typeof row.reason!=='string'||!row.reason||row.from?.length))
        throw new RangeError('Attribute lineage needs at most one mapping per target');
      mappings.set(row.id,{from:contributors(row.from),reason:row.reason});
    }
    const channels=Object.fromEntries([...input.channels].map(([id,row])=>[id,{
      type:row.type,interpolation:row.interpolation,values:[],missing:[]
    }]));
    const ids=[],slots=new Map();
    function intern(id){
      if(!slots.has(id))slots.set(id,ids.push(id)-1);
      return slots.get(id);
    }
    const origins=input.entities.map(row=>intern(row.id)),targets=target.entities.map(row=>intern(row.id));
    const maps=Array.from(mappings,([id,{from,reason=''}])=>({id:intern(id),reason,
      from:from.map(r=>({id:intern(r.id),weight:r.weight}))}));
    const specs=[...input.channels];
    const packed=specs.map(([,channel])=>{
      const mode=['linear','dominant','constant'].indexOf(channel.interpolation);
      const numbers=[],labels=new Map();
      const keys=origins.map((_,i)=>{
        const value=at(channel,i);
        if(!mode)numbers.push(value===undefined?[]:[].concat(value));
        if(value===undefined)return 0;
        if(mode!==2)return 1;
        const key=JSON.stringify(value);
        if(!labels.has(key))labels.set(key,labels.size+1);
        return labels.get(key);
      });
      return {keys,numbers,size:channel.size,mode};
    });
    const result=ink('portfield_remap').remap(origins,targets,maps,packed,ids.length,retain&&domain===input.domain);
    const issues=[];
    const rows=result.rows.map(({reason,missing,values,status,from},i)=>{
      const id=target.entities[i].id;
      if(reason)issues.push({id,reason,...(missing.length&&{sources:missing.map(key=>ids[key])})});
      specs.forEach(([name,channel],j)=>{
        const value=values[j],out=channels[name];
        if(!value||value.error){
          out.values.push(...Array(channel.size).fill(null));out.missing.push(i);
          if(value)issues.push({id,channel:name,reason:value.error===1?'missing-source-value':'constant-conflict'});
        }else out.values.push(...(value.numbers.length?value.numbers.map(numberValue):[].concat(at(channel,value.source))));
      });
      return {id,from:from.map(r=>({id:ids[r.id],weight:r.weight})),status:['unmapped','partial','mapped','retained'][status]};
    });
    return {asset:asset(domain,target.entities,channels),report:{format:'ink-studio/attribute-remap-report',version:1,
      from:input.domain,to:domain,rows,issues,unusedLineage:result.unused.map(key=>ids[key])}};
  }

  function links(raw,source,target,minConfidence) {
    if(!Array.isArray(raw?.groups))throw new TypeError('Attribute lineage needs topology correspondence groups');
    const result=new Map();
    for(const group of raw.groups) {
      if(!Array.isArray(group?.links))throw new TypeError('Invalid topology correspondence group');
      for(const row of group.links) {
        if(!source.has(row?.from)||!target.has(row.to)||!Number.isFinite(row.confidence)||row.confidence<0||row.confidence>1||
          typeof row.evidence?.method!=='string')throw new RangeError('Invalid topology correspondence link');
        if(row.confidence<minConfidence)continue;
        if(!result.has(row.to))result.set(row.to,[]);
        result.get(row.to).push(row);
      }
    }
    return result;
  }

  function meshLineage(domain,before,after,map,options={}) {
    const T=topology(), source=T.create(before), target=T.create(after);
    if(map?.format!=='ink-studio/topology-correspondence'||map.version!==1||
      map.before!==source.id||map.after!==target.id||map.beforeRevision!==T.revision(source)||map.afterRevision!==T.revision(target))
      throw new RangeError('Attribute lineage needs a map pinned to both topology revisions');
    const bounds=load('KIT.procedural.spatial.boxOf')(source.vertices.map(row=>row.position)), span=source.vertices.length ? V.dist(bounds.min,bounds.max) : 0;
    const {minConfidence=.5,maxDistance=map.projection?.maxDistance??Math.max(1e-8,span*1e-6),
      ambiguityDistance=maxDistance*1e-5,maxChecks=1000000}=options;
    if(!['edge','corner'].includes(domain)||!Number.isFinite(minConfidence)||minConfidence<=0||minConfidence>1||
      !Number.isFinite(maxDistance)||maxDistance<0||!Number.isFinite(ambiguityDistance)||ambiguityDistance<0||
      ambiguityDistance>maxDistance||!Number.isSafeInteger(maxChecks)||maxChecks<1||maxChecks>4000000)
      throw new RangeError('Choose edge or corner lineage with valid projection limits');
    if(domain==='edge') {
      const left=new Map(source.edges.map(row=>[row.id,row])), right=new Map(target.edges.map(row=>[row.id,row]));
      const refs=links(map.domains?.edges,left,right,minConfidence), vertices=new Map(source.vertices.map(row=>[row.id,row.position]));
      return target.edges.map(({id})=>{
        const ancestry=refs.get(id)??[];
        const from=ancestry.map(row=>({id:row.from,weight:I.edgeWeight(
          ...left.get(row.from).vertices.map(id=>xyz(vertices.get(id))),row.confidence)}));
        return {id,from,...(!from.length&&{reason:'unmapped-edge'})};
      });
    }
    const left=catalog(source), right=catalog(target);
    const faces=links(map.domains?.faces,left.faces,right.faces,minConfidence);
    const corners=links(map.domains?.corners,left.corners,right.corners,minConfidence);
    const faceIds=[...left.faces.keys()].sort(),cornerIds=[...left.corners.keys()].sort((a,b)=>order(JSON.stringify(a),JSON.stringify(b)));
    const faceSlots=new Map(faceIds.map((id,i)=>[id,i])),cornerSlots=new Map(cornerIds.map((id,i)=>[id,i]));
    const triangles=faceIds.map(id=>left.faces.get(id).triangles.map(({a,b,c,corners})=>
      ({a:xyz(a),b:xyz(b),c:xyz(c),ids:corners.map(id=>cornerSlots.get(id))})));
    const rows=[...right.corners.values()];
    const queries=rows.map(({id,face,vertex})=>({
      point:xyz(right.vertices.get(vertex).position),
      faces:(faces.get(face)??[]).map(link=>faceSlots.get(link.from)),
      links:(corners.get(id)??[]).map(link=>({id:cornerSlots.get(link.from),
        face:faceSlots.get(left.corners.get(link.from).face),
        exact:link.confidence===1&&!link.evidence.method.startsWith('projected-')}))
    }));
    const selections=ink('portfield_lineage').corners(queries,triangles,
      {distance:maxDistance,ambiguity:ambiguityDistance,checks:maxChecks});
    return selections.map(({from,reason},i)=>({id:rows[i].id,
      from:from.map(({id,weight})=>({id:cornerIds[id],weight})),...(reason&&{reason})}));
  }

  function flatten(steps) {
    const authored=new Set(),keys=new Set();
    const normalized=steps.map(({id,from})=>{
      if(!validId(id)||authored.has(id))throw new RangeError('Attribute lineage generated the same ID twice');
      const rows=contributors(from);
      authored.add(id);keys.add(id);
      for(const row of rows){
        if(row.id===id)throw new RangeError('Attribute lineage cannot create a cyclic source');
        keys.add(row.id);
      }
      return {id,from:rows};
    });
    const ids=[...keys].sort((a,b)=>order(JSON.stringify(a),JSON.stringify(b)));
    const slots=new Map(ids.map((id,i)=>[id,i]));
    const result=I.lineage(normalized.map(({id,from})=>({id:slots.get(id),
      from:from.map(row=>({id:slots.get(row.id),weight:row.weight}))})),ids.length);
    if(!result.valid)throw new RangeError('Attribute lineage needs distinct stable IDs and positive finite weights');
    return result.groups.map(({id,from})=>({id:ids[id],from:from.map(row=>({id:ids[row.id],weight:row.weight}))}));
  }

  function curveLineage(report) {
    if(!Array.isArray(report?.operations))throw new TypeError('Use a retained spline edit report');
    return flatten(report.operations.flatMap(row=>row.controls??[]));
  }

  function splatLineage(report) {
    if(!Array.isArray(report?.operations))throw new TypeError('Use a splat redistribution report');
    return flatten(report.operations.flatMap(row=>{
      if(row.op==='split'&&Array.isArray(row.children))return row.children.map(child=>({id:child.id,from:[{id:row.id,weight:1}]}));
      if(row.op==='merge'&&Array.isArray(row.from)&&Array.isArray(row.weights)&&row.from.length===row.weights.length)
        return [{id:row.id,from:row.from.map((id,i)=>({id,weight:row.weights[i]}))}];
      throw new RangeError('Attribute lineage needs a recorded splat split or weighted merge');
    }));
  }


  function catalog(doc){
    const vertices=new Map(doc.vertices.map(v=>[v.id,v])),corners=new Map(),faces=new Map();
    for(const f of doc.faces){
      faces.set(f.id,{triangles:[]});
      for(const c of f.corners)corners.set(c.id,{...c,face:f.id});
    }
    for(const {face,corners:ids} of topology().triangulate(doc).triangleSources){
      const [a,b,c]=ids.map(id=>vertices.get(corners.get(id).vertex).position);
      faces.get(face).triangles.push({a,b,c,corners:ids});
    }
    return {vertices,faces,corners};
  }
  const api={table,asset,open,blend,entities,nearest:nearestRows,mesh:meshSampler,
    sdf:sdfSampler,carrier:carrierSampler,transfer,paths,splats,remap,curveLineage,splatLineage,meshLineage};
  // Retained mesh decoding, revision checks and triangulation still depend on topology services.
  const partial=new Set(['mesh','entities','meshLineage']);
  for(const [key,fn] of Object.entries(api))provide('KIT.procedural.attributes.'+key,fn,{partial:partial.has(key)});
}
