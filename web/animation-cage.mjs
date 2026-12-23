import {point,xyz,axes} from './geometry-values.mjs';

const page=256;
const format='ink-studio/hybrid-cage-pose';
const triple=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const name=value=>typeof value==='string'&&value.trim().length>0&&value.length<=128;
const validIDs=rows=>Array.isArray(rows)&&rows.every(row=>name(row?.id))&&new Set(rows.map(row=>row.id)).size===rows.length;
const triplet=(data,offset)=>({x:data[offset],y:data[offset+1],z:data[offset+2]});
function batch(data,start,count){
  return Array.from({length:Math.min(page,count-start)},(_,i)=>triplet(data,(start+i)*3));
}
function anchor(I,input){
  const {triangle,weights}=input??{};
  if(!Number.isSafeInteger(triangle)||triangle<0||!triple(weights)||!weights.every(n=>n>=0&&n<=1)||!I.anchor(point(weights)))
    throw new RangeError('Cage anchors need a triangle and three normalized barycentric weights');
  return {triangle,weights:point(weights)};
}
function face(mesh,data,index){
  const k=index*3,triangle=mesh.indices;
  return {a:triplet(data,triangle[k]*3),b:triplet(data,triangle[k+1]*3),c:triplet(data,triangle[k+2]*3)};
}
function attach(I,ref,mesh,data){
  if(ref.triangle>=mesh.indices.length/3)return null;
  const hit=I.attach(face(mesh,data,ref.triangle),ref.weights);
  return hit.available?xyz(hit.value):null;
}
function strain(I,geometry,data,limit){
  const count=geometry.indices.length/3,triangles=[];
  let maxExpansion=1,minRatio=1;
  for(let first=0;first<count;first+=page){
    const pairs=Array.from({length:Math.min(page,count-first)},(_,i)=>({
      rest:face(geometry,geometry.positions,first+i),posed:face(geometry,data,first+i)}));
    const result=I.stretch(pairs,limit,maxExpansion,minRatio);
    maxExpansion=result.maxExpansion;minRatio=result.minRatio;
    for(const {index,...report} of result.failures){
      const {a,b,c}=pairs[index].posed;
      triangles.push({triangle:first+index,...report,points:[xyz(a),xyz(b),xyz(c)]});
    }
  }
  return {limit,maxExpansion,minRatio,triangles};
}
function probeGap(I,probe,mesh,data,trace){
  const from=attach(I,probe.from,mesh,data),to=attach(I,probe.to,mesh,data);
  if(!from||!to)return {from,to,width:null,obstruction:null};
  const ray=I.ray(point(from),point(to));
  const hit=ray.trace&&trace({origin:xyz(ray.origin),direction:xyz(ray.direction),maxDistance:ray.maxDistance});
  return {from,to,width:ray.width,obstruction:hit?{triangle:hit.triangle,point:hit.point}:null};
}
function gapChecks(I,gaps,mesh,geometry,V,load){
  if(!gaps.length)return ()=>[];
  const kit={V,procedural:{spatial:load('KIT.procedural.spatial')}};
  const trace=load('KIT.sceneMeshes.rayQuery'),clone=load('KIT.procedural.data.clone');
  const original=trace(mesh,kit);
  const saved=gaps.map(g=>g.probes.map(probe=>probeGap(I,probe,geometry,geometry.positions,original)));
  return (replacement,data)=>{
    const current=trace(replacement,kit);
    return gaps.map(({id,probes,minWidth},i)=>{
      const samples=probes.map((probe,j)=>{
        const rest=clone(saved[i][j]),posed=probeGap(I,probe,geometry,data,current);
        const result=I.clearance(rest.width??NaN,posed.width??NaN,minWidth,!!posed.obstruction);
        const change=rest.width===null||posed.width===null?null:result.change;
        return {rest,posed,change,violated:result.violated};
      });
      return {id,minWidth,samples,violated:samples.some(sample=>sample.violated)};
    });
  };
}
// Preserve references to immutable scene assets. Only mutable channels
// touched by the mesh, splat or growth pose are private to this preview.
function fork(source,mesh,replacement,growth){
  const world={...source,data:source.data.slice(),rest:source.data.slice(),
    meshes:source.meshes.map(row=>row===mesh?replacement:row)};
  for(const key of ['pix','surfaceData'])if(source[key])world[key]=source[key].slice();
  if(source.renderMetadata){
    world.renderMetadata={...source.renderMetadata};
    for(const key of ['normals','shadingNormals'])
      if(source.renderMetadata[key])world.renderMetadata[key]=source.renderMetadata[key].slice();
  }
  if(source.gaussianHarmonics?.normals)
    world.gaussianHarmonics={...source.gaussianHarmonics,normals:source.gaussianHarmonics.normals.slice()};
  if(growth){
    for(const key of ['curveRest','curveStations','curveTiming','curvePattern','curveClips'])
      if(source[key])world[key]=source[key].slice();
    if(source.curveLod)world.curveLod=source.curveLod.map(row=>({...row,
      ...(row.aggregate&&{aggregate:{...row.aggregate}}),...(row.shadow&&{shadow:{...row.shadow}})}));
  }
  return world;
}
function transport(I,world,row,action,stride){
  function normal(stream,k,packed=false){
    if(stream&&k+3<=stream.length)stream.set(xyz(I.normal(action.normal,triplet(stream,k),packed)),k);
  }
  const offset=row*16;
  world.data.set(xyz(I.shift(triplet(world.data,offset),action.delta)),offset);
  normal(world.renderMetadata?.normals,row*3);
  normal(world.renderMetadata?.shadingNormals,row*3);
  normal(world.gaussianHarmonics?.normals,row*3,true);
  if(world.pix?.[row*8])normal(world.pix,row*8+3);
  if(world.surfaceData?.[row*stride])normal(world.surfaceData,row*stride+1);
}
function splatChecks(I,D,load,source,bindings,geometry,grid){
  if(!bindings.length)return ()=>[];
  const ids=load('SplatProvenance.identities')(source),stride=load('SurfaceLook.STRIDE');
  return (world,positions,map)=>{
    const rows=[],actions=[];
    const reports=bindings.map(({id,surface})=>{
      const row=ids.rowOf(id),report={id,row,triangle:surface.triangle};
      if(row<0)return {...report,reason:'missing-or-ambiguous-source'};
      const k=row*16,d=source.data;
      if(!I.plain(d[k+15],d[k+11],d[k+12],d[k+13]))return {...report,reason:'requires-static-splat'};
      const p=triplet(d,k),rest=xyz(p);
      if(!I.inside(grid,p))return {...report,rest,reason:'outside-cage'};
      const restAnchor=attach(I,surface,geometry,geometry.positions),posedAnchor=attach(I,surface,geometry,positions);
      if(!restAnchor||!posedAnchor)return {...report,rest,reason:'surface-unavailable'};
      const action=I.residual(axes(map.jacobian(rest)),point(map(restAnchor)),point(posedAnchor));
      if(!action.valid)return {...report,rest,reason:'folded-cage'};
      rows.push(row);actions.push(action);
      return {...report,rest,restAnchor,posedAnchor};
    });
    if(rows.length){
      D.apply(world,rows,D.rest(source,rows),map);
      for(let i=0;i<rows.length;i++)transport(I,world,rows[i],actions[i],stride);
      for(const report of reports)if(!report.reason)report.point=xyz(triplet(world.data,report.row*16));
    }
    return reports;
  };
}
export function hybridCage(I,D,V,load){
  return function create(source,{id,mesh:meshId,bounds,size=[2,2,2],growth=[],residuals=[],gaps=[],stretchLimit=1.25}={}){
    if(!(source?.data instanceof Float32Array)||!Number.isSafeInteger(source.count)||source.count<0||
      source.data.length!==source.count*16||source.anim||source.rest&&source.rest!==source.data)
      throw new TypeError('A hybrid cage needs a baked scene with static source rows');
    const mesh=load('KIT.sceneMeshes.list')(source).find(row=>row.id===meshId);
    id??=meshId;
    if(!mesh||!name(id)||!triple(bounds?.min)||!triple(bounds?.max)||!I.bounded(point(bounds.min))||!I.bounded(point(bounds.max))||
      !bounds.max.every((n,i)=>n-bounds.min[i]>=1e-5)||!triple(size)||!size.every(n=>Number.isInteger(n)&&n>=2&&n<=8)||
      !Number.isFinite(stretchLimit)||stretchLimit<=1)
      throw new RangeError('A hybrid cage needs a scene mesh, finite bounds, 2–8 handles per axis, and a stretch limit above 1');
    bounds={min:bounds.min.slice(),max:bounds.max.slice()};
    size=size.slice();
    const grid={lo:point(bounds.min),hi:point(bounds.max),n:point(size)};
    const rest=D.lattice(bounds,size),geometry=load('KIT.sceneMeshes.geometry')(mesh);
    const revisionOf=load('KIT.sceneMeshes.revision'),revision=revisionOf(mesh),data=source.data;
    for(let first=0;first<mesh.vertices;first+=page)
      if(!I.enclosed(grid,batch(geometry.positions,first,mesh.vertices)))
        throw new RangeError('The rest cage must enclose the entire mesh');
    if(!validIDs(growth)||growth.some(({binding})=>binding?.mesh!==mesh||typeof binding.poseOnMesh!=='function')||
      !validIDs(residuals)||!validIDs(gaps)||gaps.length>128)
      throw new RangeError('A hybrid cage needs distinct growth, residual, and gap IDs on the selected mesh');
    const groups=growth.map(({id,binding})=>({id,binding}));
    const bindings=residuals.map(({id,surface})=>({id,surface:anchor(I,surface)}));
    const protectedGaps=gaps.map(({id,minWidth,probes})=>{
      if(!Number.isFinite(minWidth)||minWidth<=0||!Array.isArray(probes)||!probes.length||probes.length>32)
        throw new RangeError('A protected gap needs a positive minimum width and 1–32 probes');
      return {id,minWidth,probes:probes.map(({from,to})=>({from:anchor(I,from),to:anchor(I,to)}))};
    });
    const handles=I.handles(grid).map(cell=>{
      const at=xyz(cell);
      return {id:at.join(':'),at,rest:rest.handle(...at)};
    });
    const byId=new Map(handles.map(row=>[row.id,row]));
    const poseSplats=splatChecks(I,D,load,source,bindings,geometry,grid);
    const measure=gapChecks(I,protectedGaps,mesh,geometry,V,load);
    function preview(pose){
      if(pose?.format!==format||pose.version!==1||pose.cage!==id||!name(pose.id)||
        !Array.isArray(pose.moves)||pose.moves.length>handles.length)
        throw new RangeError('Expected a version 1 hybrid cage pose for '+id);
      if(revisionOf(mesh)!==revision||source.data!==data||!source.meshes.includes(mesh))
        throw new RangeError('The hybrid cage source changed. Bind the cage again.');
      const map=D.lattice(bounds,size),seen=new Set();
      for(const {handle,offset} of pose.moves){
        const row=byId.get(handle);
        if(!row||seen.has(handle)||!triple(offset)||!I.move(point(row.rest),point(offset)))
          throw new RangeError('Cage poses need unique handle IDs and bounded XYZ offsets');
        seen.add(handle);
        map.move(...row.at,offset);
      }
      const cage=I.lattice(grid,Array.from(map.restPts),Array.from(map.pts));
      const positions=geometry.positions.slice();
      if(seen.size)for(let first=0;first<mesh.vertices;first+=page){
        const points=I.vertices(cage,batch(geometry.positions,first,mesh.vertices));
        for(let i=0;i<points.length;i++)positions.set(xyz(points[i]),(first+i)*3);
      }
      const replacement=load('KIT.sceneMeshes.withPose')(mesh,positions);
      const world=fork(source,mesh,replacement,groups.length);
      const checks=I.cells(cage),cells={minDeterminant:checks.minimum,
        folds:checks.folds.map(row=>({cell:xyz(row.cell),determinant:row.determinant,point:xyz(row.point)}))};
      const stretching=strain(I,geometry,positions,stretchLimit);
      const grown=groups.map(({id,binding})=>({id,...binding.poseOnMesh(world,replacement,map)}));
      const splats=poseSplats(world,positions,map),clearance=measure(replacement,positions);
      const failedAttachments=[
        ...grown.flatMap(group=>group.strands.filter(s=>!s.attached)
          .map(s=>({kind:'strand',group:group.id,id:s.id,reason:'root-unavailable'}))),
        ...splats.filter(s=>s.reason).map(({id,reason})=>({kind:'splat',id,reason}))];
      const ready=I.ready(failedAttachments.length,cells.folds.length,
        stretching.triangles.map(t=>t.collapsed),clearance.map(g=>g.violated));
      return {world,report:{cage:id,pose:pose.id,mesh:meshId,meshRevision:revision,ready,
        handles:handles.map(({id,at,rest})=>({id,at:at.slice(),rest:rest.slice(),point:map.handle(...at)})),
        cells,stretching,grown,splats,failedAttachments,clearance}};
    }
    function apply(pose){
      const result=preview(pose);
      if(!result.report.ready)throw Object.assign(new Error('Hybrid cage pose failed its preview checks'),{report:result.report});
      return result;
    }
    return Object.freeze({preview,apply});
  };
}
