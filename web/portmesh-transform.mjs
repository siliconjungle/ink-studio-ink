import {randomEdits} from './portmesh-random.mjs';
import {axes as matrix,point as pack,xyz} from './geometry-values.mjs';
import {frames,packFrame} from './portmesh-pivot.mjs';
import {record} from './portmesh-subdivision.mjs';
import {windingConflicts} from './portmesh-repair.mjs';

const rowMajor=({x,y,z})=>[xyz(x),xyz(y),xyz(z)];
const zero=pack([0,0,0]);
const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const name=value=>typeof value==='string'&&!!value.trim();
const index=rows=>new Map(rows.map(row=>[row.id,row]));
const cardinal=[[1,0,0],[0,1,0],[0,0,1]];

export function componentEdits(I,C,topology,docs,load,freeze,changes,fallback){
  const seeded=randomEdits(I,C,topology,freeze);
  const {transform,inverse:invert,apply}=frames(I);
  const plane=Object.fromEntries(['point','resolve','project'].map(k=>[k,(...args)=>load('KIT.authoring.constructionPlane.'+k)(...args)]));
  function unit(v,label,divide=false){
    if(!vector(v)||!Math.hypot(...v)||!Number.isFinite(Math.hypot(...v)))
      throw new TypeError(label+' needs a nonzero XYZ direction');
    return divide?xyz(I.viewAxis(pack(v))).map(n=>n||0):xyz(I.unitAxis(pack(v)));
  }
  function cameraBasis(value){
    if(!record(value,['right','up','back','eye']))throw new TypeError('A camera-space transform needs right, up and back camera axes');
    const {right,up,back}=load('CameraLens.pose')({eye:[0,0,0],...value});
    return {camera:{right,up,back},axes:rowMajor(I.cameraAxes(pack(right),pack(up)))};
  }
  function operation(raw){
    if(record(raw,['kind','offset'])&&raw.kind==='move'&&vector(raw.offset))return {kind:0,vector:pack(raw.offset)};
    if(record(raw,['kind','axis','degrees'])&&raw.kind==='rotate'&&Number.isFinite(raw.degrees))
      return {kind:1,vector:pack(unit(raw.axis,'Rotation')),amount:raw.degrees};
    if(record(raw,['kind','factors'])&&raw.kind==='scale'){
      const v=typeof raw.factors==='number'?Array(3).fill(raw.factors):raw.factors;
      if(vector(v)&&v.every(n=>n>0))return {kind:2,vector:pack(v)};
    }
    throw new TypeError('Use a move offset, rotation axis and degrees, or positive scale factors');
  }
  function mirrorOperation(raw, request) {
    if (!record(raw,['kind','normal','winding','viewFrom']) || !vector(raw.normal) || !['preserve','reverse'].includes(raw.winding))
      throw new TypeError('Mirror needs a plane normal and an explicit winding of preserve or reverse');
    if (request.falloff !== undefined || request.snap !== undefined)
      throw new TypeError('Mirror uses the full reflection about its pivot plane');
    const viewFrom = raw.viewFrom===undefined?undefined:unit(raw.viewFrom,'viewFrom',true);
    return { normal:unit(raw.normal,'Mirror plane normal',true), winding:raw.winding, ...(viewFrom && {viewFrom}) };
  }

  const constraints = ['align', 'flatten', 'collapse'];
  function usesConstructionPlane(request) {
    const { operation, space, snap } = request ?? {};
    return space === 'plane' || snap?.kind === 'construction-plane' ||
      ['align', 'flatten'].includes(operation?.kind) && operation.plane === undefined;
  }

  function constraint(raw, picked, construction, pivot, frame, inverse) {
    const { kind, side, plane, point, removeCollapsed = false } = raw;
    const fields = kind === 'align' ? ['side', 'plane'] :
      kind === 'flatten' ? ['plane', 'removeCollapsed'] : ['point', 'removeCollapsed'];
    if (!record(raw, ['kind', ...fields]) || typeof removeCollapsed !== 'boolean')
      throw new TypeError('Use align, flatten, or collapse with its target settings');
    if (!picked.length) throw new RangeError('Choose at least one unpinned selected vertex to ' + kind);
    if (kind === 'collapse') {
      if (point !== undefined && !vector(point)) throw new TypeError('Collapse needs a finite world XYZ point');
      const target=point===undefined?apply(frame,pivot):point.slice();
      const local=point===undefined?pivot:apply(inverse,target);
      return {removeCollapsed,evidence:{kind,point:target,source:point===undefined?'pivot':'explicit'},
        op:{kind:6,vector:pack(local)},measure:ps=>({maxError:I.pointError(ps,pack(target))})};
    }
    if(kind==='align'&&!['near','center','far'].includes(side))
      throw new TypeError('Plane alignment needs a side of near, center, or far');
    if(plane!==undefined&&(!record(plane,['origin','normal'])||!vector(plane.origin)))
      throw new TypeError('Use a plane with a world origin and normal');
    const origin=plane===undefined?construction.plane.origin.slice():plane.origin.slice();
    const normal=plane===undefined?construction.axes[2]:unit(plane.normal,'Align or flatten plane');
    const extent=ps=>{
      const e=I.extent(ps,pack(origin),pack(normal));
      if(!Number.isFinite(e.near)||!Number.isFinite(e.far))throw new RangeError('Plane distances must be finite');
      return e;
    };
    const before=extent(picked);
    const amount=kind==='align'?-before[side]:0;
    return {removeCollapsed,op:{kind:kind==='align'?4:5,origin:pack(origin),vector:pack(normal),amount},
      evidence:{kind,plane:{origin,normal,source:plane===undefined?'construction':'explicit'},before,
        ...(side!==undefined&&{side,delta:xyz(I.along(zero,pack(normal),amount))})},measure:ps=>({after:extent(ps)})};
  }
  function influences(doc,selection,selected,world,slots,ordered,raw={},falloff){
    if (!record(raw, ['vertices', 'boundary']) || raw.vertices !== undefined && !Array.isArray(raw.vertices) ||
        raw.boundary !== undefined && !['mesh', 'selection', 'both'].includes(raw.boundary))
      throw new TypeError('Pin vertex IDs or use a mesh, selection, or both boundary mode');
    const known = index(doc.vertices), fixed = new Set(raw.vertices ?? []);
    for (const id of fixed) if (!known.has(id)) throw new RangeError('Unknown pinned vertex ' + id);
    const boundary=new Set();
    const onSelection=raw.boundary==='selection'||raw.boundary==='both';
    if(raw.boundary==='mesh'||raw.boundary==='both')
      for(const id of topology.select(doc,{domain:'edges',traverse:'boundary'}).ids)boundary.add(id);
    if(onSelection&&selection.domain==='faces')
      for(const id of topology.select(doc,{from:selection,traverse:'boundary'}).ids)boundary.add(id);
    if(falloff!==undefined&&!record(falloff,['radius','curve']))
      throw new TypeError('Use a connected falloff radius and optional curve');
    const {radius,curve='smooth'}=falloff??{};
    if(falloff!==undefined&&(!Number.isFinite(radius)||radius<=0||!['linear','smooth','sharp'].includes(curve)))
      throw new RangeError('Falloff needs a positive world-distance radius and linear, smooth, or sharp curve');
    const chosen=new Set(selection.ids);
    const edges=doc.edges.map(({id,vertices:[a,b]})=>({a:slots.get(a),b:slots.get(b),selected:chosen.has(id),boundary:boundary.has(id)}));
    const adjacent=C.relations(ordered.length,edges.map(e=>[e.a,e.b]),[],[]).ve;
    return I.influence({edges,adjacent,selected,world},ordered.map(v=>fixed.has(v.id)),
      onSelection&&selection.domain==='vertices',onSelection&&selection.domain==='edges',radius??0,['linear','smooth','sharp'].indexOf(curve));
  }
  function normalFrame(doc,selection,world,normal,tangent,faces){
    const ids=normal===undefined?new Set(topology.select(doc,{from:selection,convert:'faces'}).ids):null;
    const rings=ids?faces.filter((_,i)=>ids.has(doc.faces[i].id)):[];
    const axis=normal===undefined?zero:pack(unit(normal,'Surface normal'));
    const guide=tangent===undefined?zero:pack(unit(tangent,'Surface tangent'));
    const out=I.surfaceAxes(world,rings,axis,guide,normal!==undefined);
    if(out.error===1)throw new TypeError('Selection normal (supply normal if faces cancel or are missing) needs a nonzero XYZ direction');
    if(out.error===2)throw new RangeError('Surface tangent must not be parallel to the normal');
    return rowMajor(out.axes);
  }
  function meshTarget(doc, frame, object, context, action = 'snap') {
    const target = object === undefined ? { document: doc, frame } : context.mesh?.(object);
    if (!target?.document) throw new RangeError('No retained mesh ' + action + ' target ' + object);
    return { source: docs.read(target.document), frame: transform(target.frame) };
  }

  function edgeEnds(edge, from, action) {
    const ends = edge.vertices.slice();
    if (from === undefined || from === ends[0]) return ends;
    if (from === ends[1]) return ends.reverse();
    throw new RangeError(action + ' must start at one of its endpoints');
  }

  function sourceAnchor(doc, selected, raw) {
    if (raw === undefined) return { ids: [] };
    if (name(raw)) {
      if (!selected.has(raw)) throw new RangeError('Snap anchor must be an unpinned selected vertex');
      return { ids: [raw] };
    }
    if (!record(raw, ['edge', 'at', 'from']) || !name(raw.edge) ||
        raw.at !== undefined && (!Number.isFinite(raw.at) || raw.at < 0 || raw.at > 1) ||
        raw.from !== undefined && !name(raw.from))
      throw new TypeError('Snap anchor needs a selected vertex or an edge and optional fraction');
    const edge = doc.edges.find(row => row.id === raw.edge);
    if (!edge || !edge.vertices.every(id => selected.has(id)))
      throw new RangeError('Snap edge anchor needs two selected endpoints');
    return { ids: edgeEnds(edge, raw.from, 'Snap edge anchor'), at: raw.at, edge: raw.edge };
  }

  function snapMesh(raw, point, doc, frame, context, anchor) {
    const { source, frame: targetFrame } = meshTarget(doc, frame, raw.object, context);
    const domain = { vertex: 'vertices', edge: 'edges', face: 'faces' }[raw.kind];
    const element = source[domain].find(row => row.id === raw.id);
    if (!element) throw new RangeError('Unknown snap ' + raw.kind + ' ' + raw.id);
    const positions = index(source.vertices), at = id => apply(targetFrame, positions.get(id).position);
    if (raw.kind === 'vertex') return { point: at(element.id) };
    if (raw.kind === 'edge') {
      const ends = edgeEnds(element, raw.from, 'Snap target edge');
      const target=ends.map(at);
      if(raw.match==='endpoints'){
        const hit=I.snapEndpoints(anchor.points.map(pack),pack(point),...target.map(pack),raw.from===undefined);
        if(!hit.ok)throw new RangeError('Edge endpoint snapping needs matching length and direction after the transform');
        if(hit.reverse){ends.reverse();target.reverse();}
        const pairs=ends.map((id,i)=>({source:anchor.ids[i],target:id,from:anchor.points[i],point:target[i]}));
        return {point:xyz(hit.p),pairs,residual:hit.residual,distance:hit.distance};
      }
      const hit=I.snapEdge(pack(point),...target.map(pack),raw.at??-1);
      return {point:xyz(hit.p),t:hit.t};
    }
    const rings=[];
    for(const {face,local} of docs.trianglesOf(source))if(face.id===element.id)rings.push(local.map(i=>face.corners[i]));
    const hit=I.snapFace(pack(point),rings.map(ring=>ring.map(c=>pack(at(c.vertex)))));
    return {point:xyz(hit.p),distance:hit.distance,triangle:rings[hit.id].map(c=>c.id),barycentric:xyz(hit.weights)};
  }
  function snapField(raw, start, sample) {
    const { maxDistance, tolerance = .00001, iterations = 24 } = raw;
    if (!Number.isFinite(maxDistance) || maxDistance <= 0 || !Number.isFinite(tolerance) || tolerance <= 0 ||
        tolerance >= maxDistance || !Number.isSafeInteger(iterations) || iterations < 1 || iterations > 64)
      throw new RangeError('SDF snap needs a positive maxDistance, a smaller tolerance, and 1 to 64 iterations');
    if (typeof sample !== 'function') throw new RangeError('No SDF snap target ' + raw.object);
    const seed=pack(start),h=Math.max(tolerance*.5,1e-7);
    let p=seed,d=sample(...start);
    for(let step=0;step<=iterations&&Number.isFinite(d);step++){
      if(Math.abs(d)<=tolerance)return {point:xyz(p),residual:d,iterations:step};
      if(step===iterations)break;
      const inputs=I.sampleOffsets(p,h).map(v=>sample(...xyz(v)));
      if(!inputs.every(Number.isFinite))break;
      const g=I.gradient(inputs,2*h);
      const q=I.candidates(seed,p,g,d,maxDistance).find(v=>{
        const n=sample(...xyz(v));
        if(!Number.isFinite(n)||Math.abs(n)>=Math.abs(d))return false;
        d=n;
        return true;
      });
      if(!q)break;
      p=q;
    }
    throw new RangeError('SDF snap did not reach the surface within its tolerance and distance limit');
  }
  function snap(raw, point, doc, frame, context, construction, anchor) {
    const keys = {
      vertex: ['id', 'object'], edge: ['id', 'object', 'at', 'from', 'match'], face: ['id', 'object'],
      plane: ['origin', 'normal'], 'construction-plane': ['mode'], socket: ['instance', 'binding','instanceKind'], 'object-point':['id','object','instance'], sdf: ['object', 'tolerance', 'iterations']
    };
    if (!raw || !Object.hasOwn(keys, raw.kind) || !record(raw, ['kind', 'anchor', 'maxDistance', ...keys[raw.kind]]) ||
        raw.object !== undefined && !name(raw.object) ||
        raw.maxDistance !== undefined && (!Number.isFinite(raw.maxDistance) || raw.maxDistance < 0))
      throw new TypeError('Use a snap target with a valid kind, anchor, and distance limit');
    if (raw.kind === 'edge' && (
        raw.at !== undefined && (!Number.isFinite(raw.at) || raw.at < 0 || raw.at > 1) ||
        raw.from !== undefined && !name(raw.from) || raw.match !== undefined && (
          raw.match !== 'endpoints' || !anchor.edge || anchor.at !== undefined || raw.at !== undefined)))
      throw new TypeError('Edge snapping needs a valid fraction or a two-endpoint source and target');
    let hit;
    if (raw.kind === 'plane') {
      if (!vector(raw.origin)) throw new TypeError('Construction planes need a world origin');
      const direction = unit(raw.normal, 'Construction plane');
      hit = { point: xyz(I.snapPlane(pack(point),pack(raw.origin),pack(direction))) };
    } else if (raw.kind === 'construction-plane') {
      hit = plane.project(construction,point,raw.mode);
    } else if (raw.kind === 'socket') {
      if (!name(raw.instance) || !name(raw.binding) ||
          raw.instanceKind !== undefined && !['prefab','asset-part'].includes(raw.instanceKind))
        throw new TypeError('Socket snap needs an instance and binding ID');
      const socket = context.socket?.(raw.instance, raw.binding,raw.instanceKind);
      if (!vector(socket)) throw new RangeError('No bound snap socket ' + raw.instance + '/' + raw.binding);
      hit = { point: socket.slice() };
    } else if (raw.kind === 'object-point') {
      const {kind,id,object,instance} = raw;
      const found = context.point?.({kind,id,...(object !== undefined ? {object} : {}),...(instance !== undefined ? {instance} : {})});
      if (!vector(found?.target)) throw new RangeError('No named snap point '+id);
      hit = {point:found.target};
    } else if (raw.kind === 'sdf') {
      if (!name(raw.object)) throw new TypeError('SDF snap needs a solid ID');
      hit = snapField(raw, point, context.sdf?.(raw.object));
    } else {
      if (!name(raw.id)) throw new TypeError('Mesh snap needs a component ID');
      hit = snapMesh(raw, point, doc, frame, context, anchor);
    }
    const delta = xyz(I.snapDelta(pack(point),pack(hit.point))), distance=I.vectorLength(pack(delta));
    if (!Number.isFinite(distance) || distance > (raw.maxDistance ?? Infinity))
      throw new RangeError('Snap target is beyond the maximum distance');
    const target = Object.fromEntries(Object.entries(raw).filter(([, value]) => value !== undefined)
      .map(([key, value]) => [key, Array.isArray(value) ? value.slice() :
        key === 'anchor' && typeof value === 'object' ? { ...value } : value]));
    return { ...hit, target, from: point, delta, distance };
  }

  function planTransform(source, request, context = {}) {
    if (!record(request, ['selection', 'operation', 'space', 'frame', 'pivot', 'planePivot', 'constructionPlane',
      'camera', 'normal', 'tangent', 'pins', 'falloff', 'snap', 'coincident']))
      throw new TypeError('Use a component transform request');
    const kind=request.operation?.kind;
    if(['push','fold'].includes(kind)||kind!=='replay-randomize'&&
        request.coincident!==undefined&&request.coincident!==false)return fallback(source,request,context);
    const doc=topology.create(source),special=constraints.includes(kind);
    if(kind==='replay-randomize')return seeded.replay(doc,request);
    const random=kind==='randomize'&&seeded.parse(request.operation);
    const mirror=kind==='mirror'&&mirrorOperation(request.operation,request);
    const run=mirror?{kind:3,vector:pack(mirror.normal),reverse:mirror.winding==='reverse'}:
      special||random?null:operation(request.operation);
    if(special&&request.snap!==undefined)throw new TypeError('Align, flatten, and collapse already define their target');
    if(random&&request.snap!==undefined)throw new TypeError('Randomize uses the authored bounds as its transform target');
    if(random?.mode==='individual'&&request.falloff!==undefined)
      throw new TypeError('Use assembly mode for randomized transforms with connected falloff');
    const { space = 'local', normal, tangent } = request;
    if (!['local', 'world', 'normal', 'plane', 'camera'].includes(space) ||
        space !== 'normal' && (normal !== undefined || tangent !== undefined) || space !== 'camera' && request.camera !== undefined)
      throw new TypeError('Use local, world, normal, plane, or camera space with guides for the chosen space');
    if (request.planePivot !== undefined && (space !== 'plane' || request.pivot !== undefined))
      throw new TypeError('Use planePivot in plane space, or supply a local XYZ pivot');
    const needsPlane = usesConstructionPlane(request);
    if (!needsPlane && request.constructionPlane !== undefined)
      throw new TypeError('Supply constructionPlane when the transform uses the working plane');
    const construction = needsPlane ?
      plane.resolve(request.constructionPlane === undefined ? context.constructionPlane : request.constructionPlane) : undefined;
    const view = space === 'camera' ? cameraBasis(request.camera === undefined ? context.camera : request.camera) : undefined;
    const selection = topology.select(doc, { from: request.selection });
    const selected = new Set(topology.select(doc, { from: selection, convert: 'vertices' }).ids);
    if (!selected.size) throw new RangeError('Select at least one component to transform');
    const frame=transform(request.frame),inverse=invert(frame);
    const ordered=doc.vertices.slice().sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
    const slots=new Map(ordered.map((v,i)=>[v.id,i])),positions=ordered.map(v=>pack(v.position));
    const chosen=ordered.map(v=>selected.has(v.id));
    const faces=doc.faces.map(f=>f.corners.map(c=>slots.get(c.vertex)));
    const world=I.placeAll(packFrame(frame),positions);
    const retainedPivot = request.pivot === undefined && request.planePivot === undefined ? context.pivot : undefined;
    const gridPivot = space === 'plane' && request.pivot === undefined && retainedPivot === undefined ?
      (request.planePivot === undefined ? [0,0] : request.planePivot) : undefined;
    const pivot = gridPivot !== undefined ? apply(inverse,plane.point(construction,gridPivot)) :
      request.pivot !== undefined ? request.pivot : retainedPivot !== undefined ? retainedPivot :
        xyz(I.pivotCenter([...selected].map(id=>positions[slots.get(id)]),false).center);
    if(!vector(pivot))throw new TypeError('The transform pivot needs a local XYZ point');
    const {fixed,weights,measured}=influences(doc,selection,chosen,world,slots,ordered,request.pins,request.falloff);
    const anchor=sourceAnchor(doc,selected,request.snap?.anchor);
    const placed=special&&constraint(request.operation,measured.map(i=>world[i]),construction,pivot,frame,inverse);
    const axes=view?view.axes:space==='plane'?construction.axes:space==='normal'?
      normalFrame(doc,selection,world,normal,tangent,faces):cardinal;
    const basis={frame:packFrame(frame),inv:packFrame(inverse),axes:matrix(axes.flat()),pivot:pack(pivot),local:space==='local'};
    const op={amount:0,origin:zero,reverse:false,...(placed?placed.op:run)};
    const worldAxes=rowMajor(I.worldAxes(basis.frame,basis.axes,basis.local));
    let snapped;
    if(request.snap!==undefined){
      if(anchor.ids.some(id=>fixed[slots.get(id)]))
        throw new RangeError(anchor.edge?'Snap edge anchor needs two unpinned endpoints':'Snap anchor must be an unpinned selected vertex');
      if(!measured.length)throw new RangeError('Snap needs at least one movable vertex');
      const points=I.anchors(basis,op,anchor.ids.length?anchor.ids.map(id=>positions[slots.get(id)]):[basis.pivot]);
      const p=anchor.edge?I.interpolate(...points,anchor.at??.5):points[0];
      snapped=snap(request.snap,xyz(p),doc,frame,context,construction,{...anchor,points:points.map(xyz)});
    }
    const result=random?seeded.plan(random,doc,selection,chosen,weights,positions,ordered,slots,basis,
      request.pivot!==undefined||request.planePivot!==undefined||retainedPivot!==undefined):I.transform(basis,op,positions,weights,chosen,faces,snapped?pack(snapped.delta):zero,!!snapped);
    const changed=result.changed.map(i=>{
      const {id,position:before}=ordered[i],after=xyz(result.after[i]);
      if(!vector(after))throw new RangeError('Transform produced a nonfinite position at '+id);
      return {id,before,after,weight:weights[i],selected:chosen[i]};
    });
    const ids=flag=>doc.faces.filter((f,i)=>result.flags[i]===flag).map(f=>f.id);
    const removeFaces=ids(3).sort();
    if(removeFaces.length&&!placed.removeCollapsed)
      throw new RangeError('Face '+removeFaces[0]+' would lose nonzero area. Set removeCollapsed to remove it');
    const mirrored=[];
    if(mirror)for(const [i,face] of doc.faces.entries())if(result.flags[i]===1){
      if(!op.reverse&&!face.corners.some(c=>c.normal))continue;
      const corners=op.reverse?C.reverseRing(face.corners.length).map(k=>face.corners[k]):face.corners;
      mirrored.push({...face,corners:corners.map(c=>c.normal?{...c,normal:xyz(I.mirrorNormal(basis,op,pack(c.normal)))}:c)});
    }
    const patch={vertices:changed.map(row=>({id:row.id,position:row.after})),...(removeFaces.length&&{removeFaces}),
      ...(mirrored.length&&{faces:mirrored})};
    const document=changed.length||mirrored.length?topology.edit(doc,patch):doc;
    let evidence;
    if(random)evidence={...result.evidence,replay:{selection,operation:{kind:'replay-randomize',version:1,
      beforeRevision:topology.revision(doc),afterRevision:topology.revision(document),vertices:patch.vertices}}};
    if(mirror){
      const fullyReflected=ids(1),partialFaces=ids(2),reversed=op.reverse?fullyReflected.slice():[];
      evidence={kind:'mirror',...mirror,fullyReflected,partialFaces,reversed,
        facing:changes(doc,document,[...fullyReflected,...partialFaces].map(from=>({from})),mirror.viewFrom),
        windingConflicts:windingConflicts(C,docs,document,new Set(reversed))};
    }
    if(placed)evidence={...placed.evidence,...placed.measure(I.placeAll(basis.frame,measured.map(i=>result.after[i]))),
      measured:measured.map(i=>ordered[i].id),removedFaces:removeFaces};
    return freeze({document,patch,report:{format:'ink-studio/mesh-component-transform',version:1,mesh:doc.id,
      beforeRevision:topology.revision(doc),afterRevision:topology.revision(document),
      selection,space,pivot:pivot.slice(),worldPivot:apply(frame,pivot),axes,worldAxes,
      pinned:ordered.filter((v,i)=>fixed[i]).map(v=>v.id),
      ...(request.frame!==undefined&&{frame}),...(view&&{camera:view.camera}),
      ...(retainedPivot!==undefined&&{pivotSource:'retained'}),...(evidence&&{operation:evidence}),
      ...(construction&&{constructionPlane:construction.plane}),...(gridPivot&&{planePivot:gridPivot.slice()}),
      ...(snapped&&{snap:snapped}),vertices:changed}});
  }
  return planTransform;
}
