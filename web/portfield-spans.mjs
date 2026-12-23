import {numberValue} from './numeric-values.mjs';
export function installSpans({ink,load,provide,original}){
  const I=ink('portfield_spans'),S=ink('portfield_scheduler');
  const prefix='KIT.procedural.verticalSpans.';
  const finite = Number.isFinite;
  const vector = (v, n, test = finite) => Array.isArray(v) && v.length === n && Array.from(v).every(test);
  const scalar = v => finite(v) && finite(Math.fround(v));
  const name = v => typeof v === 'string' && v.length > 0;
  const tileBakes = new WeakMap();
  const zero = Object.freeze([0, 0, 0]);
  const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const kindOK = kind => kind === 'air' || kind === 'solid' || kind === 'water';

  function domain(raw, resolution) {
    if (!vector(raw?.min, 3, scalar) || !vector(raw?.max, 3, scalar) ||
        !vector(resolution, 2, n => Number.isSafeInteger(n) && n > 0) ||
        resolution[0] * resolution[1] > 65536)
      throw new RangeError('Vertical spans need finite XYZ bounds and a grid of up to 65536 columns');
    const grid=I.domain({min:raw.min,max:raw.max},...resolution);
    const {min,max,dx,dz}=grid;
    if (max.some((v, i) => v <= min[i] || !scalar(v - min[i])) || !dx || !dz ||
        min[0] + dx === min[0] || min[2] + dz === min[2])
      throw new RangeError('Vertical spans need positive, representable extents');
    return grid;
  }
  function tag(raw) {
    const { kind = 'air', id = null, material = null, current = zero } = raw;
    if (!kindOK(kind) || !(id === null || name(id)) || !(material === null || name(material)) ||
        !vector(current, 3, scalar) || (kind !== 'water' && current.some(v => v !== 0)))
      throw new TypeError('A span needs a kind, optional ID and material, and finite XYZ water current');
    return { kind, id, material, current: current.map(Math.fround) };
  }

  function create({ bounds, resolution = [1, 1], sample, maxSpans = 524288 } = {}) {
    if (typeof sample !== 'function' || !Number.isSafeInteger(maxSpans) || maxSpans < 1 || maxSpans > 4000000)
      throw new TypeError('Vertical spans need a column sampler and a bounded span budget');
    const grid=domain(bounds,resolution);
    // The native grid registry is private. Feed it the already coalesced
    // columns so existing navigation and renderer clients recognize them.
    return original(prefix+'create')({bounds,resolution,maxSpans,sample(_x,_z,x,z){
      const column=sample(...I.center(grid,x,z),x,z);
      if(!Array.isArray(column)||column.length>maxSpans)
        throw new TypeError('Column sampler must return a bounded span array');
      const labels=new Map(),palette=[];
      const intern=raw=>{
        const value=tag(raw),key=JSON.stringify(value);
        if(!labels.has(key))labels.set(key,palette.push(value)-1);
        return labels.get(key);
      };
      intern({});
      let last=grid.min[1];
      const spans=Array.from(column,row=>{
        if(!scalar(row?.min)||!scalar(row?.max))throw new TypeError('Span endpoints must be finite');
        const min=Math.fround(row.min),max=Math.fround(row.max);
        if(min<last||max<=min||max>grid.max[1])throw new RangeError('Column spans must be ordered, disjoint and in bounds');
        last=max;
        return {min,max,label:intern(row)};
      });
      return I.pack(spans,grid.min[1],grid.max[1]).map(({min,max,label})=>({min,max,...palette[label]}));
    }});
  }
  function bake({ bounds, resolution = [1, 1], solid, volumes = [], step = 0.25, refine = 18, maxSamples = 4000000, maxSpans } = {}) {
    const grid = domain(bounds, resolution), { min, max, nx, nz } = grid;
    if (typeof solid !== 'function' || !Array.isArray(volumes) || volumes.length > 64 ||
        !finite(step) || step <= 0 || !Number.isSafeInteger(refine) || refine < 1 || refine > 32 ||
        !Number.isSafeInteger(maxSamples) || maxSamples < 1)
      throw new TypeError('Span baking requires a solid SDF, bounded volume fields and sample controls');
    const seen = new Set();
    const input = Array.from(volumes, raw => {
      if (!name(raw?.id) || seen.has(raw.id) || raw.kind !== 'air' && raw.kind !== 'water' ||
          typeof raw.field !== 'function' || !Number.isSafeInteger(raw.priority ?? 0) ||
          raw.current !== undefined && typeof raw.current !== 'function' && !vector(raw.current, 3, scalar))
        throw new TypeError('Volume rules need unique IDs, signed fields and medium priorities');
      seen.add(raw.id);
      return { ...raw, priority: raw.priority ?? 0 };
    }).sort((a,b)=>compare(a.id,b.id));
    const rules=S.requests(input.map(({priority},id)=>({id,priority})),input.length,0,true).map(({id})=>input[id]);
    const steps=I.steps(grid,step,rules.length+1,maxSamples);
    if(!steps)throw new RangeError('Vertical span bake exceeds its sample budget');
    const fields = [solid, ...rules.map(row => row.field)];
    let work = 0;
    function probe(field, x, y, z) {
      if (++work > maxSamples) throw new RangeError('Vertical span bake exceeds its sample budget');
      const value = field(x, y, z);
      if (!finite(value)) throw new TypeError('Span fields must return finite signed distances');
      return value < 0;
    }
    return create({ bounds, resolution, maxSpans, sample(x, z) {
      const events = [];
      const inside = fields.map(field => probe(field, x, min[1], z)), current = inside.slice();
      let last=min[1];
      for(let j=1;j<=steps;j++){
        const y=I.height(min[1],max[1],j,steps);
        for(const [i,field] of fields.entries()){
          const state=probe(field,x,y,z);
          if(state===current[i])continue;
          let interval=I.interval(last,y);
          for(let k=0;k<refine;k++)interval=I.refine(interval,probe(field,x,interval.mid,z)===state);
          events.push({y:I.rounded(interval.mid),i,state});
          current[i]=state;
        }
        last=y;
      }
      return I.segments(events,inside,min[1],max[1]).map(({min,max,mid,id})=>{
        if(!id)return {min,max,kind:'solid'};
        const rule=rules[id-1];
        return {min,max,kind:rule.kind,id:rule.id,material:rule.material,
          current:typeof rule.current==='function'?rule.current(x,mid,z):rule.current};
      });
    }});
  }
  const geometry=grid=>({min:grid.bounds.min,max:grid.bounds.max,nx:grid.resolution[0],nz:grid.resolution[1],
    dx:grid.cell[0],dz:grid.cell[1]});
  const same=(a,b)=>a.every((v,i)=>v===b[i]);
  const boundsOK=box=>vector(box?.min,3)&&vector(box?.max,3)&&box.min.every((v,i)=>v<=box.max[i]);
  function sameGrid(a,b){
    if(!I.sameDomain(geometry(a),geometry(b))||a.count!==b.count)return false;
    const tags=new Map();
    function data(grid){
      const {offsets,heights,labels,palette}=grid.pack();
      return {offsets:Array.from(offsets),heights:Array.from(heights),labels:Array.from(labels),
        palette:palette.map(row=>{
          const key=JSON.stringify(row);
          if(!tags.has(key))tags.set(key,tags.size);
          return tags.get(key);
        })};
    }
    return I.equal(data(a),data(b));
  }
  function bakeTiles({ tiles, previous, dirtyBounds, solid, volumes, step, refine, maxSamples, maxSpans } = {}) {
    const old = tileBakes.get(previous);
    if(previous!==undefined&&!old)return original(prefix+'bakeTiles')({tiles,previous,dirtyBounds,solid,volumes,step,refine,maxSamples,maxSpans});
    if (!Array.isArray(tiles) || tiles.length > 4096 || typeof solid !== 'function' ||
        previous !== undefined && !old || dirtyBounds !== undefined &&
        (!Array.isArray(dirtyBounds) || !Array.from(dirtyBounds).every(boundsOK)))
      throw new TypeError('A tiled span bake needs tile descriptions, a solid field and optional dirty bounds');
    const controls = [step, refine, maxSamples, maxSpans, volumes];
    const incremental = old && dirtyBounds && same(controls, old.controls);
    const byId = new Map(), rebuilt = [], changed = [];
    let samples = 0;
    for (const tile of tiles) {
      if (!name(tile?.id) || byId.has(tile.id)) throw new TypeError('Span tiles need unique IDs');
      const shape = domain(tile.bounds, tile.resolution ?? [1, 1]), cached = incremental ? old.byId.get(tile.id) : null;
      if(cached&&I.reuse(geometry(cached),shape,dirtyBounds.map(({min,max})=>({min,max})))){
        byId.set(tile.id, cached);
        continue;
      }
      const grid = bake({ bounds: tile.bounds, resolution: tile.resolution, volumes, step, refine, maxSamples, maxSpans,
        solid(x, y, z) {
          samples++;
          return solid(x, y, z);
        }
      });
      const retained = cached && sameGrid(cached, grid);
      byId.set(tile.id, retained ? cached : grid);
      rebuilt.push(tile.id);
      if (!retained) changed.push(tile.id);
    }
    const result = load('KIT.procedural.data.freeze')({ ids: [...byId.keys()], tiles: Object.freeze([...byId.values()]),
      work: { samples, rebuilt, changed, removed: old ? [...old.byId.keys()].filter(id => !byId.has(id)) : [] } });
    tileBakes.set(result, { byId, controls });
    return result;
  }

  function layout(tiles, origin) {
    if (!Array.isArray(tiles) || !tiles.length || tiles.length > 4096 ||
        !Array.from(tiles).every(tile => original(prefix+'isGrid')(tile) &&
          [...tile.bounds.min, ...tile.bounds.max].every(v => Math.abs(v) <= 1e6)) ||
        origin !== undefined && !vector(origin, 2, v => finite(v) && Math.abs(v) <= 1e6))
      throw new TypeError('Expected span tiles with finite, bounded coordinates and an optional XZ origin');
    const [dx, dz] = tiles[0].cell;
    const result=I.layout(tiles.map(geometry),origin??[],dx,dz);
    const entries=result.entries.map(({x0,z0,nx,nz,error},i)=>{
      if(error===1)throw new RangeError('Span tiles must share an aligned XZ lattice');
      if(error===2)throw new RangeError('Span tiles must share the same cell size');
      x0=numberValue(x0);z0=numberValue(z0);
      return {grid:tiles[i],nx,nz,x0,z0,key:x0+'/'+z0};
    });
    return {dx,dz,phase:result.phase.map(numberValue),entries};
  }
  for(const [key,fn] of Object.entries({create,bake,bakeTiles}))provide(prefix+key,fn,{partial:true});
  provide(prefix+'layout',layout);
}
