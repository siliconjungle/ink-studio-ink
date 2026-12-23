import {point,xyz} from './geometry-values.mjs';
import {pair,record} from './portmesh-subdivision.mjs';

export const finite=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
export const vector=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(n=>finite(n,-1e7,1e7));
export const id=s=>typeof s==='string'&&s.trim().length>0&&s.length<=96;
const zero=point([0,0,0]);

export function projections(I,api,docs,spatial,field,P){
  function direction(raw,label){
    if(!vector(raw)||I.vectorLength(point(raw))<1e-8)throw new TypeError(label+' needs a nonzero XYZ direction');
    return I.unitVector(point(raw));
  }
  function settings(raw){
    if(!record(raw,['maxDistance','direction','normal','minFacing','tolerance','pinTolerance','guideTolerance','maxDeviation']))
      throw new TypeError('Use retopology projection settings');
    const {maxDistance,normal,minFacing=.12,tolerance=Math.min(1e-5,maxDistance*.001),
      pinTolerance=maxDistance,guideTolerance=maxDistance*.5,maxDeviation}=raw;
    if(!finite(maxDistance,1e-6,1e4)||!finite(tolerance,1e-9,maxDistance*.25)||
        !finite(pinTolerance,tolerance,maxDistance)||!finite(guideTolerance,tolerance,maxDistance*2)||
        !finite(minFacing,0,1)||maxDeviation!==undefined&&!finite(maxDeviation,tolerance,maxDistance))
      throw new RangeError('Use bounded retopology snap, pin and guide distances and a facing cosine in [0, 1]');
    const along=raw.direction===undefined?null:direction(raw.direction,'Projection direction');
    const facing=normal!==undefined?direction(normal,'Surface normal'):along&&point(xyz(along).map(n=>-n));
    return {maxDistance,along,facing:facing??zero,minFacing:facing?minFacing:0,
      tolerance,pinTolerance,guideTolerance,maxDeviation};
  }
  function fieldProject(sample,{along,facing,minFacing,tolerance}){
    const value=p=>sample(...xyz(p));
    function derivative(p,h,divisor){
      const ds=I.sampleOffsets(p,h).map(value);
      if(ds.every(Number.isFinite))return I.gradient(ds,divisor);
    }
    function normalAt(p){
      const g=derivative(p,Math.max(tolerance,1e-6),1);
      if(!g)return;
      const normal=I.unitVector(g);
      if(I.accept(normal,facing,minFacing))return xyz(normal);
    }
    function directed(seed,limit){
      const steps=I.refinements(limit,tolerance),at=h=>I.along(seed,along,h);
      let prior=0,last;
      const roots=[];
      for(const height of I.sampleHeights(limit,tolerance)){
        const d=value(at(height)),sign=Number.isFinite(d)?I.crossingSign(d,tolerance):Math.sign(d);
        if(!sign)continue;
        if(prior&&prior!==sign){
          let a=last,b=height;
          for(let i=0;i<steps;i++){
            const mid=I.midpoint(a,b);
            if(value(at(mid))*prior>0)a=mid;else b=mid;
          }
          roots.push(I.midpoint(a,b));
        }
        prior=sign;
        last=height;
      }
      for(const h of roots)if(Math.abs(h)<=limit){
        const p=at(h),normal=normalAt(p);
        if(normal)return {point:xyz(p),normal,distance:Math.abs(h),residual:value(p)};
      }
      return null;
    }
    return (source,limit)=>{
      const seed=point(source);
      if(along)return directed(seed,limit);
      if(tolerance>=limit)return null;
      let p=seed,d=value(p);
      const h=Math.max(tolerance*.5,1e-7);
      for(let i=0;i<=24&&Number.isFinite(d);i++){
        if(Math.abs(d)<=tolerance){
          const normal=normalAt(p);
          return normal?{point:xyz(p),residual:d,iterations:i,normal,distance:I.distance(p,seed)}:null;
        }
        if(i===24)break;
        const g=derivative(p,h,2*h);
        if(!g)break;
        const next=I.candidates(seed,p,g,d,limit).find(q=>{
          const n=value(q);
          if(Number.isFinite(n)&&Math.abs(n)<Math.abs(d)){d=n;return true;}
          return false;
        });
        if(!next)break;
        p=next;
      }
      return null;
    };
  }
  function input(document,selection,side){
    const query=selection?.format===undefined?selection:{from:selection};
    const ids=selection===undefined?new Set(document.faces.map(f=>f.id)):new Set(api.select(document,{...query,convert:'faces'}).ids);
    const faces=document.faces.filter(f=>ids.has(f.id));
    const vertices=new Map(document.vertices.map(row=>[row.id,row]));
    const edges=new Set(faces.flatMap(f=>f.corners.map((c,i)=>pair(c.vertex,f.corners[(i+1)%f.corners.length].vertex))));
    const used=new Set(faces.flatMap(f=>f.corners.map(c=>c.vertex)));
    const doc=docs.read({id:document.id,faces,vertices:document.vertices.filter(v=>used.has(v.id)),
      edges:document.edges.filter(e=>edges.has(pair(...e.vertices)))});
    if(!doc.faces.length)throw new RangeError('Select at least one mesh face for each Boolean operand');
    const triangles=[],counts=new Map(),byId=new Map(faces.map(f=>[f.id,f]));
    for(const {face,local} of docs.trianglesOf(doc)){
      const corners=local.map(i=>face.corners[i]);
      const ps=corners.map(c=>vertices.get(c.vertex).position.map(Math.fround));
      const t=I.triangle(triangles.length,...ps.map(point));
      counts.set(face.id,(counts.get(face.id)??0)+1);
      const source=byId.get(face.id);
      triangles.push({face,source,side,i:t.id,attributes:corners,authored:corners.map(c=>vertices.get(c.vertex)),
        normal:xyz(t.normal),corners:corners.map(c=>c.id),bounds:spatial.boxOf(ps),t});
    }
    return {doc,triangles,vertices,ids,vertexIds:used,counts,bounds:spatial.boxOf(doc.vertices.map(v=>v.position))};
  }
  function prepare(doc,raw,options,context){
    const {kind,object,part}=raw??{};
    if(!['mesh','sdf','scan-proxy'].includes(kind)||object!==undefined&&!id(object)||part!==undefined&&(!id(part)||object===undefined))
      throw new TypeError('Choose a mesh, signed field, or registered scan proxy for retopology');
    const label={kind,...(object!==undefined&&{object}),...(part!==undefined&&{part})};
    if(kind==='sdf'){
      if(!record(raw,['kind','object','volume'])||(object===undefined)===(raw.volume===undefined))
        throw new TypeError('A retopology field needs a named SDF or a box or sphere volume');
      const sample=raw.volume?field(raw.volume):context.sdf?.(object);
      if(typeof sample!=='function')throw new RangeError('No signed form for retopology: '+object);
      const project=fieldProject(sample,options);
      return {label,batch:jobs=>jobs.map(({seed,limit})=>project(seed,limit))};
    }
    if(!record(raw,['kind','document','object','part','revision'])||raw.document!==undefined&&object!==undefined||
      kind==='scan-proxy'&&raw.document===undefined&&object===undefined)
      throw new TypeError('Use a topology document or named editable reference mesh');
    const source=object!==undefined?context.mesh?.(object,part):raw.document??doc;
    if(!source)throw new RangeError('No retained retopology mesh '+object);
    const surface=docs.read(source),revision=api.revision(surface);
    if(raw.revision!==undefined&&raw.revision!==revision)throw new RangeError('Stale retopology reference revision');
    if(!surface.faces.length)throw new RangeError('Select at least one mesh face for each Boolean operand');
    const vertices=new Map(surface.vertices.map(v=>[v.id,point(v.position)]));
    const triangles=Array.from(docs.trianglesOf(surface),({face,local})=>({face:face.id,corners:local.map(i=>face.corners[i])}));
    if(triangles.length>40000)throw new RangeError('The retopology reference exceeds 40000 triangles');
    const tree=P.prepare(triangles.map(t=>t.corners.map(c=>vertices.get(c.vertex))));
    const {along,facing,minFacing,tolerance}=options;
    const q={seed:zero,along:along??zero,directed:!!along,facing,minFacing,tolerance,limit:0};
    return {label:{...label,mesh:surface.id,revision},batch(jobs){
      const results=P.project(tree,q,jobs.map(({seed,limit})=>({seed:point(seed),limit})));
      return results.map(result=>{
        if(result.distance<0)return null;
        const row=triangles[result.id];
        return {point:xyz(result.p),normal:xyz(tree.rows[result.id].normal),distance:result.distance,
          face:row.face,triangle:row.corners.map(c=>c.id),barycentric:xyz(result.weights)};
      });
    }};
  }
  function intersections(document,tolerance,maxWork,selection){
    const {doc,vertices,triangles}=input(document);
    const health=api.health(doc,{maxPairs:Math.min(maxWork,250000),intersectionTolerance:tolerance,limit:1024,selection});
    const complete=health.work.intersectionsComplete&&!health.truncated.includes('selfIntersections');
    const lookup=new Map(triangles.map(row=>[JSON.stringify(row.corners),row]));
    const address=id=>point(vertices.get(id).position);
    const edges=f=>f.corners.map((c,i)=>pair(c.vertex,f.corners[(i+1)%f.corners.length].vertex));
    const findings=health.findings.selfIntersections.filter(issue=>{
      const [a,b]=issue.triangles.map(ids=>lookup.get(JSON.stringify(ids)));
      if(!a||!b)return true;
      const right=new Set(b.face.corners.map(c=>c.vertex)),boundary=new Set(edges(b.face));
      const shared=a.face.corners.filter(c=>right.has(c.vertex)).map(c=>address(c.vertex));
      const seams=edges(a.face).filter(key=>boundary.has(key)).map(key=>JSON.parse(key).map(address));
      return !I.onSeam(point(issue.point),shared,seams,[a.t,b.t],tolerance);
    });
    return {complete,findings};
  }
  return {settings,prepare,intersections,input};
}
