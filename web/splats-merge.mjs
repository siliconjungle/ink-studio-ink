// Bridge for dynamic target metadata, spatial partitions and guard callbacks.
import {point,xyz} from './geometry-values.mjs';
const nativePartition=Symbol('native splat partition');
const EPS=1e-10;
const integer=(x,a,b)=>Number.isSafeInteger(x)&&x>=a&&x<=b;
const components=({a,b,c,d,e,f})=>[a,b,c,d,e,f];
const key=p=>xyz(p).join('/');
const compare=(a,b)=>a.score-b.score||a.a-b.a||a.b-b.b;
export function installMerge({ink,load,provide},L,{finite,name,label,vector,cov,covariance}){
  const I=ink('splats_merge');
  // A stable median split gives each leaf the same order as Studio's
  // selection pass. Keep host object identities out of the candidate kernel.
  function tree(nodes){
    const entries=[],samples=[];
    function visit(group){
      const box=I.bounds(group.map(n=>n.value.p));
      const e={box,first:samples.length,until:samples.length,end:0};
      entries.push(e);
      if(group.length<=12){
        for(const n of group)samples.push({p:n.value.p,id:n.first});
        e.until=samples.length;
      }else{
        const k=['x','y','z'][box.axis],mid=group.length>>>1;
        group.sort((a,b)=>a.value.p[k]-b.value.p[k]||a.first-b.first);
        visit(group.slice(0,mid));
        visit(group.slice(mid));
      }
      e.end=entries.length;
    }
    visit(nodes);
    return {entries,samples};
  }
  function mergeSplats(
    input,
    {
      target,
      ratio = 0.5,
      maxDistance = 0.16,
      minNormal = 0.9,
      maxColor = 0.18,
      maxError = 1.4,
      maxRadius = maxDistance * 1.65,
      viewDirections = [],
      silhouette = 0.17,
      lockSeams = true,
      seamDistance = maxDistance,
      maxSeamPairs = 1900000,
      maxPairs = 1900000,
      candidateLimit = 8,
      guard
    } = {}
  ) {
    const K=load('KIT'),P=K.procedural,TargetSelectors=load('TargetSelectors'),SplatProvenance=load('SplatProvenance');
    if (
      !Array.isArray(input) ||
      input.length > 250000 ||
      (target !== undefined && !integer(target, 0, input.length)) ||
      !finite(ratio, 0, 1) ||
      !finite(maxDistance, 1e-6, 1e4) ||
      !finite(seamDistance, 1e-6, 1e4) ||
      !finite(maxRadius, 1e-6, 1e5) ||
      !finite(minNormal, 0, 0.999999) ||
      !finite(maxColor, 1e-6, 3) ||
      !finite(maxError, 0, 1e6) ||
      !Array.isArray(viewDirections) ||
      viewDirections.length > 24 ||
      !viewDirections.every(v => vector(v) && K.V.len(v) > EPS) ||
      (guard !== undefined && typeof guard !== 'function') ||
      !finite(silhouette, 0, 1) ||
      typeof lockSeams !== 'boolean' ||
      !integer(maxSeamPairs, 1, 10000000) ||
      !integer(maxPairs, 1, 10000000) ||
      !integer(candidateLimit, 1, 64)
    )
      throw new Error('Splat LOD needs bounded samples, error and view controls');
    // Consecutive samples often have the same provenance. Keep only the last
    // key, including the native style partition and the full target selector.
    let lastGroup;
    function groupKey(owner, material, surface, binding, partition) {
      const targetKey = binding && SplatProvenance.targetKey(binding);
      if (lastGroup && owner === lastGroup.owner && material === lastGroup.material &&
          surface === lastGroup.surface && targetKey === lastGroup.targetKey && partition === lastGroup.partition)
        return lastGroup.key;
      const key = JSON.stringify([owner, material, surface, targetKey, partition]);
      lastGroup = { owner, material, surface, targetKey, partition, key };
      return key;
    }
    const views = viewDirections.map(v => I.unit(point(v))),
      goal = target ?? I.goal(input.length,ratio),
      ids = new Set(),
      grid = new Map(),
      work = { pairs: 0, seamPairs: 0, seamUnverified: 0, merged: 0, protected: 0, maxError: 0 },
      nodes = Array.from(input, (raw, i) => {
        const {
          id = String(i),
          position,
          normal,
          radius,
          opacity = 1,
          color,
          owner = '',
          material = '',
          surface = '',
          target,
          [nativePartition]: partition,
          protect = false
        } = raw ?? {};
        if (
          !name(id) ||
          !id.length ||
          ids.has(id) ||
          !vector(position) ||
          !vector(normal) ||
          K.V.len(normal) < EPS ||
          !vector(color) ||
          !color.every(v => finite(v, 0, 1)) ||
          !finite(opacity, 1e-8, 1) ||
          ![owner, material].every(label) || !name(surface) ||
          typeof protect !== 'boolean' ||
          (raw?.covariance === undefined && !finite(radius, 1e-6, 1e5))
        )
          throw new Error('Splat LOD records need stable IDs, geometry and normalized color');
        const binding = target === undefined ? undefined : P.data.freeze(K.authoring.data.clone(TargetSelectors.describe(target)));
        ids.add(id);
        if(raw.covariance!==undefined)covariance(raw.covariance);
        const value=I.init(point(position),point(normal),point(color),cov(raw.covariance??[0,0,0,0,0,0]),
          raw.covariance===undefined?radius:0,opacity,protect,views,silhouette);
        return {id,owner,material,surface,binding,first:i,group:groupKey(owner,material,surface,binding,partition),
          value,locked:value.locked,alive:true};
      });
    const count=nodes.length,limits={distance:maxDistance,color:maxColor,normal:minNormal,error:maxError};
    let seamChecked=count;
    if(lockSeams&&goal<count&&nodes.some(n=>n.group!==nodes[0].group)){
      const threshold=I.seamThreshold(seamDistance);
      for(const n of nodes){
        const id=key(I.cell(n.value.p,seamDistance));
        if(!grid.has(id))grid.set(id,{groups:new Map(),points:[]});
        const b=grid.get(id);
        b.points.push(n.value.p);
        if(!b.groups.has(n.group))b.groups.set(n.group,[]);
        b.groups.get(n.group).push(n);
      }
      for(const b of grid.values())b.box=I.bounds(b.points);
      scan:for(const n of nodes){
        if(n.locked)continue;
        adjacent:for(const cell of I.neighbors(n.value.p,seamDistance)){
          const b=grid.get(key(cell));
          if(!b||I.lower(n.value.p,b.box)>threshold)continue;
          for(const [id,others] of b.groups)if(id!==n.group)for(const other of others){
            if(work.seamPairs>=maxSeamPairs){seamChecked=n.first;break scan;}
            work.seamPairs++;
            if(I.nearby(n.value.p,other.value.p,seamDistance)){
              n.locked=other.locked=true;
              break adjacent;
            }
          }
        }
      }
      grid.clear();
    }
    for(const n of nodes)if(n.locked)work.protected++;else if(n.first>=seamChecked)work.seamUnverified++;
    let active=count,mergeLimited=false;
    while(!mergeLimited&&active>goal){
      const groups=new Map(),byFirst=[],queue=[];
      for(const n of nodes)if(n.alive&&!n.locked&&n.first<seamChecked){
        if(!groups.has(n.group))groups.set(n.group,[]);
        groups.get(n.group).push(n);
        byFirst[n.first]=n;
      }
      for(const group of groups.values()){
        if(group.length<2)continue;
        const {entries,samples}=tree(group);
        const batch=I.candidates(entries,samples,candidateLimit,maxDistance,maxPairs-work.pairs);
        work.pairs+=batch.pairs.length;
        for(const {a,b} of batch.pairs){
          const score=I.score(byFirst[a].value,byFirst[b].value,limits);
          if(score>=0)queue.push({a,b,score});
        }
        if(batch.limited){mergeLimited=true;break;}
      }
      const before=active;
      for(const pair of queue.sort(compare)){
        if(active<=goal)break;
        const a=byFirst[pair.a],b=byFirst[pair.b];
        if(!a.alive||!b.alive)continue;
        const value=I.merge(a.value,b.value,maxRadius);
        if(value.locked)continue;
        a.alive=b.alive=false;
        nodes.push({...a,alive:true,value,parts:[a,b]});
        active--;work.merged++;
        work.maxError=Math.max(work.maxError,pair.score);
      }
      if(before===active)break;
    }
    function records(selection){
      return P.data.freeze(selection.sort((a,b)=>a.first-b.first).map(n=>{
        const members=[],pending=[n];
        while(pending.length){
          const q=pending.pop();
          if(q.parts)pending.push(q.parts[1],q.parts[0]);else members.push(q.id);
        }
        const {id,owner,material,surface,binding,value}=n;
        return {id,position:xyz(value.p),normal:xyz(value.axis),covariance:components(value.cov),
          opacity:value.opacity,color:xyz(value.color),owner,material,surface,...(binding&&{target:binding}),protect:n.locked,members};
      }));
    }
    const result=(status,splats,work)=>P.data.freeze({status,splats,work});
    const splats = records(nodes.filter(n => n.alive));
    if (guard && work.merged) {
      const accepted = guard(splats);
      if (typeof accepted !== 'boolean') throw new TypeError('Splat LOD guard must return a boolean');
      if (!accepted)
        return result('coverage', records(nodes.slice(0, input.length)), { ...work, attemptedMerges: work.merged, merged: 0 });
    }
    const limited = mergeLimited || work.seamUnverified > 0;
    return result(active <= goal ? 'ok' : limited ? 'budget' : 'constrained', splats, work);
  }

  function reduceWorld(world, options) {
    if (!world || !integer(world.count, 0, 250000) || !(world.data instanceof Float32Array) || world.data.length < world.count * 16 ||
        world.anim || world.rest || world.pixAnchors || world.effectParticles?.length || world.sortRanges?.length)
      throw new TypeError('Native LOD needs a baked world without external per-splat animation or draw ranges');
    const { data, count, renderMetadata: meta, materialAlbedo, materialPixelStyles, opticalSplats, surfaceData, pix, fine, attr } = world;
    const index=load('TargetSelectors.index')(world);
    const samples = Array.from({ length: count }, (_, i) => {
      const q=i*16,metadata=index.row(i);
      const normal=Array.from(meta?.normals?.subarray(i*3,i*3+3)??[]);
      const styleCode=materialPixelStyles?.[i*4+1]||0;
      const baked=I.native(data[q+7],styleCode,point(normal.length===3?normal:[0,0,0]),data[q+3]);
      const {steps:shadeSteps,code:color,valid:validNormal}=baked;
      return { id: String(i), position: Array.from(data.subarray(q, q + 3)), normal: validNormal ? normal : [0, 1, 0],
        covariance: [4, 5, 6, 8, 9, 10].map(k => data[q + k]),
        opacity: baked.opacity,
        color: xyz(baked.color),
        owner: metadata.object ?? '', material: metadata.material ?? '', surface: metadata.surface ?? '',
        [nativePartition]: [meta?.objectIds?.[i] || 0, meta?.materialIds?.[i] || 0, meta?.targetIds?.[i] || 0,
          materialAlbedo?.[i] || 0, materialPixelStyles?.[i * 4] || 0, shadeSteps, shadeSteps ? color : 0].join('/'),
        protect: Boolean(world.splatLodProtected?.[i] || world.splatFootprints?.indices[i] || world.engraving?.indices[i]) || baked.protect || Boolean(data[q + 11] || opticalSplats?.[i * 12 + 3] || surfaceData?.[i * 8] ||
          pix?.[i * 8] || fine?.[i * 12 + 11] ||
          attr?.subarray(i * 4, i * 4 + 4).some(Boolean)) };
    });
    const reduced = mergeSplats(samples, options);
    const result = load('SplatProvenance.subset')(world, reduced.splats.map(row => Number(row.id)));
    for (let i = 0; i < reduced.splats.length; i++) {
      const row = reduced.splats[i];
      if (row.members.length < 2) continue;
      // Merged dabs still cover the solid footprint of their original samples.
      const alpha=I.density(data[Number(row.id)*16+3],row.opacity);
      result.data.set(L.pack(point(row.position),point(row.color),cov(row.covariance),alpha,1),i*16);
      result.renderMetadata.normals.set(row.normal, i * 3);
    }
    result.lod = load('KIT.procedural.data.freeze')({ status: reduced.status, sourceCount: count, ...reduced.work });
    return result;
  }


  provide('KIT.procedural.lod.mergeSplats',mergeSplats,{partial:true});
  provide('KIT.procedural.lod.reduceWorld',reduceWorld,{partial:true});
}
