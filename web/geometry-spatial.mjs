import {axes,bounds,box,point,pose,transform,vector,xyz} from './geometry-values.mjs';

export function transforms(I,M){
  function local(raw={}){
    const position=raw?.position||[0,0,0];
    const {rotation=0,scale=1}=raw||{};
    const angles=typeof rotation==='number'?[0,rotation,0]:rotation;
    const factors=typeof scale==='number'?[scale,scale,scale]:scale;
    if(!vector(position)||!vector(angles)||!vector(factors)||factors.some(x=>Math.abs(x)<1e-8))
      throw Error('Transforms need finite position/rotation and nonzero scale');
    return pose(I.local(point(position),point(angles),point(factors)));
  }
  function distanceScale(pose){
    const matrix=pose?.R;
    if(matrix?.length!==9||!Array.from(matrix).every(Number.isFinite))
      throw Error('Distance scaling needs a finite affine matrix');
    const determinant=M.det(matrix);
    if(!determinant||!Number.isFinite(determinant)||!M.inv(matrix).every(Number.isFinite))
      throw Error('Distance scaling needs an invertible matrix');
    const scale=I.distanceScale(axes(matrix));
    if(!Number.isFinite(scale)||scale<=0)throw Error('Distance scaling needs a finite nonzero bound');
    return scale;
  }
  return {
    local,distanceScale,
    point:(p,v)=>xyz(I.point(transform(p),point(v))),
    normal:(p,n)=>xyz(I.normal(transform(p),point(n))),
    inversePoint:(p,v)=>xyz(I.inversePoint(transform(p),point(v))),
    combine:(a,b)=>pose(I.combine(transform(a),transform(b))),
    bounds:(p,b)=>bounds(I.bounds(transform(p),box(b)))
  };
}

// Store object identity and callbacks on the host. Ink returns indices into
// these snapshots so an authored payload never enters the geometry program.
function tree(I,items,live,attach){
  function build(rows,parent){
    const split=I.branch(rows.map(row=>({bounds:row.bounds,rank:row.rank??0})),live);
    const node={parent,...bounds(split.bounds)};
    if(split.left.length){
      node.rows=null;
      node.children=[split.left,split.right].map(indices=>build(Array.from(indices,i=>rows[i]),node));
    }else{
      node.rows=rows;
      if(live)for(const row of rows)row.leaf=node;
    }
    attach?.(node);
    return node;
  }
  return items.length?build(items,null):null;
}
function visit(node,hits,match,interrupt=false){
  if(!node||!hits(box(node)))return true;
  if(node.rows){
    for(const row of node.rows)if(hits(row.bounds)&&match(row)===false&&interrupt)return false;
    return true;
  }
  return visit(node.children[0],hits,match,interrupt)&&visit(node.children[1],hits,match,interrupt);
}

export function spatial(I){
  function checked(value){
    if(!vector(value?.min)||!vector(value?.max)||!I.valid(box(value)))throw Error('Expected finite ordered spatial bounds');
    return box(value);
  }
  function contains(b,p){
    if(p.length>3)return false;
    return I.contains(b,point(p.length===3?p:[...p,...xyz(b.min).slice(p.length)]));
  }
  function ray(b,p,d,max){
    const hit=I.rayBox(b,point(p),point(d),max);
    return hit.hit?hit.near:null;
  }
  function pointIndex(records){
    const root=tree(I,records.map((record,rank)=>({bounds:checked(record.bounds),record,rank})),false);
    function lookup(p,match){
      visit(root,b=>contains(b,p),row=>match(row.record));
    }
    lookup.box=(query,match)=>visit(root,b=>I.overlap(b,box(query)),row=>match(row.record),true);
    lookup.ray=(origin,dir,stop,match)=>{
      visit(root,b=>ray(b,origin,dir,stop)!==null,row=>match(row.record));
    };
    return lookup;
  }
  function probeFootprint({cell=.5,budget=512}={}){
    if(!Number.isFinite(cell)||cell<=0||!Number.isSafeInteger(budget)||budget<1||budget>16384)
      throw Error('A probe footprint needs a positive cell size and bounded budget');
    const cells=new Map();
    let overflow;
    function record(p,radius=0){
      if(!vector(p)||!Number.isFinite(radius)||radius<0)throw Error('A probe needs a finite position and nonnegative radius');
      const v=point(p),region=I.expand({min:v,max:v},radius);
      if(!vector(xyz(region.min))||!vector(xyz(region.max)))throw Error('Probe bounds must stay finite');
      const key=xyz(I.cell(v,cell)).join('/');
      if(cells.has(key))cells.set(key,I.include(cells.get(key),region));
      else if(cells.size<budget)cells.set(key,region);
      else overflow=overflow?I.include(overflow,region):region;
    }
    function seal(){
      const snapshot=[...cells.values()];
      if(overflow)snapshot.push(overflow);
      const regions=Object.freeze(snapshot.map(({min,max})=>Object.freeze({
        min:Object.freeze(xyz(min)),max:Object.freeze(xyz(max))
      })));
      return Object.freeze({regions,intersects:b=>snapshot.some(region=>I.overlap(region,box(b)))});
    }
    return Object.freeze({record,seal});
  }
  return {
    pointIndex,probeFootprint,bounds:b=>bounds(checked(b)),
    contains:(b,p)=>contains(box(b),p),
    overlap:(a,b)=>I.overlap(box(a),box(b)),
    expand:(b,r)=>bounds(I.expand(box(b),r)),
    boxOf:points=>points.length?bounds(I.boxOf(points.map(point))):{min:Array(3).fill(Infinity),max:Array(3).fill(-Infinity)},
    rayBox:(b,p,d,max)=>ray(box(b),p,d,max)
  };
}
export function worldSpatial(I){
  function create(){
    const entries=new Map(),pending=new Set(),work={builds:0,refits:0,updates:0};
    let root,dirty=true,quality=0,energy=0;
    function rebuild(){
      energy=0;
      root=tree(I,[...entries.values()],true,node=>{
        node.weight=I.measure(box(node));
        energy+=node.weight;
      });
      quality=energy;
      pending.clear();
      work.builds++;
      dirty=false;
    }
    function prepare(){
      if(dirty)return rebuild();
      while(pending.size){
        const batch=[...pending];
        pending.clear();
        for(const node of batch){
          work.refits++;
          const b=I.enclose(node.rows?node.rows.map(r=>r.bounds):node.children.map(box));
          const next=bounds(b);
          if(node.min.every((x,i)=>x===next.min[i]&&node.max[i]===next.max[i]))continue;
          const weight=I.measure(b);
          energy+=weight-node.weight;
          Object.assign(node,next,{weight});
          if(node.parent)pending.add(node.parent);
        }
      }
      if(I.update(dirty,energy,quality,entries.size))rebuild();
    }
    function set(id,{min,max,value,rank}){
      let row=entries.get(id);
      if(!row){
        row={id,min,max,value,rank,leaf:null};
        Object.defineProperty(row,'bounds',{get:()=>box(row)});
        entries.set(id,row);
        dirty=true;
        return;
      }
      row.value=value;row.rank=rank;
      if(row.min.every((x,i)=>x===min[i]&&row.max[i]===max[i]))return;
      row.min=min;row.max=max;
      if(row.leaf)pending.add(row.leaf);
      work.updates++;
    }
    function remove(id){if(entries.delete(id))dirty=true;}
    function overlap(min,max,callback,scan=false){
      const b=box({min,max});
      const hits=region=>I.overlap(region,b);
      if(scan){
        for(const row of entries.values())if(hits(row.bounds))callback(row);
        return;
      }
      prepare();visit(root,hits,callback);
    }
    function nearest(p,exact){
      prepare();
      if(!root)return null;
      const q=point(p);
      let value=Infinity,best;
      const lower=node=>I.lowerBound(box(node),q);
      function search(node,bound){
        if(I.outside(bound,value,q))return;
        if(node.rows){
          for(const row of node.rows){
            if(I.outside(lower(row),value,q))continue;
            const score=exact(row,p);
            if(I.nearest(score,row.rank??0,value,!!best,best?.rank??0)){best=row;value=score;}
          }
        }else{
          const [left,right]=node.children,a=lower(left),b=lower(right);
          if(a<=b){search(left,a);search(right,b);}
          else{search(right,b);search(left,a);}
        }
      }
      search(root,lower(root));
      return best?{id:best.id,value}:null;
    }
    return Object.freeze({set,remove,overlap,nearest,work:()=>({...work})});
  }
  function grid(cell=4){
    const rows=new Set(),buckets=new Map();
    function address(p){
      const key=xyz(I.cell(point(p),cell));
      return key.every(Number.isSafeInteger)?key.join(','):null;
    }
    function insert(slot){
      if(!buckets.has(slot.cell))buckets.set(slot.cell,new Set());
      buckets.get(slot.cell).add(slot);
    }
    function detach(slot){
      const group=buckets.get(slot.cell);
      group.delete(slot);
      if(!group.size)buckets.delete(slot.cell);
    }
    function add(p,row){
      const slot={row,cell:address(p)};
      rows.add(slot);insert(slot);return slot;
    }
    function move(slot,p){
      const key=address(p);
      if(key===slot.cell)return;
      detach(slot);slot.cell=key;insert(slot);
    }
    function remove(slot){if(rows.delete(slot))detach(slot);}
    function overlap(min,max,lookup){
      const result=I.grid(box({min,max}),cell,rows.size);
      const inspect=items=>{for(const slot of items??[])lookup(slot.row);};
      if(result.scan)return inspect(rows);
      for(const p of result.cells)inspect(buckets.get(xyz(p).join(',')));
      inspect(buckets.get(null));
    }
    return {add,move,remove,overlap};
  }
  return {create,grid};
}
