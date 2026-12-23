export function installCells({ink,load,provide}){
  const I=ink('portfield_cells');
  const point = p =>
    Array.isArray(p) && p.length === 2 && Array.from(p).every(v => Number.isFinite(v) && Math.abs(v) <= 1e6);
  const errors=['','Surface cells need a nonzero polygon area','Surface cell polygons need distinct vertices',
    'Surface cell polygons need nonzero edges','Surface cell clip polygons must be convex',
    'Surface cell clipping exceeds its work budget','Surface cell clipping exceeds its fragment budget',
    'Surface cells need 3 to 128 finite chart points per polygon','Surface cells need nonempty string keys',
    'Surface cells need a convex footprint or ordered inset bounds'];
  function shape(raw){
    if(!Array.isArray(raw)||raw.length<3||raw.length>128||!Array.from(raw).every(point))return {vertices:[],error:7};
    return I.convex(raw);
  }
  function domain(raw){
    const info=shape(raw);
    if(info.error)throw new Error(errors[info.error]);
    return info;
  }
  function clip(cells, { boundary, holes = [], budget = 8192, work = 250000 } = {}) {
    if (
      !Array.isArray(cells) ||
      !Array.isArray(holes) ||
      holes.length > 4096 ||
      !Number.isSafeInteger(budget) ||
      budget < 1 ||
      budget > 65536 ||
      cells.length > budget ||
      !Number.isSafeInteger(work) ||
      work < 1 ||
      work > 4000000
    ) throw new Error('Surface cell clipping needs bounded cells, holes and work budgets');
    const planes=boundary===undefined?[]:domain(boundary).planes;
    const cutouts=Array.from(holes,raw=>I.hole(domain(raw)));
    const labels=[];
    const paths=Array.from(cells,(cell,key)=>{
      const name=cell?.key??cell?.id;
      labels.push(name);
      if(typeof name!=='string'||!name)return {key,error:8,poly:[]};
      if(cell.polygon){
        const {error,vertices}=shape(cell.polygon);
        return {key,error,poly:vertices};
      }
      const {min,max}=cell.inset||{};
      if(!point(min)||!point(max)||min[0]>=max[0]||min[1]>=max[1])return {key,error:9,poly:[]};
      return {key,error:0,poly:I.inset(min,max)};
    });
    const {error,pieces}=I.clip(paths,planes,cutouts,work,budget);
    if(error)throw new Error(errors[error]);
    const grouped=new Map();
    for(const piece of pieces){
      const key=labels[piece.key];
      if(!grouped.has(key))grouped.set(key,{key,fragments:[]});
      grouped.get(key).fragments.push(piece.polygon);
    }
    return load('KIT.procedural.data.freeze')({cells:[...grouped.values()],fragmentCount:pieces.length});
  }

  function index(plan) {
    if (!Array.isArray(plan?.cells) || plan.cells.length > 65536)
      throw new Error('A surface cell index needs a bounded clipped plan');
    const byKey = new Map();
    let fragmentCount = 0;
    for (const cell of plan.cells) {
      if (typeof cell?.key !== 'string' || !cell.key || byKey.has(cell.key) ||
          !Array.isArray(cell.fragments) || !cell.fragments.length)
        throw new Error('Indexed surface cells need unique keys and clipped fragments');
      fragmentCount += cell.fragments.length;
      if (fragmentCount > 65536) throw new Error('Surface cell index exceeds its fragment budget');
      byKey.set(cell.key, cell);
    }
    function contains(key, at) {
      if (!point(at)) throw new Error('Cell lookup needs a finite chart point');
      const cell=byKey.get(key);
      return !!cell&&I.contains(cell.fragments,at);
    }
    function excluding(keys) {
      if ((!Array.isArray(keys) && !(keys instanceof Set)) || (keys.length ?? keys.size) > 65536)
        throw new Error('Surface cell exclusions need a bounded list of keys');
      const omitted = new Set(keys);
      for (const key of omitted) if (typeof key !== 'string' || !key)
        throw new Error('Surface cell exclusions need nonempty keys');
      const result=I.exclude(plan.cells.map(c=>c.fragments.length),plan.cells.map(c=>omitted.has(c.key)));
      return Object.freeze({cells:Object.freeze(result.indices.map(i=>plan.cells[i])),fragmentCount:result.count});
    }
    return Object.freeze({get:key=>byKey.get(key),contains,excluding});
  }
  provide('KIT.procedural.surfaceCells.clip',clip);
  provide('KIT.procedural.surfaceCells.index',index);
}
