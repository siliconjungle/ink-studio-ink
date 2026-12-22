// Stage topology, JS callbacks, stable part identifiers and weak caches
// stay with the host. The kernels consume numeric poses and immutable
// geometry, and return value records that can cross the native boundary.
import {point as vec,xyz as arr,axes,rows} from './geometry-values.mjs';

export function gravity(I,{V,world:{data:{check,vector}}}){
  const up=[0,1,0], zero=[0,0,0], forward=[0,0,-1], eps=1e-8;
  const range=(n,min,max)=>Number.isFinite(n)&&n>=min&&n<=max;
  const xyz=value=>vector(value)&&value.every(n=>range(n,-1e6,1e6));
  const direction=value=>xyz(value)&&V.len(value)>eps;
  const tangent=(v,axis)=>arr(I.tangent(vec(v),vec(axis)));
  const turn=(from,to,fraction=1)=>rows(I.turn(vec(from),vec(to),fraction));
  const basis=(axis,heading=forward)=>rows(I.basis(vec(axis),vec(heading)));
  function normalize(raw,fallback=[0,-9.81,0]){
    const acceleration=raw?.acceleration??fallback, angularVelocity=raw?.angularVelocity??zero, buoyancy=raw?.buoyancy??1;
    check(vector(acceleration)&&vector(angularVelocity)&&range(buoyancy,0,1000)&&
      (raw?.up===undefined||direction(raw.up)),'Invalid local gravity frame');
    const axis=raw?.up?V.norm(raw.up):V.norm(V.mul(acceleration,-1),up);
    return {acceleration,up:axis,angularVelocity,buoyancy};
  }
  function sample(query,name,point,fallback){
    const got=name&&query?.probe(name,point);
    if(got?.status!=='ok')return normalize(null,fallback);
    return normalize(Array.isArray(got.value)?{acceleration:got.value}:got.value,fallback);
  }
  const inertial=(frame,velocity)=>arr(I.inertial(vec(frame.acceleration),vec(frame.angularVelocity),vec(velocity)));
  const advance=(frame,velocity,seconds,force=zero)=>arr(I.advance(vec(frame.acceleration),
    vec(frame.angularVelocity),vec(velocity),seconds,vec(force)));
  function ray(clearance,origin,axis,distance){
    const skin=2e-5, stride=skin*.5;
    let t=0;
    for(let i=0;i<160&&t<=distance+skin;i++){
      const point=V.mad(origin,axis,Math.min(distance,t)), d=clearance(point);
      if(!Number.isFinite(d))return null;
      if(d<=skin){
        if(d<-.003)return null;
        const gradient=point.map((_,k)=>{
          const left=point.slice(),right=point.slice();
          left[k]-=skin;right[k]+=skin;
          return clearance(right)-clearance(left);
        });
        const hit=I.trace(vec(point),vec(axis),vec(gradient.every(Number.isFinite)?gradient:zero),d);
        return hit.hit?{point:arr(hit.point),normal:arr(hit.normal)}:null;
      }
      t+=Math.max(stride,d*.82);
    }
    return null;
  }

  function checkField(query,name){
    if(name===undefined)return;
    const field=query.field(name);
    check(field&&(field.role==='gravity-frame'||field.type==='vec3'&&field.units==='world/s^2'),
      'Gravity needs a frame or XYZ acceleration field: '+name);
  }
  return {sample,normalize,inertial,advance,turn,basis,tangent,ray,checkField};
}

export function colliders(I,K){
  const W=K.world, P=K.procedural, {V,M}=K, {check,record,vector}=W.data;
  const {clamp}=W.fields, {freeze}=P.data;
  const eps=1e-8, axisX=[1,0,0], down=[0,-1,0];
  const shapes=new WeakMap(), boxes=new WeakMap(), bends=new WeakMap(), poses=new WeakMap();
  const shapeKeys=new WeakMap(), flatShapes=new Map(), flatPoses=new Map(), facetedPairs=new Map();
  const xyz=point=>vector(point)&&point.every(n=>Math.abs(n)<=1e4);
  const positive=n=>Number.isFinite(n)&&n>=.005&&n<=1e4;
  const keys=(row,allowed)=>record(row)&&Object.keys(row).every(key=>allowed.includes(key));
  const length2=v=>V.dot(v,v);
  function remember(map,key,value) {
    if(map.size===32)map.delete(map.keys().next().value);
    map.set(key,value);
    return value;
  }
  function poly(vertices,faces,directions) {
    const edges=new Map();
    for(const face of faces)for(let i=0;i<face.length;i++){
      const a=face[i], b=face[(i+1)%face.length], key=Math.min(a,b)+'/'+Math.max(a,b);
      const row=edges.get(key)??{a,b,count:0};
      row.count++;
      edges.set(key,row);
    }
    check([...edges.values()].every(row=>row.count===2)&&new Set(faces.flat()).size===vertices.length,
      'Convex collider faces must form one closed shell');
    const pairs=[...edges.values()].map(({a,b})=>[a,b]), adjacent=vertices.map(()=>[]);
    for(const [a,b] of pairs){adjacent[a].push(b);adjacent[b].push(a);}
    const connected=new Set([0]);
    for(const i of connected)for(const j of adjacent[i])connected.add(j);
    check(connected.size===vertices.length,'Convex collider faces must share a connected shell');
    return {kind:'poly',vertices,faces,directions,edges:pairs};
  }
  function box(half,at=[0,0,0],turn=0) {
    const R=M.rot([0,1,0],turn), [x,y,z]=half;
    const vertices=[[-x,-y,-z],[x,-y,-z],[x,y,-z],[-x,y,-z],
      [-x,-y,z],[x,-y,z],[x,y,z],[-x,y,z]].map(p=>V.add(at,M.app(R,p)));
    const normals=[[0,0,-1],[0,0,1],[0,-1,0],[1,0,0],[0,1,0],[-1,0,0]].map(p=>M.app(R,p));
    return poly(vertices,P.pieces.boxFaces,normals);
  }
  function flatCapsule(a,b,radius) {
    const key=[...a,...b,radius].join(','), cached=flatShapes.get(key);
    if(cached)return cached;
    const axis=V.norm(V.sub(b,a)), right=V.perp(axis), front=V.cross(axis,right);
    const sides=16, arcs=4, vertices=[], faces=[];
    const directions=Array.from({length:sides},(_,i)=>{
      const angle=2*Math.PI*i/sides;
      return V.add(V.mul(right,Math.cos(angle)),V.mul(front,Math.sin(angle)));
    });
    function ring(center,r) {for(const direction of directions)vertices.push(V.mad(center,direction,r));}
    ring(a,radius);
    for(let i=0;i<arcs;i++){
      const angle=Math.PI*.5*i/arcs;
      ring(V.mad(b,axis,radius*Math.sin(angle)),radius*Math.cos(angle));
    }
    const tip=vertices.push(V.mad(b,axis,radius))-1;
    faces.push(directions.map((_,i)=>sides-1-i));
    for(let row=0;row<arcs;row++)for(let i=0;i<sides;i++){
      const j=(i+1)%sides, base=row*sides;
      faces.push([base+i,base+j,base+sides+j,base+sides+i]);
    }
    for(let i=0;i<sides;i++)faces.push([arcs*sides+i,arcs*sides+(i+1)%sides,tip]);
    const normals=faces.map(([i,j,k])=>V.norm(V.cross(V.sub(vertices[j],vertices[i]),V.sub(vertices[k],vertices[i]))));
    return remember(flatShapes,key,freeze({...poly(vertices,faces,normals),facetedKey:key}));
  }
  function component(raw) {
    check(record(raw),'Expected a collider part');
    if(raw.kind==='capsule'){
      check(keys(raw,['kind','a','b','radius','flatBottom'])&&xyz(raw.a)&&xyz(raw.b)&&positive(raw.radius)&&
        (raw.flatBottom===undefined||typeof raw.flatBottom==='boolean'),'Invalid capsule collider');
      if(raw.flatBottom){
        check(V.dist(raw.a,raw.b)>=eps,'A flat-bottom capsule needs distinct endpoints');
        return flatCapsule(raw.a,raw.b,raw.radius);
      }
      return {kind:'capsule',vertices:[raw.a,raw.b],radius:raw.radius};
    }
    if(raw.kind==='box'){
      check(keys(raw,['kind','at','half','turn'])&&vector(raw.half)&&raw.half.every(positive)&&
        xyz(raw.at??[0,0,0])&&Number.isFinite(raw.turn??0),'Invalid box collider');
      return box(raw.half,raw.at,raw.turn);
    }
    check(raw.kind==='convex'&&keys(raw,['kind','vertices','faces'])&&Array.isArray(raw.vertices)&&
      raw.vertices.length>=4&&raw.vertices.length<=24&&raw.vertices.every(xyz)&&Array.isArray(raw.faces)&&
      new Set(raw.vertices.map(p=>p.join('/'))).size===raw.vertices.length&&
      raw.faces.length>=4&&raw.faces.length<=32&&raw.faces.every(face=>Array.isArray(face)&&
        face.length>=3&&face.length<=24&&new Set(face).size===face.length),'Invalid bounded convex collider');
    P.pieces.convex(raw.vertices,raw.faces);
    const center=V.mul(raw.vertices.reduce(V.add),1/raw.vertices.length), normals=[];
    const faces=raw.faces.map(indices=>{
      const [a,b,c]=indices.map(i=>raw.vertices[i]), n=V.norm(V.cross(V.sub(b,a),V.sub(c,b)));
      const reverse=V.dot(n,V.sub(a,center))<0, face=reverse?indices.slice().reverse():indices;
      const normal=reverse?V.mul(n,-1):n;
      check(face.every((index,i)=>{
        const p=raw.vertices[index], q=raw.vertices[face[(i+1)%face.length]], edge=V.sub(q,p);
        return V.len(edge)>eps&&face.every(j=>V.dot(V.cross(edge,V.sub(raw.vertices[j],p)),normal)>=-eps);
      }),'A convex collider face needs an ordered convex boundary');
      normals.push(normal);
      return face;
    });
    return poly(raw.vertices,faces,normals);
  }
  function local(shape) {
    check(record(shape),'Expected a collider');
    let compiled=shapes.get(shape);
    if(compiled)return compiled;
    const raw=shape.kind==='compound'?shape.parts:[shape];
    check(Array.isArray(raw)&&raw.length>=1&&raw.length<=12&&
      (shape.kind!=='compound'||keys(shape,['kind','parts'])),'Invalid bounded collider compound');
    compiled=raw.map(component);
    const half=[0,1,2].map(i=>Math.max(...compiled.flatMap(part=>part.vertices.map(p=>Math.abs(p[i])+(part.radius??0)))));
    const output=freeze({parts:compiled,half});
    shapes.set(shape,output);
    return output;
  }
  function edgeVectors(points,edges) {
    const vectors=[];
    for(const [i,j] of edges){
      const d=V.sub(points[j],points[i]);
      if(length2(d)<=eps*eps)continue;
      const v=V.norm(d);
      if(!vectors.some(u=>Math.abs(V.dot(u,v))>1-1e-12))vectors.push(v);
    }
    return vectors;
  }
  function flatPose(part,rotation) {
    const key=part.facetedKey+'/'+rotation.join(','), cached=flatPoses.get(key);
    if(cached)return cached;
    const points=part.vertices.map(p=>M.app(rotation,p));
    return remember(flatPoses,key,{points,vectors:edgeVectors(points,part.edges)});
  }
  function bentParts(body){
    const {bend,half}=body, {axis,offsets}=bend, cached=bends.get(bend);
    if(cached?.half===half)return cached.parts;
    const boxShape=box(half), sections=offsets.length-1;
    const parts=offsets.slice(0,-1).map((_,i)=>{
      const vertices=boxShape.vertices.map(p=>{
        const index=i+Number(p[axis]>0), q=p.slice();
        q[axis]=(2*index/sections-1)*half[axis];
        return V.add(q,offsets[index]);
      });
      const normals=boxShape.faces.map(([a,b,c],i)=>{
        const n=V.norm(V.cross(V.sub(vertices[b],vertices[a]),V.sub(vertices[c],vertices[a])));
        return V.dot(n,boxShape.directions[i])<0?V.mul(n,-1):n;
      });
      return poly(vertices,boxShape.faces,normals);
    });
    bends.set(bend,{half,parts});
    return parts;
  }
  function geometry(body) {
    if(poses.has(body))return poses.get(body);
    let parts;
    if(body.bend)parts=bentParts(body);
    else if(body.collider)parts=local(body.collider).parts;
    else {
      if(!boxes.has(body.half))boxes.set(body.half,box(body.half));
      parts=[boxes.get(body.half)];
    }
    const result=parts.map((part,partId)=>{
      const flat=part.facetedKey===undefined?null:flatPose(part,body.rotation);
      const points=flat?flat.points.map(p=>V.add(body.position,p)):
        part.vertices.map(p=>V.add(body.position,M.app(body.rotation,p)));
      const radius=part.radius??0;
      const min=[0,1,2].map(i=>Math.min(...points.map(p=>p[i]))-radius);
      const max=[0,1,2].map(i=>Math.max(...points.map(p=>p[i]))+radius);
      const dirs=part.directions?.map(n=>M.app(body.rotation,n))??[];
      const faces=part.faces?.map((face,i)=>({ids:face,n:dirs[i]}))??[];
      const edges=part.edges??[[0,1]], vectors=flat?.vectors??edgeVectors(points,edges);
      return {kind:part.kind,part:partId,points,radius,faces,edges,vectors,min,max,
        flat,source:part,position:body.position,rotation:body.rotation};
    });
    const bounds={min:[0,1,2].map(i=>Math.min(...result.map(p=>p.min[i]))),
      max:[0,1,2].map(i=>Math.max(...result.map(p=>p.max[i])))};
    const built={parts:result,...bounds};
    poses.set(body,built);
    return built;
  }
  const numeric=new WeakMap();
  function shape(part){
    let ready=numeric.get(part);
    if(!ready){
      const points=part.points.map(vec);
      const planes=(part.faces??[]).map(({ids,n})=>({p:points[ids[0]],n:vec(n)}));
      const faces=(part.faces??[]).map(({ids})=>ids.map(i=>points[i]));
      ready={points,planes,faces};
      numeric.set(part,ready);
    }
    return ready;
  }
  function partDistance(part,point,fast=false){
    const p=vec(point),{points,planes,faces}=shape(part);
    if(part.kind==='capsule')return I.capsule_distance(p,...points,part.radius);
    const gap=I.plane_distance(planes,p);
    if(gap<=0||fast)return gap;
    let nearest=Infinity;
    for(let i=0;i<faces.length;i++){
      const q=I.near_face(p,faces[i],planes[i].n);
      nearest=Math.min(nearest,V.dist(point,arr(q.b)));
    }
    return nearest;
  }
  function distance(body,point,fast=false) {
    if(body.bend){
      const local=W.durability.unbendPoint(body,M.app(M.tr(body.rotation),V.sub(point,body.position)));
      const gap=I.box_distance(vec(local),vec(body.half));
      if(gap<=0||fast)return gap;
    }
    return Math.min(...geometry(body).parts.map(part=>partDistance(part,point,fast)));
  }
  function rayCapsule(part,from,dir,limit){
    const hit=I.ray_capsule(...shape(part).points,part.radius,vec(from),vec(dir),limit);
    return hit.hit?{t:hit.t,normal:arr(hit.normal)}:undefined;
  }
  function rayPoly(part,from,dir,limit){
    const hit=I.clip_ray(shape(part).planes,vec(from),vec(dir),limit);
    return hit.hit?{t:hit.t,normal:arr(hit.normal)}:null;
  }
  function ray(body,origin,axis,span) {
    const {parts}=geometry(body);
    return parts.flatMap(part=>{
      const hit=part.kind==='poly'?rayPoly(part,origin,axis,span):rayCapsule(part,origin,axis,span);
      if(!hit?.normal||V.dot(hit.normal,axis)>=-eps)return [];
      const point=V.mad(origin,axis,hit.t);
      if(parts.some(other=>other!==part&&partDistance(other,point,true)<-eps))return [];
      return [{point,distance:hit.t,normal:hit.normal,id:body.id,material:body.material,part:part.part}];
    }).sort((a,b)=>a.distance-b.distance||a.part-b.part);
  }
  function columns(body,x,z,low,high) {
    return ray(body,[x,high,z],down,high-low).map(({point,distance,...hit})=>({y:point[1],...hit}));
  }
  function projection(part,axis){
    return I.projection(shape(part).points,part.radius,vec(axis),0);
  }
  function visitAxes(a,b,test) {
    for(const f of a.faces)test(f.n);
    for(const f of b.faces)test(f.n);
    for(const u of a.vectors)for(const v of b.vectors){
      const cross=V.cross(u,v), length=V.len(cross);
      if(length>eps)test(V.mul(cross,1/length));
    }
  }
  function poseKey({source,rotation}) {
    if(!shapeKeys.has(source))shapeKeys.set(source,source.facetedKey!==undefined?`flat:${source.facetedKey}`:
      JSON.stringify([source.vertices,source.faces]));
    return shapeKeys.get(source)+'/'+rotation.join(',');
  }
  function axesAtOrigin(part) {
    const {source,rotation,edges,flat}=part;
    const points=flat?.points??source.vertices.map(p=>M.app(rotation,p));
    return {...part,points,vectors:flat?.vectors??edgeVectors(points,edges)};
  }
  function facetedContact(a,b,offset) {
    // Faceted domes have many candidate axes. The projection intervals depend on orientation only.
    const key=poseKey(a)+'|'+poseKey(b);
    let axes=facetedPairs.get(key);
    if(!axes){
      const left=axesAtOrigin(a), right=axesAtOrigin(b), seen=new Set();
      axes=[];
      visitAxes(left,right,axis=>{
        const rounded=axis.map(n=>Math.round(n*1e12));
        const sign=rounded.find(n=>n!==0)<0?-1:1, fingerprint=rounded.map(n=>n*sign).join(',');
        if(seen.has(fingerprint))return;
        seen.add(fingerprint);
        const {lo,hi}=projection(left,axis), {lo:min,hi:max}=projection(right,axis);
        axes.push({axis,forward:min-hi,backward:lo-max});
      });
      remember(facetedPairs,key,axes);
    }
    const delta=V.sub(V.sub(b.position,a.position),offset??[0,0,0]);
    let gap=-Infinity, normal;
    for(const {axis,forward,backward} of axes){
      const shift=V.dot(delta,axis);
      if(forward+shift>gap){gap=forward+shift;normal=axis;}
      if(backward-shift>gap){gap=backward-shift;normal=V.mul(axis,-1);}
    }
    return {gap,normal};
  }
  function sat(a,b,offset) {
    if(a.kind==='poly'&&b.kind==='poly'&&(a.source.facetedKey!==undefined||b.source.facetedKey!==undefined))
      return facetedContact(a,b,offset);
    let gap=-Infinity, normal;
    const left=shape(a).points,right=shape(b).points,shift=vec(offset??[0,0,0]);
    function test(axis){
      const q=I.separation(left,right,a.radius,b.radius,vec(axis),shift);
      if(q.gap>gap){gap=q.gap;normal=arr(q.normal);}
    }
    visitAxes(a,b,test);
    return {gap,normal};
  }
  function separation(a,b,offset) {
    if(a.kind==='poly'&&b.kind==='poly')return sat(a,b,offset);
    if(a.kind==='poly'){
      const inverse=separation(b,a,offset&&V.mul(offset,-1));
      return {gap:inverse.gap,normal:V.mul(inverse.normal,-1)};
    }
    const [p,q]=offset?a.points.map(v=>V.add(v,offset)):a.points;
    const start=vec(p),end=vec(q),{points,planes,faces}=shape(b);
    let pair;
    function take(next){if(!pair||next.d2<pair.d2)pair=next;}
    if(b.kind==='capsule')take(I.segments(start,end,...points));
    else{
      if(rayPoly(b,p,V.sub(q,p),1))return sat(a,b,offset);
      for(let i=0;i<faces.length;i++){
        take(I.near_face(start,faces[i],planes[i].n));
        take(I.near_face(end,faces[i],planes[i].n));
      }
      for(const [i,j] of b.edges)take(I.segments(start,end,points[i],points[j]));
    }
    const result=I.radial(pair,a.radius+b.radius,vec(a.vectors[0]??[0,0,0]),vec(b.vectors[0]??[0,0,0]));
    return {gap:result.gap,normal:arr(result.normal)};
  }
  const intersects=(a,b,offset=[0,0,0])=>a.min.every((n,i)=>n+Math.min(0,offset[i])<=b.max[i]+eps&&
    a.max[i]+Math.max(0,offset[i])>=b.min[i]-eps);
  function contact(a,b) {
    let best=null;
    for(const left of geometry(a).parts)for(const right of geometry(b).parts){
      if(!intersects(left,right))continue;
      const hit=separation(left,right);
      if(hit.gap<=eps&&(!best||hit.gap<best.gap))best={...hit,parts:[left.part,right.part]};
    }
    return best;
  }
  const separatedHeight=(a,b,dy)=>a.min[1]+Math.min(0,dy)>=b.max[1]-eps||
    a.max[1]+Math.max(0,dy)<=b.min[1]+eps;
  function sweep(a,b,delta,{allowSurfaceSlide=false}={}) {
    let best=null;
    for(const left of geometry(a).parts)for(const right of geometry(b).parts){
      if(allowSurfaceSlide&&separatedHeight(left,right,delta[1]))continue;
      if(!intersects(left,right,delta))continue;
      let time=0;
      for(let i=0;i<48;i++){
        const hit=separation(left,right,time?V.mul(delta,time):null), approach=V.dot(delta,hit.normal);
        if(approach<=eps)break;
        if(hit.gap<=eps||i===47){
          if(!best||time<best.time)best={...hit,time,parts:[left.part,right.part],...(i===47&&hit.gap>eps&&{limited:true})};
          break;
        }
        time+=hit.gap/approach;
        if(time>1||best&&time>=best.time)break;
      }
    }
    return best;
  }
  function sweepYaw(a,b,delta,turn) {
    return sweepTurn(a,b,delta,[0,1,0],turn,true);
  }
  function sweepRotation(a,b,delta,rotation) {
    const {axis,angle}=M.axisAngle(M.mul(rotation,M.tr(a.rotation)));
    if(!angle)return sweep(a,b,delta,{allowSurfaceSlide:true});
    return sweepTurn(a,b,delta,axis,angle,Math.hypot(axis[0],axis[2])<1e-8);
  }
  function sweepTurn(a,b,delta,axis,turn,upright) {
    const start=geometry(a), other=geometry(b), end=V.add(a.position,delta);
    const pairs=[], axes=upright?[0,2]:[0,1,2];
    let reach=0;
    for(const left of start.parts){
      const radius=left.radius+Math.max(...left.points.map(point=>upright?
        Math.hypot(point[0]-a.position[0],point[2]-a.position[2]):V.dist(point,a.position)));
      for(const right of other.parts){
        if(upright&&separatedHeight(left,right,delta[1])||
          axes.some(i=>Math.min(a.position[i],end[i])-radius>right.max[i]||
            Math.max(a.position[i],end[i])+radius<right.min[i]))continue;
        pairs.push([left.part,right]);
        reach=Math.max(reach,radius);
      }
    }
    if(!pairs.length)return null;
    // Each separating gap bounds the safe travel. Translation plus the outermost
    // point's angular travel bounds the displacement between samples.
    const travel=V.len(delta)+reach*Math.abs(turn);
    let time=0;
    for(let i=0;i<64;i++){
      const posed=time===0?start:geometry({...a,position:V.mad(a.position,delta,time),
        rotation:M.mul(M.rot(axis,turn*time),a.rotation)});
      let best;
      for(const [index,right] of pairs){
        const hit=separation(posed.parts[index],right);
        if(!best||hit.gap<best.gap)best={...hit,parts:[index,right.part]};
      }
      if(best.gap<=eps||i===63)return {...best,time,...(i===63&&best.gap>eps&&{limited:true})};
      if(!travel||time+best.gap/travel>=1)return null;
      time+=best.gap/travel;
    }
  }
  function capsuleColumn(a,b,radius,origin,low) {
    const hit=rayCapsule({points:[a,b],radius},origin,down,origin[1]-low);
    return hit&&{point:V.mad(origin,down,hit.t),normal:hit.normal};
  }
  return {local,geometry,distance,columns,ray,contact,sweep,sweepYaw,sweepRotation,capsuleColumn};
}

export function mechanics(I,{V,M,world:W},colliders){
  const Q=W.query,{check,vector,own}=W.data,prepared=new WeakMap();
  function distance(body,p){
    if(body.collider||body.bend)return colliders.distance(body,p);
    const local=M.app(geometry(body).inverse,V.sub(p,body.position));
    return I.box_distance(vec(local),vec(body.half));
  }
  function column(body,x,z,low,high){
    if(body.collider||body.bend)return colliders.columns(body,x,z,low,high)[0]??null;
    const q=I.box_column(axes(body.rotation),vec(body.position),vec(body.half),{x,y:high,z},low);
    return q.hit?{y:q.point.y,normal:arr(q.normal),id:body.id,material:body.material}:null;
  }
  function geometry(body) {
    let shape=prepared.get(body);
    if(shape)return shape;
    const {rotation,half}=body;
    const extent=[0,1,2].map(i=>half.reduce((sum,n,j)=>sum+Math.abs(rotation[i*3+j])*n,0));
    shape={extent,inverse:M.tr(rotation),bounds:null};
    prepared.set(body,shape);
    return shape;
  }
  function boundsOf(body) {
    if(body.collider||body.bend){
      const {min,max}=colliders.geometry(body);
      return {min,max,bounded:min.every(Number.isFinite)&&max.every(Number.isFinite)};
    }
    const shape=geometry(body);
    if(shape.bounds)return shape.bounds;
    const {position,rotation}=body, {extent,inverse}=shape, product=M.mul(rotation,inverse);
    const error=Math.max(...product.map((n,i)=>Math.abs(n-(i%4===0?1:0))));
    const scale=Math.max(1,...position.map(Math.abs),...extent), padding=scale*(1e-12+8*error);
    const min=position.map((n,i)=>n-extent[i]-padding), max=position.map((n,i)=>n+extent[i]+padding);
    const bounded=error<=1e-9&&[...min,...max].every(Number.isFinite);
    return shape.bounds={min,max,bounded};
  }
  function changedBounds(before,after) {
    const areas=[], geometry=['id','entity','position','rotation','half','bend','collider'];
    for(const key of new Set([...Object.keys(before),...Object.keys(after)])){
      const a=own(before,key)?before[key]:null, b=own(after,key)?after[key]:null;
      if(a===b||a&&b&&geometry.every(key=>W.data.equal(a[key],b[key])))continue;
      for(const body of [a,b])if(body){
        const {min,max,bounded}=boundsOf(body);
        if(!bounded)return null;
        areas.push({axes:'xyz',min,max});
      }
    }
    return areas;
  }
  function raycast(bodies,target,args,broad){
    const {direction,distance:limit=100}=args;
    check(target.point&&vector(direction)&&V.len(direction)>1e-8&&Number.isFinite(limit)&&limit>=0&&limit<=1e5,
      'Mechanical ray needs a start, direction and bounded distance');
    const axis=V.norm(direction), exclusions=new Set(args.exclude===undefined?[]:Array.isArray(args.exclude)?args.exclude:[args.exclude]);
    let best=null, rank=Infinity;
    function visit(body,index){
      if(exclusions.has(body.id)||exclusions.has(body.entity))return;
      const hit=colliders.ray(body,target.point,axis,best?.distance??limit)[0];
      if(hit&&(!best||hit.distance<best.distance||hit.distance===best.distance&&index<rank)){
        best=hit;rank=index;
      }
    }
    if(broad){
      const end=V.mad(target.point,axis,limit);
      const padding=Math.max(1,...target.point.map(Math.abs),limit)*1e-12;
      broad.overlap(target.point.map((n,i)=>Math.min(n,end[i])-padding),
        target.point.map((n,i)=>Math.max(n,end[i])+padding),row=>visit(row.value,row.rank));
    }else Object.values(bodies).forEach(visit);
    return best?Q.ok(best):Q.missing('no surface along ray','empty');
  }
  return {distance,column,changedBounds,raycast};
}

export function fabricContact(I,{V,world:W},colliders){
  const epsilon=1e-7, zero=[0,0,0], prepared=new WeakMap();

  function geometry(surfaces) {
    if(prepared.has(surfaces))return prepared.get(surfaces);
    const triangles=W.spatial.create(), strands=W.spatial.create();
    for(const shape of Object.values(surfaces)){
      if(!shape.support)continue;
      shape.faces.forEach((nodes,face)=>{
        if(!nodes)return;
        const vertices=nodes.map(i=>shape.points[i]), [a,b,c]=vertices;
        const data=I.triangle(vec(a),vec(b),vec(c),shape.radius);
        if(!data.valid)return;
        const {lift}=data,normal=arr(data.normal);
        const min=a.map((_,i)=>Math.min(a[i],b[i],c[i])),max=a.map((_,i)=>Math.max(a[i],b[i],c[i]));
        min[1]+=lift;max[1]+=lift;
        triangles.set(shape.id+'/'+face,{min,max,rank:face,value:{shape,face,nodes,data,normal}});
      });
      if(shape.kind==='rope')for(const [link,nodes] of shape.strands){
        const [a,b]=nodes.map(i=>shape.points[i]), {radius}=shape;
        const min=a.map((n,i)=>Math.min(n,b[i])-radius), max=a.map((n,i)=>Math.max(n,b[i])+radius);
        strands.set(shape.id+'/'+link,{min,max,rank:link,value:{shape,link,nodes,a,b,radius}});
      }
    }
    const result={triangles,strands};
    prepared.set(surfaces,result);
    return result;
  }
  const seat=(row,point,weights)=>({shape:row.shape.id,entity:row.shape.entity,material:row.shape.material,
    ...(row.face!==undefined?{face:row.face}:{link:row.link}),nodes:row.nodes,weights,point});

  function columns(surfaces,x,z,low,high,exclude) {
    const result=[], {triangles,strands}=geometry(surfaces);
    const min=[x-epsilon,low-epsilon,z-epsilon], max=[x+epsilon,high+epsilon,z+epsilon];
    triangles.overlap(min,max,({value:row})=>{
      if(row.shape.id===exclude||row.shape.entity===exclude)return;
      const q=I.cloth_column(row.data,x,z);
      if(q.hit&&q.p.y>=low&&q.p.y<=high)result.push({...seat(row,arr(q.p),arr(q.weights)),
        id:row.shape.id,y:q.p.y,normal:row.normal});
    });
    strands.overlap(min,max,({value:row})=>{
      if(row.shape.id===exclude||row.shape.entity===exclude)return;
      const {a,b,radius}=row, origin=[x,high,z];
      const hit=colliders.capsuleColumn(a,b,radius,origin,low);
      if(!hit||hit.normal[1]<.25)return;
      const t=I.segment_at(vec(hit.point),vec(a),vec(b));
      result.push({...seat(row,hit.point,[1-t,t]),id:row.shape.id,y:hit.point[1],normal:hit.normal});
    });
    return result.sort((a,b)=>b.y-a.y||a.id.localeCompare(b.id)||(a.face??a.link)-(b.face??b.link));
  }

  function sweep(surfaces,start,delta=zero,skin=0) {
    const end=V.add(start,delta), moving=skin===0;
    const min=start.map((n,i)=>Math.min(n,end[i])-epsilon), max=start.map((n,i)=>Math.max(n,end[i])+epsilon);
    max[1]+=skin;
    let best;
    geometry(surfaces).triangles.overlap(min,max,({value:row})=>{
      const q=I.cloth_sweep(row.data,vec(start),vec(delta),row.shape.radius,skin);
      if(!q.hit)return;
      const {time,gap}=q;
      if(best&&(time>best.time||time===best.time&&(gap>best.gap||gap===best.gap&&
        (row.shape.id>best.shape||row.shape.id===best.shape&&row.face>best.face))))return;
      best={...seat(row,arr(q.p),arr(q.weights)),time,gap,normal:V.mul(row.normal,-1)};
    });
    return best;
  }

  return {columns,sweep};
}

export function contactMotion(I,{V},C,fabricContact){
  const eps=1e-8, zero=[0,0,0], down=[0,-1,0];
  function prepare(bodies,roots,masses,{ground,onGround,fabric,onFabric,onContact,measure=false}={}) {
    const keys=Object.keys(bodies).sort(), groups=new Map();
    for(const key of keys){
      const root=roots[key];
      if(!root||bodies[root].fixed)continue;
      if(!groups.has(root))groups.set(root,[]);
      groups.get(root).push(key);
    }
    function shift(root,delta) {
      if(!groups.has(root))return;
      for(const key of groups.get(root)){
        const body=bodies[key];
        bodies[key]={...body,position:V.add(body.position,delta)};
      }
    }
    const velocity=root=>groups.has(root)?bodies[root].velocity:zero;
    function adjust(a,b,{normal,parts,surface},depth=0) {
      const ra=roots[a], rb=b===null?null:roots[b], wa=groups.has(ra)?1/masses[ra]:0, wb=groups.has(rb)?1/masses[rb]:0;
      const q=I.response(vec(velocity(ra)),vec(velocity(rb)),wa,wb,vec(normal),depth);
      const {speed}=q;
      if(speed>eps){
        onContact?.(a,b,normal,parts,q.impulse);
        if(wa)bodies[ra]={...bodies[ra],velocity:arr(q.va)};
        if(wb)bodies[rb]={...bodies[rb],velocity:arr(q.vb)};
        if(surface)onFabric?.(surface,a,speed*masses[ra]);
        else if(b===null)onGround?.(a,ra,speed);
      }
      if(depth>0){
        shift(ra,arr(q.da));
        shift(rb,arr(q.db));
      }
      return speed;
    }
    function floorHits(duration,visit) {
      if(ground===undefined)return;
      for(const key of keys){
        const root=roots[key];
        if(!groups.has(root))continue;
        const shape=C.geometry(bodies[key]),gap=shape.min[1]-ground;
        const time=I.floor_time(gap,velocity(root)[1],duration);
        if(time<0)continue;
        const part=shape.parts.find(part=>part.min[1]===shape.min[1]).part;
        visit(key,{normal:down,gap,time,parts:[part,-1]});
      }
    }
    function fabricHits(duration,visit) {
      if(!fabric?.length)return;
      for(const key of keys){
        const root=roots[key];
        if(!groups.has(root))continue;
        const {min,max,parts}=C.geometry(bodies[key]);
        const point=[(min[0]+max[0])*.5,min[1],(min[2]+max[2])*.5];
        const delta=V.mul(velocity(root),duration), skin=duration?0:Math.min(.12,(max[1]-min[1])*.5);
        for(const {system,surfaces} of fabric){
          const seat=fabricContact.sweep(surfaces,point,delta,skin);
          if(seat)visit(key,{...seat,parts:[parts.find(part=>part.min[1]===min[1]).part,-1],
            surface:{...seat,system}});
        }
      }
    }
    function candidates(duration,visit) {
      const sorted=keys.map(key=>{
        const at=C.geometry(bodies[key]), motion=V.mul(velocity(roots[key]),duration);
        return {key,motion,min:at.min.map((v,i)=>v+Math.min(0,motion[i])),
          max:at.max.map((v,i)=>v+Math.max(0,motion[i]))};
      }).sort((a,b)=>a.min[0]-b.min[0]||(a.key<b.key?-1:1));
      for(let i=0;i<sorted.length-1;i++)for(let j=i+1;j<sorted.length;j++){
        const a=sorted[i], b=sorted[j];
        if(b.min[0]>a.max[0]+eps)break;
        if(roots[a.key]===roots[b.key]||!groups.has(roots[a.key])&&!groups.has(roots[b.key]))continue;
        if([1,2].some(k=>b.min[k]>a.max[k]+eps||a.min[k]>b.max[k]+eps))continue;
        if(a.key<b.key)visit(a,b);
        else visit(b,a);
      }
    }
    function settle(iterations) {
      for(let i=0;i<iterations;i++){
        let moved=false;
        function solve(a,b,hit) {
          const depth=hit.gap<-eps?-hit.gap:0;
          const speed=adjust(a,b,hit,depth);
          moved ||= depth>0||speed>eps;
        }
        floorHits(0,(a,hit)=>solve(a,null,hit));
        fabricHits(0,(a,hit)=>solve(a,null,hit));
        candidates(0,(a,b)=>{
          const hit=C.contact(bodies[a.key],bodies[b.key]);
          if(hit)solve(a.key,b.key,hit);
        });
        if(!moved)break;
      }
    }
    function move(duration) {
      if(duration<=0)return;
      for(const root of groups.keys())shift(root,V.mul(velocity(root),duration));
    }
    function measureContact(a,b,contact){
      const ra=roots[a], rb=b===null?null:roots[b];
      const left=C.geometry(bodies[a]).parts[contact.parts[0]];
      const right=b===null?null:C.geometry(bodies[b]).parts[contact.parts[1]];
      const point=contact.surface?.point??(right?
        left.min.map((n,i)=>(Math.max(n,right.min[i])+Math.min(left.max[i],right.max[i]))*.5):
        [(left.min[0]+left.max[0])*.5,ground,(left.min[2]+left.max[2])*.5]);
      const surfaceVelocity=root=>groups.has(root)?arr(I.contact_velocity(vec(velocity(root)),
        vec(bodies[root].angular),vec(point),vec(bodies[root].position))):zero;
      const relative=V.sub(surfaceVelocity(ra),surfaceVelocity(rb));
      const slip=arr(I.tangent(vec(relative),vec(contact.normal)));
      const moved=groups.has(ra)?ra:rb, sign=moved===ra?1:-1, before=velocity(moved);
      return ()=>({point,slip,pointBasis:contact.surface?'surface':right?'overlap':'ground',
        impulse:V.mul(V.sub(before,velocity(moved)),sign*masses[moved])});
    }
    function sweep(dt,iterations) {
      let remaining=dt;
      const impacts=[];
      for(let round=0;round<64&&remaining>eps;round++){
        let first;
        function choose(a,b,contact) {
          if(!contact)return;
          if(!first||contact.time<first.contact.time||
            contact.time===first.contact.time&&(a<first.a||a===first.a&&(b??'')<(first.b??'')))
            first={a,b,contact};
        }
        floorHits(remaining,(a,hit)=>choose(a,null,hit));
        fabricHits(remaining,(a,hit)=>choose(a,null,hit));
        candidates(remaining,(a,b)=>choose(a.key,b.key,C.sweep(bodies[a.key],bodies[b.key],V.sub(a.motion,b.motion))));
        if(!first){move(remaining);return {impacts,limited:false};}
        const {a,b,contact}=first, travel=contact.time*remaining;
        move(travel);
        remaining-=travel;
        const measurement=measure?measureContact(a,b,contact):null;
        const speed=adjust(a,b,contact);
        const {system,shape,face}=contact.surface??{};
        impacts.push({a,b,parts:contact.parts,normal:contact.normal,at:1-remaining/dt,speed,
          ...(system&&{surface:{system,shape,face}}),...(measurement&&{measurement:measurement()})});
        if(contact.limited)return {impacts,limited:true};
        settle(iterations);
      }
      return {impacts,limited:remaining>eps};
    }
    return {settle,move,sweep};
  }
  return {prepare};
}
