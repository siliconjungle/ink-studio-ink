import {point} from './geometry-values.mjs';
import {installMerge} from './splats-merge.mjs';
export function installLod({provide,load,ink}){
  const I=ink('splats_lod');
  const finite=(v,lo,hi)=>Number.isFinite(v)&&v>=lo&&v<=hi;
  const name=s=>typeof s==='string'&&s.length<=256;
  const label=s=>name(s)||Number.isSafeInteger(s);
  const vector=p=>components(p,3,1e6);
  const cov=([a,b,c,d,e,f])=>({a,b,c,d,e,f});
  function components(values, length, limit) {
    if (!Array.isArray(values) || values.length !== length) return false;
    for (let i = 0; i < length; i++) if (!finite(values[i], -limit, limit)) return false;
    return true;
  }

  function covariance(raw) {
    if (!components(raw, 6, 1e12))
      throw new Error('Splat covariances need six finite symmetric components');
    if(!I.valid(cov(raw)))throw new Error('Splat covariance must be positive semidefinite');
  }
  function packSplats(input, { alphaScale = 3 } = {}) {
    const splats = Array.isArray(input) ? input : input?.splats;
    if (!Array.isArray(splats) || splats.length > 250000 || !finite(alphaScale, 1e-6, 10))
      throw new Error('Native splat packing needs a bounded static splat list');
    const data = new Float32Array(splats.length * 16);
    for (const [i, p] of splats.entries()) {
      if (!vector(p?.position) || !vector(p?.color) || !p.color.every(v => finite(v, 0, 1)) || !finite(p.opacity, 0, 1) ||
          (p.normal !== undefined && (!vector(p.normal) || !I.normal(point(p.normal)))) ||
          (p.owner !== undefined && !label(p.owner)) || (p.material !== undefined && !label(p.material)) ||
          (p.surface !== undefined && !name(p.surface)))
        throw new Error('Invalid native splat');
      covariance(p.covariance);
      if (p.target !== undefined) load('TargetSelectors.describe')(p.target);
      data.set(I.pack(point(p.position),point(p.color),cov(p.covariance),p.opacity,alphaScale),i*16);
    }
    return { count: splats.length, data, renderMetadata: load('SplatProvenance.fromRecords')(splats),
      ...(splats.some(row => row.id !== undefined) && { splatIds: Object.freeze(splats.map(row => row.id ?? null)) }) };
  }

  function compareCoverage(reference, preview, { threshold = 0.5, maxMissing = 0.001, maxExtra = 0.01 } = {}) {
    if (
      !(reference instanceof Float32Array) ||
      !(preview instanceof Float32Array) ||
      reference.length !== preview.length ||
      !finite(threshold, 1e-6, 1) ||
      !finite(maxMissing, 0, 1) ||
      !finite(maxExtra, 0, 1)
    )
      throw new TypeError('Coverage comparison needs matching Float32 frames and normalized thresholds');
    let t={foreground:0,missing:0,extra:0,ok:true};
    for(let i=0;i<reference.length;i+=4096){
      t=I.accumulate(Array.from(reference.subarray(i,i+4096)),Array.from(preview.subarray(i,i+4096)),threshold,t);
      if(!t.ok)throw new TypeError('Invalid coverage sample');
    }
    return I.coverage(t,maxMissing,maxExtra);
  }

  function compile(world, cell, { preserveOwners = [] } = {}) {
    const { count, data, renderMetadata: meta, fine, surfaceData, materialAlbedo, materialPixelStyles } = world;
    const owners = world.owners ?? meta?.objectIds, materials = world.materialIds ?? meta?.materialIds;
    const surfaceNormals = world.surfaceNormals ?? meta?.normals;
    if (!(cell > 0) || !Number.isFinite(cell)) throw new Error('Invalid splat interaction cell');
    if (!Number.isSafeInteger(count) || count < 0 || !data || data.length < count * 16)
      throw new Error('Invalid splat interaction world');
    if(count>=33554432)return null;
    const protectedOwners=new Set(preserveOwners),back=new Set(world.back||[]);
    const slots=(world.ownerIds??meta?.objects??[]).map(id=>protectedOwners.has(id));
    const ordered=new Uint8Array(count);
    for(const range of world.sortRanges||[])if(range.bias)ordered.fill(1,range.start,range.end);
    const rows=Array.from({length:count},(_,i)=>{
      const q=i*16,j=i*3,owner=owners?.[i]||0;
      return {p:point([data[q],data[q+1],data[q+2]]),alpha:data[q+3],flags:data[q+11],
        variance:[data[q+4],data[q+8],data[q+10]],normal:point([surfaceNormals?.[j]||0,surfaceNormals?.[j+1]||0,surfaceNormals?.[j+2]||0]),
        style:materialPixelStyles?.[i*4+1]||0,fine:fine?.[i*12+11]||0,
        locked:!!(slots[owner]||world.splatFootprints?.indices[i]||world.engraving?.indices[i]||ordered[i]||back.has(i)),
        labels:[owner,materials?.[i]||0,meta?.targetIds?.[i]||0,surfaceData?.[i*8]||0,materialAlbedo?.[i]||0,materialPixelStyles?.[i*4]||0]};
    });
    const plan=I.compile(rows,cell);
    return {cell,indices:Int32Array.from(plan.indices),representative:Int32Array.from(plan.representative),
      next:Int32Array.from(plan.next),scale:Uint8Array.from(plan.scale)};
  }
  function restore(level,edited,hidden,isHidden=()=>false){
    const next=Array.from(level.next);
    const {representatives,extras}=I.restore(Array.from(level.representative),next,[...edited,...hidden]);
    const skipped=new Set();
    for(const id of I.visit(next,representatives))if(isHidden(id))skipped.add(id);
    return {representatives:new Set(representatives),extras:Int32Array.from(extras.filter(id=>!skipped.has(id)))};
  }
  provide('KIT.procedural.lod.packSplats',packSplats);
  provide('KIT.procedural.lod.compareCoverage',compareCoverage);
  provide('KIT.splatInteractionDetail.compile',compile);
  provide('KIT.splatInteractionDetail.restore',restore);
  installMerge({ink,load,provide},I,{finite,name,label,vector,cov,covariance});
}
