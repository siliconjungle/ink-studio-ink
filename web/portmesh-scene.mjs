import {resolve,layout,channel} from './portmesh-layout.mjs';
import {creation} from './portmesh-create.mjs';
import {point,xyz,axes,bounds as unpackBounds} from './geometry-values.mjs';
import {pair} from './portmesh-surface.mjs';

export function scene(I,api,Sprite,Mips,simulation){
  const rayQueries=new WeakMap();
  const state=Symbol.for('ink-studio.sceneMesh');
  const array = value => Array.isArray(value) || ArrayBuffer.isView(value) && !(value instanceof DataView);
  const name = value => typeof value === 'string' && Boolean(value.trim());
  const unit = n => Number.isFinite(n) && I.unit(n);

  function every(input, check) {
    for (const value of input) if (!check(value)) return false;
    return true;
  }

  function positionsOf(input, length = input?.length) {
    if (!array(input) || input.length !== length || !I.positionCount(length) ||
        !every(input,Number.isFinite))
      throw new RangeError('Mesh positions need one finite XYZ triple per vertex');
    const points = Float32Array.from(input);
    if (!points.every(Number.isFinite)) throw new RangeError('Mesh positions exceed float storage');
    return points;
  }

  const vertex=(data,id)=>point(data.subarray(id*3,id*3+3));
  function drawNormals(source,indices,rest,positions){
    const result=new Float32Array(indices.length*3);
    for(let i=0;i<indices.length;i+=3){
      const ids=indices.subarray(i,i+3);
      const frame=data=>I.frame(...Array.from(ids,id=>vertex(data,id)));
      const before=frame(rest),after=frame(positions);
      ids.forEach((id,j)=>result.set(xyz(I.transport(before,after,vertex(source,id))),(i+j)*3));
    }
    return result;
  }
  function poseBox(positions){
    let box={min:vertex(positions,0),max:vertex(positions,0)};
    for(let start=0;start<positions.length;start+=3072){
      const count=Math.min(1024,(positions.length-start)/3);
      box=I.poseBounds(Array.from({length:count},(_,i)=>vertex(positions,start/3+i)),box);
    }
    return box;
  }
  const bounds=positions=>unpackBounds(poseBox(positions));
  function read(mesh) {
    if (!mesh?.[state]) throw new TypeError('Use SceneMeshes.create for indexed scene geometry');
    return mesh[state];
  }

  function inspectUV(mesh, {material, size, uvSet = 'pigment', ...options} = {}) {
    const data=read(mesh), {rest,indices,materials,faceMaterials,regions}=data, uvs=coordinates(data,uvSet);
    const name=material??(mesh.materials.length===1 ? mesh.materials[0] : undefined);
    const slot=materials.indexOf(name), region=regions[slot];
    if (!region) throw new RangeError('Choose a textured mesh material to inspect its UV atlas');
    const points=Array.from({length:rest.length/3},(_,i)=>Array.from(rest.subarray(i*3,i*3+3)));
    const triangles=[];
    for (let i=0; i<indices.length; i+=3)
      if ((faceMaterials?.[i/3]??0)===slot) triangles.push(Array.from(indices.subarray(i,i+3)));
    const uv=triangles.map(face=>face.map(i=>[uvs[i*2],uvs[i*2+1]]));
    return api.inspect({points,triangles,uvs:uv},{...options,size:size??[region.width,region.height]});
  }

  function pose(mesh, input) {
    const data = read(mesh), positions = positionsOf(input,data.positions.length), target = data.layer.vertices;
    for (let i = 0; i < data.drawIndices.length; i++) {
      const at = data.drawIndices[i] * 3;
      for (let k = 0; k < 3; k++) target[i*5+k] = positions[at+k];
    }
    if (data.authoredNormals) data.layer.cornerNormals = drawNormals(data.authoredNormals, data.drawIndices, data.rest, positions);
    Sprite.markGeometryDirty(data.layer);
    const next=I.nextPose(poseBox(positions),data.revision);
    data.positions=positions;
    data.bounds=unpackBounds(next.bounds);
    data.revision=next.revision;
    return mesh;
  }

  function withPose(mesh, positions, { id = mesh.id, objectId = mesh.objectId } = {}) {
    if (!name(id) || !name(objectId)) throw new TypeError('A posed mesh needs valid mesh and object IDs');
    const data = read(mesh), layer = Sprite.forkGeometry(data.layer);
    if (id !== mesh.id) layer.sceneMeshId = id;
    if (objectId !== mesh.objectId && layer.surfaceCharts)
      layer.surfaceCharts = Object.freeze(layer.surfaceCharts.map(chart => Object.freeze({ ...chart, objectId })));
    const copy = Object.freeze({ ...mesh, id, objectId, [state]: { ...data, layer,
      ...(data.objectTexels && { objectTexels: { ...data.objectTexels } }) } });
    return pose(copy, positions);
  }

  function coordinates(data, selector) {
    const set=resolve(data.bindings,selector), rows=data.layouts.get(set);
    if (!rows) throw new RangeError('Unknown scene UV set '+set);
    return rows;
  }

  function channelUV(mesh, triangle, weights, selector = 'pigment') {
    const data=read(mesh), set=resolve(data.bindings,selector), rows=coordinates(data,set);
    if (!Number.isSafeInteger(triangle) || triangle<0 || triangle>=mesh.triangles ||
        !array(weights) || weights.length!==3 || !every(weights,Number.isFinite) ||
        !I.weights(point(weights)))
      throw new RangeError('Choose a mesh triangle and barycentric weights');
    const ids=data.indices.subarray(triangle*3,triangle*3+3);
    return {uvSet:set,uv:[0,1].map(k=>I.blend(...Array.from(ids,id=>rows[id*2+k]),point(weights)))};
  }

  const charts=new WeakMap();
  function uvAnchors(mesh, {V, procedural:{spatial}}, selector = 'pigment') {
    const data=read(mesh), set=resolve(data.bindings,selector), {indices}=data, uvs=coordinates(data,set);
    if (!charts.has(mesh)) charts.set(mesh,new Map());
    const cache=charts.get(mesh);
    if (cache.has(set)) return cache.get(set);
    let lookup;
    function uvAt(i) { return [uvs[i*2],uvs[i*2+1],0]; }
    function triangleAt(triangle) {
      const vertices=Array.from(indices.subarray(triangle*3,triangle*3+3));
      const [a,b,c]=vertices.map(uvAt), ab=V.sub(b,a), ac=V.sub(c,a);
      const det=I.area({x:0,y:0},pair(ab),pair(ac));
      if (Math.abs(det)>1e-12) return {triangle,vertices,a,ab,ac,det};
    }
    function anchorAt(face,uv) {
      if (!face) return;
      const {triangle,vertices,a,ab,ac,det}=face;
      const result=I.anchor(pair(uv),pair(a),pair(ab),pair(ac),det);
      if(result.inside)return {triangle,vertices,weights:xyz(result.weights),ab,ac,det};
    }
    function bind(uv,triangle) {
      if (triangle!==undefined) {
        if (!Number.isSafeInteger(triangle) || triangle<0 || triangle>=mesh.triangles)
          throw new RangeError('A mesh UV root needs an authored triangle index');
        return anchorAt(triangleAt(triangle),uv);
      }
      if (!lookup) lookup=spatial.pointIndex(Array.from({length:mesh.triangles},(_,i)=>{
        const face=triangleAt(i);
        if (!face) return;
        const box=spatial.boxOf(face.vertices.map(uvAt));
        return {...face,bounds:spatial.expand(box,1e-7)};
      }).filter(Boolean));
      let result;
      lookup([uv[0],uv[1],0],face=>{
        if (!result || face.triangle<result.triangle) result=anchorAt(face,uv) ?? result;
      });
      return result;
    }
    function sample(anchor) {
      const {positions}=data, {vertices,weights,ab:du,ac:dv,det,triangle}=anchor;
      const [a,b,c]=vertices.map(i=>positions.subarray(i*3,i*3+3)), ab=V.sub(b,a), ac=V.sub(c,a);
      const normal=V.cross(ab,ac), area=V.len(normal);
      if (I.collapsed(area,V.len(ab),V.len(ac))) return;
      return {p:[0,1,2].map(k=>I.blend(a[k],b[k],c[k],point(weights))),n:V.mul(normal,1/area),
        tangent:V.mul(V.sub(V.mul(ab,dv[1]),V.mul(ac,du[1])),1/det),
        bitangent:V.mul(V.sub(V.mul(ac,du[0]),V.mul(ab,dv[0])),1/det),
        triangle,weights:weights.slice()};
    }
    const chart=Object.freeze({bind,sample,revision:()=>data.revision});
    cache.set(set,chart);
    return chart;
  }

  function skin(mesh, influences) {
    const {rest}=read(mesh);
    if (!Array.isArray(influences) || influences.length!==mesh.vertices)
      throw new RangeError('Mesh skinning needs one influence row per vertex');
    let lastBone=0;
    const weights=Array.from(influences,row=>{
      const pairs=Number.isSafeInteger(row) ? [[row,1]] : row;
      if (!Array.isArray(pairs) || !pairs.length || pairs.length>4 || !pairs.every(pair=>
        Array.isArray(pair) && pair.length===2 && Number.isSafeInteger(pair[0]) && pair[0]>=0 && unit(pair[1])))
        throw new RangeError('Mesh skin weights need one to four [bone, weight] pairs');
      const bound=I.bindWeights(pairs.map(pair),lastBone);
      lastBone=bound.last;
      if(!bound.valid)throw new RangeError('Mesh skin weights need a positive sum');
      return bound.influences;
    });
    const positions=new Float32Array(rest.length);
    return Object.freeze({mesh,pose(matrices,shape) {
      if (!array(matrices) || matrices.length%12 || matrices.length<(lastBone+1)*12 || !every(matrices,Number.isFinite))
        throw new RangeError('Mesh skinning needs a finite twelve-value matrix per bone');
      const base=shape===undefined ? rest : positionsOf(shape,rest.length);
      const transforms=new Map();
      for(const [i,row] of weights.entries()){
        const samples=row.map(({bone,weight})=>{
          if(!transforms.has(bone)){
            const values=Array.from({length:12},(_,j)=>matrices[bone+j]);
            transforms.set(bone,{axes:axes(values),offset:point(values.slice(9))});
          }
          return {...transforms.get(bone),weight};
        });
        positions.set(xyz(I.deform(vertex(base,i),samples)),3*i);
      }
      return pose(mesh,positions);
    }});
  }

  function pigmentAt(layer,region,uv,wrap) {
    const s=I.atlas(region.x,region.width,uv[0]), t=I.atlas(region.y,region.height,uv[1]);
    if (wrap) {
      const [u,v]=[s,t].map((value,k)=>
        I.sampleTile(value,wrap.start[k],wrap.size[k],wrap.scale[k],wrap.phase[k],wrap.modes[k]));
      return (v*layer.width+u)*4;
    }
    const x=Math.floor(s), y=Math.floor(t);
    return (y*layer.width+x)*4;
  }

  function trianglePigment(mesh,triangle) {
    const {uvs,indices,regions,layer,materials,faceMaterials,tileWraps}=read(mesh);
    if (!Number.isSafeInteger(triangle) || triangle<0 || triangle>=mesh.triangles)
      throw new RangeError('Expected a triangle on the mesh');
    const slot=faceMaterials?.[triangle] ?? 0;
    const corners=indices.subarray(triangle*3,triangle*3+3);
    const uv=[0,1].map(axis=>I.center(...Array.from(corners,i=>uvs[i*2+axis])));
    const at=pigmentAt(layer,regions[slot],uv,tileWraps?.get(triangle)), pixels=layer.pixels;
    return {color:I.rgb(pixels[at],pixels[at+1],pixels[at+2]),material:materials[slot]};
  }

  function intersect(mesh, {origin,direction,maxDistance}, {V,rayBox,restSpace=false,candidates,pigment=false}, accept) {
    const data=read(mesh), {rest,uvs,indices,materials,faceMaterials,regions,layer} = data;
    const positions=restSpace ? rest : data.positions;
    if (rayBox(restSpace ? data.restBounds : data.bounds,origin,direction,maxDistance) === null) return null;
    let closest = null, closestMaterial = Infinity, stop = maxDistance;
    const count=candidates?.length ?? indices.length/3;
    for (let i=0;i<count;i++) {
      const offset=(candidates ? candidates[i] : i)*3;
      const a = indices[offset], b = indices[offset+1], c = indices[offset+2];
      const p = positions.subarray(a*3,a*3+3);
      const ab = V.sub(positions.subarray(b*3,b*3+3),p), ac = V.sub(positions.subarray(c*3,c*3+3),p);
      const h = V.cross(direction,ac), det = V.dot(ab,h);
      const lengths=[V.len(ab),V.len(ac)];
      const triangle = offset/3, slot = faceMaterials?.[triangle] ?? 0, settings=data.tilesetSettings?.[slot];
      if (I.parallel(det,...lengths,!!restSpace || settings?.sidedness==='front')) continue;
      const delta = V.sub(origin,p), v = V.dot(delta,h)/det;
      if (I.rejectV(v)) continue;
      const q = V.cross(delta,ab), w = V.dot(direction,q)/det, u = 1-v-w;
      if (I.rejectW(v,w)) continue;
      const distance = V.dot(ac,q)/det;
      if (I.blocked(distance,+stop,slot,closestMaterial)) continue;
      const interpolate = (data,size) => Array.from({length:size},(_,k) =>
        I.blend(data[a*size+k],data[b*size+k],data[c*size+k],{x:u,y:v,z:w}));
      const uv = interpolate(uvs,2).map(n=>I.clamp(n));
      const region = regions[slot];
      const at=pigmentAt(layer,region,uv,data.tileWraps?.get(triangle));
      const alpha=I.byte(layer.pixels[at+3]);
      if (I.invisible(alpha,settings?.alphaMode==='blend',settings?.alphaMode==='opaque',settings?.alphaCutoff??.5)) continue;
      const normal = V.norm(V.cross(ab,ac).map(n => n*Math.sign(det)));
      let shadingNormal;
      if (data.authoredNormals) {
        const at = data.sourceToDraw[triangle] * 9, rows = data.layer.cornerNormals;
        const live = restSpace ? interpolate(data.authoredNormals, 3) :
          normal.map((_, k) => I.blend(rows[at+k],rows[at+3+k],rows[at+6+k],{x:u,y:v,z:w}));
        shadingNormal = V.len(live) ? V.norm(live) : normal;
        if (V.dot(shadingNormal, normal) < 0) shadingNormal = V.mul(shadingNormal, -1);
      }
      const hit = { kind:'mesh', index:-1, id:mesh.objectId, mesh:mesh.id, triangle,
        target:{object:mesh.objectId,material:materials[slot],...(mesh.partId && {entity:mesh.objectId,part:mesh.partId})},
        distance, point:V.mad(origin,direction,distance), normal, ...(shadingNormal && { geometricNormal: normal, shadingNormal }), uv, restPosition:interpolate(rest,3),
        alpha:settings?.alphaMode==='blend' ? alpha : 1, solid:settings?.alphaMode!=='blend' || alpha===1,
        ...(pigment && {pigment:I.rgb(layer.pixels[at],layer.pixels[at+1],layer.pixels[at+2])}),
        ...(restSpace && {vertices:[a,b,c],weights:[u,v,w]}) };
      if (accept && !accept(hit)) continue;
      closest = hit;
      closestMaterial = slot;
      stop = distance;
    }
    return closest;
  }

  function rayQuery(mesh,{V,procedural:{spatial}}) {
    const {positions,indices,revision}=read(mesh), cached=rayQueries.get(mesh);
    if(cached?.revision===revision)return cached.trace;
    const position=i=>positions.subarray(i*3,i*3+3);
    const lookup=spatial.pointIndex(Array.from({length:mesh.triangles},(_,triangle)=>{
      const at=triangle*3;
      return {triangle,bounds:spatial.expand(spatial.boxOf([
        position(indices[at]),position(indices[at+1]),position(indices[at+2])
      ]),1e-7)};
    }));
    const trace=(ray,accept)=>{
      const candidates=[];
      lookup.ray(ray.origin,ray.direction,ray.maxDistance,row=>candidates.push(row.triangle));
      candidates.sort((a,b)=>a-b);
      return candidates.length ? intersect(mesh,ray,{V,rayBox:spatial.rayBox,candidates,pigment:true},accept) : null;
    };
    rayQueries.set(mesh,{revision,trace});
    return trace;
  }

  function namedTriangles(data, face) {
    if (face===undefined) return;
    const {layer,drawTriangles}=data, triangles=[];
    layer.featureFaces?.forEach((id,i)=>{if (id===face) triangles.push(drawTriangles[i]);});
    if (!triangles.length) throw new RangeError('Unknown retained mesh face '+face);
    return triangles.sort((a,b)=>a-b);
  }

  function projector(mesh,{at,normal,up,size,depth,minFacing=.25,face},{V,procedural:{spatial}}) {
    const data=read(mesh), {rest,indices}=data, right=V.cross(up,normal), faces=[];
    const scope=namedTriangles(data,face), points=new Map();
    function point(i) {
      if (points.has(i)) return points.get(i);
      const p=V.sub(rest.subarray(i*3,i*3+3),at);
      const value=[V.dot(p,right),V.dot(p,up),V.dot(p,normal)];
      points.set(i,value);
      return value;
    }
    const count=scope?.length ?? indices.length/3;
    for(let i=0;i<count;i++) {
      const f=scope ? scope[i] : i;
      const a=point(indices[f*3]),b=point(indices[f*3+1]),c=point(indices[f*3+2]);
      const box=spatial.boxOf([a,b,c]);
      if (box.min[2]>depth || box.max[2]<-depth ||
          size.some((n,k)=>I.outside(box.min[k],box.max[k],n))) continue;
      box.min[2]=box.max[2]=0;
      faces.push({f,bounds:spatial.expand(box,1e-7)});
    }
    const index=spatial.pointIndex(faces), direction=V.mul(normal,-1);
    return point=>{
      const p=V.sub(point,at), candidates=[];
      index([V.dot(p,right),V.dot(p,up),0],row=>candidates.push(row.f));
      candidates.sort((a,b)=>a-b);
      return intersect(mesh,{origin:V.mad(point,normal,depth),direction,maxDistance:depth*2},
        {V,rayBox:spatial.rayBox,restSpace:true,candidates},hit=>{
          const cosine=V.dot(hit.normal,normal);
          return I.facing(cosine,+minFacing);
        });
    };
  }

  function sampleProjection(mesh, {vertices,weights}, {V}) {
    const {positions}=read(mesh), [a,b,c]=vertices.map(i=>positions.subarray(i*3,i*3+3));
    const area=V.cross(V.sub(b,a),V.sub(c,a));
    if (V.len(area)<=1e-12) return null;
    return {p:[0,1,2].map(k=>I.blend(a[k],b[k],c[k],point(weights))),n:V.norm(area)};
  }

  function clipUV(mesh, {min,max,material,face,clip:limit,uvSet='pigment'}) {
    const valid=(min,max)=>[min,max].every(point=>Array.isArray(point)&&point.length===2&&Array.from(point).every(Number.isFinite)) &&
        max.every((value,k)=>I.extent(min[k],value));
    if (!valid(min,max) || limit!==undefined&&!valid(limit?.min,limit?.max))
      throw new RangeError('Mesh UV clipping needs a finite ordered rectangle');
    const data=read(mesh), {indices,rest,materials,faceMaterials}=data, uvs=coordinates(data,uvSet), slot=materials.indexOf(material);
    if (material!==undefined && slot<0) throw new RangeError('Unknown mesh material '+material);
    const points=[], texture=[], triangles=[], anchors=[];
    const lo=limit ? min.map((n,k)=>Math.max(n,limit.min[k])) : min;
    const hi=limit ? max.map((n,k)=>Math.min(n,limit.max[k])) : max;
    function clip(polygon,axis,edge,sign) {
      const result=[];
      for (let i=0;i<polygon.length;i++) {
        const a=polygon[i], b=polygon[(i+1)%polygon.length];
        const {keep,split,fraction}=I.clip(a.uv[axis],b.uv[axis],edge,sign);
        if(keep)result.push(a);
        if(split){
          const mix=field=>a[field].map((n,k)=>I.mix(n,b[field][k],fraction));
          result.push({uv:mix('uv'),weights:mix('weights')});
        }
      }
      return result;
    }
    const scope=namedTriangles(data,face);
    const count=hi.every((n,k)=>n>lo[k]) ? scope?.length ?? mesh.triangles : 0;
    for (let i=0;i<count;i++) {
      const triangle=scope ? scope[i] : i;
      if (slot>=0 && (faceMaterials?.[triangle]??0)!==slot) continue;
      const vertices=Array.from(indices.subarray(triangle*3,triangle*3+3));
      let polygon=vertices.map((i,j)=>({uv:[uvs[i*2],uvs[i*2+1]],weights:[0,1,2].map(k=>Number(j===k))}));
      if ([0,1].some(axis=>polygon.every(({uv})=>uv[axis]<lo[axis]) || polygon.every(({uv})=>uv[axis]>hi[axis])))
        continue;
      for (let k=0;k<2;k++) polygon=clip(clip(polygon,k,lo[k],1),k,hi[k],-1);
      if (polygon.length<3) continue;
      const root=anchors.length, [a]=polygon;
      const faces=[];
      for (let i=1;i<polygon.length-1;i++) {
        const [b,c]=polygon.slice(i,i+2).map(row=>row.uv);
        if (Math.abs(I.area(pair(a.uv),pair(b),pair(c)))>1e-14) faces.push(root,root+i,root+i+1);
      }
      if (!faces.length) continue;
      if (triangles.length+faces.length>3*8192) throw new RangeError('A UV brush exceeds 8192 clipped mesh triangles');
      triangles.push(...faces);
      for (const {uv,weights} of polygon) {
        anchors.push({vertices,weights});
        texture.push(...uv.map((n,k)=>I.texture(n,min[k],max[k])));
        points.push(...[0,1,2].map(k=>I.blend(...vertices.map(i=>rest[i*3+k]),point(weights))));
      }
    }
    return {anchors, points:Float32Array.from(points), uvs:Float32Array.from(texture), triangles:Uint32Array.from(triangles)};
  }

  // Direct views and typed-array snapshots are host ABI operations. Pose
  // transitions and draw/source remapping are owned by nextPose and drawPlan.
  const revision=mesh=>read(mesh).revision;
  const layer=mesh=>read(mesh).layer;
  const valid=mesh=>Boolean(mesh?.[state]);
  function geometry(mesh){
    const {positions,indices}=read(mesh);
    return {positions:positions.slice(),indices:indices.slice()};
  }
  function sceneBounds(mesh){
    const {min,max}=read(mesh).bounds;
    return {min:min.slice(),max:max.slice()};
  }
  function sourceTriangle(mesh,triangle){
    const {drawTriangles}=read(mesh);
    if(Number.isSafeInteger(triangle)&&I.index(triangle,drawTriangles.length))return drawTriangles[triangle];
  }
  const build=creation(I,{Sprite,Mips,simulation,pose,read,state,array,every,name,unit,positionsOf,bounds,resolve,layout,channel});
  return {...build,revision,valid,layer,geometry,bounds:sceneBounds,sourceTriangle,uvAnchors,inspectUV,channelUV,clipUV,sampleProjection,pose,withPose,skin,trianglePigment,intersect,projector,rayQuery};
}
