import {numberValue} from './numeric-values.mjs';
export function installDrain({ink,provide,load}){
  const D=ink('portfield_drain'),N=ink('portfield_network');
  const vector = (p, size) => Array.isArray(p) && p.length === size && p.every(v => Number.isFinite(v) && Math.abs(v) <= 1e6);
  const validId = id => typeof id === 'string' && id.length > 0 && id.length <= 120;

  function analyze(height, options = {}) {
    const {
      bounds, origin = [0, 0], cell = 0.5, lakeAt, rain, maxCells = 80000,
      channelArea = 12 * cell * cell, wetnessArea = channelArea, distributed = false
    } = options;
    if (
      typeof height !== 'function' || !vector(origin, 2) || !vector(bounds?.min, 3) || !vector(bounds?.max, 3) ||
      bounds.min[0] >= bounds.max[0] || bounds.min[2] >= bounds.max[2] ||
      !Number.isFinite(cell) || cell < 1e-5 || cell > 1e5 ||
      ![channelArea, wetnessArea].every(n => Number.isFinite(n) && n > 0) ||
      !Number.isSafeInteger(maxCells) || maxCells < 4 || maxCells > 250000 || typeof distributed !== 'boolean' ||
      [lakeAt, rain].some(fn => fn !== undefined && typeof fn !== 'function')
    ) throw new Error('Invalid watershed field, lattice, callbacks or budget');

    const {w:columns,h:rows,sites}=D.domain(bounds.min,bounds.max,origin,cell,maxCells);
    if(!sites.length)throw new Error('Watershed lattice needs at least two samples per axis within its cell budget');
    const count=sites.length;
    const key=i=>sites[i].i+':'+sites[i].j;
    const coordinates=i=>[sites[i].x,sites[i].z];
    const grid={x:sites[0].x,z:sites[0].z,w:columns,h:rows,cell};
    const elevation=[],rainfall=[],lakeIds=new Array(count).fill(null),lakes=new Map();
    for (let i = 0; i < count; i++) {
      const [x, z] = coordinates(i),
        y = height(x, z),
        source = rain?.(x, z, y) ?? 1,
        lake = lakeAt?.(x, z, y);
      if (!Number.isFinite(y) || Math.abs(y) > 1e6 || !Number.isFinite(source) || source < 0 || source > 1e6)
        throw new Error('Watershed height and rainfall must be finite and within range');
      elevation[i] = y;
      rainfall[i]=source;
      if (lake == null) continue;
      const { id, level = null } = typeof lake === 'string' ? { id: lake } : lake;
      if (!validId(id) || (level !== null && (!Number.isFinite(level) || Math.abs(level) > 1e6)))
        throw new Error('Lake samples need an ID and an optional finite level');
      const prior = lakes.get(id);
      if (prior && prior.level !== level) throw new Error('Lake samples with the same ID need one level');
      if (!prior) lakes.set(id, { id, level, samples: 0 });
      lakeIds[i] = id;
      lakes.get(id).samples++;
    }
    const lakeKeys=new Map([...lakes.keys()].map((id,i)=>[id,i+1]));
    const flow=D.analyze(grid,elevation,rainfall,distributed);
    const network=N.network({flow,lakes:lakeIds.map(id=>lakeKeys.get(id)??0),threshold:channelArea},elevation,cell,wetnessArea);
    const scalar=data=>Float64Array.from(data,numberValue);
    const indices=(links,field)=>Int32Array.from(links,l=>l[field]===count?-1:l[field]);
    const fields=Object.freeze({elevation:scalar(elevation),terrainHeight:scalar(network.terrain),drainageHeight:scalar(flow.filled),
      accumulation:scalar(flow.area),receiver:indices(flow.links,'target'),outlet:Int32Array.from(flow.outlet),
      slope:Float64Array.from(flow.links,v=>numberValue(v.slope)),wetness:scalar(network.wetness),
      streamOrder:Uint8Array.from(network.stream),lakeIds:Object.freeze(lakeIds)});
    const freeze=load('KIT.procedural.data.freeze'),polyline=load('KIT.procedural.routes.polyline');
    const point=i=>[sites[i].x,lakes.get(lakeIds[i])?.level??fields.terrainHeight[i],sites[i].z];
    const nodes=new Map();
    function node(i){
      const lake=lakeIds[i],id=lake?JSON.stringify(['lake',lake]):'drain:'+key(i);
      if(!nodes.has(id))nodes.set(id,{id,lake,point:lake?null:point(i),incoming:[],outgoing:[]});
      return nodes.get(id);
    }
    const reaches=network.reaches.map(({start,first,end,order,upstreamArea,downstreamArea,indices})=>{
      const id='reach:'+key(start)+'>'+key(first),a=node(start),b=node(end);
      a.outgoing.push(id);b.incoming.push(id);
      return Object.freeze({id,from:a.id,to:b.id,route:polyline(indices.map(point)),order,upstreamArea,downstreamArea});
    });
    const catchments=network.catchments.map(i=>({id:'catchment:'+key(i),outlet:coordinates(i),accumulation:fields.accumulation[i]}));
    const names=['elevation','terrainHeight','drainageHeight','accumulation','wetness'];
    function sample(x,z){
      if(!Number.isFinite(+x)||!Number.isFinite(+z))return null;
      const q=N.sample(grid,+x,+z);
      if(!q.indices.length)return null;
      const values=N.interpolate(q,names.map(k=>q.indices.map(i=>fields[k][i])));
      const lakeId=fields.lakeIds[q.near];
      return {...Object.fromEntries(names.map((name,i)=>[name,numberValue(values[i])])),
        catchmentId:'catchment:'+key(fields.outlet[q.near]),streamOrder:fields.streamOrder[q.near],
        lakeId,lakeLevel:lakes.get(lakeId)?.level??null};
    }
    return Object.freeze({grid:freeze({origin:coordinates(0),cell,columns,rows}),sample,
      wetness:(x,z)=>sample(x,z)?.wetness??0,reaches:Object.freeze(reaches),nodes:freeze([...nodes.values()]),
      lakes:freeze([...lakes.values()]),catchments:freeze(catchments),
      distributed:distributed?Object.freeze({receiver:indices(flow.other,'target'),secondary:indices(flow.other,'secondary'),
        secondaryShare:Float64Array.from(flow.other,v=>v.share),accumulation:scalar(flow.accumulation)}):null,fields});
  }
  provide('KIT.procedural.hydrology.analyze',analyze);
}
