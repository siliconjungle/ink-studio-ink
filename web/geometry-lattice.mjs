import {box} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

// The public keys remain Studio's frozen field functions. Foreign fields
// can still supply their own grid through the host's private registry.
const records=new WeakMap();
export function rememberLattice(module,source,plan){
  if(!module||plan.work<16)return;
  let state;
  const field=()=>state??=queries(module,source,plan);
  records.set(source,{grid:()=>field().grid(),bricks:()=>field().bricks(),checked:time=>field().checked(time)});
}
export function latticeGrid(source,fallback){
  const entry=records.get(source);
  return entry?entry.grid():fallback?.(source);
}
export const brickSampler=source=>records.get(source)?.bricks?.()??source;
export const checkedLattice=(source,time)=>records.get(source)?.checked?.(time);

function scalar(result){
  const value=numberValue(result);
  if(!Number.isFinite(value))throw new RangeError('Signed distance sample must be finite');
  return value;
}
function queries(module,source,plan){
  const I=module.functions,g=I.grid(box(source.bounds));
  // Tags only affect ownership. Keep the original ordered plan for tag
  // queries and retain a smaller distance program for repeated evaluations.
  const ops=plan.ops.filter(op=>op.kind!=='tag');
  const full=retained(module,ops,ops.length<=1024);
  const shared=new Map();
  let retainedOps=0,select,raw;
  function compiler(){
    const local=new Map();
    let misses=0,pruned=false;
    return (brick,compile)=>{
      if(!brick.valid)return full;
      const known=local.get(brick.key);
      if(known)return known;
      if(!compile||(!pruned&&misses>=12))return full;
      select??=full('selectOps');
      const selected=select(brick.center,g.radius);
      if(selected.length===ops.length){
        misses++;
        local.set(brick.key,full);
        return full;
      }
      pruned=true;
      const key=selected.join(',');
      let program=shared.get(key);
      // Bound per-source retained programs independently of the number of
      // occupied bricks. Falling back to the full Ink plan is exact.
      if(!program&&shared.size<64&&retainedOps+selected.length<=4096){
        program=retained(module,selected.map(i=>ops[i]),selected.length<=1024);
        retainedOps+=selected.length;
        shared.set(key,program);
      }
      local.set(brick.key,program??full);
      return program??full;
    };
  }
  function reader(resolve,time){
    return (x,y,z)=>{
      if(!Number.isFinite(x)||!Number.isFinite(y)||!Number.isFinite(z))return scalar(source(x,y,z,time));
      const p={x,y,z};
      return scalar(resolve(p)('sample')(p));
    };
  }
  function sparse(time){
    const get=compiler(),visits=new Uint8Array(g.nx*g.ny*g.nz);
    return reader(p=>{
      if(!g.valid)return full;
      const brick=I.locate(g,p);
      if(!brick.valid)return full;
      if(visits[brick.key]<7){visits[brick.key]++;return full;}
      return get(brick,true);
    },time);
  }
  function spans(coordinates,axis){
    const runs=[];
    for(let i=0;i<coordinates.length;i+=2048){
      const page=Array.from(coordinates.slice(i,i+2048));
      for(const run of I.spans(g,axis,page,i)){
        const previous=runs.at(-1);
        if(previous?.id===run.id)previous.end=run.end;
        else runs.push(run);
      }
    }
    return runs;
  }
  function dense(time,charge){
    if(!g.valid)return;
    const get=compiler(),read=reader(p=>get(I.locate(g,p),false),time);
    function fill(xs,ys,zs,out){
      charge?.(out.length);
      const xr=spans(xs,0),yr=spans(ys,1),zr=spans(zs,2);
      const points=[],indices=[];
      let active=full;
      function flush(){
        if(!points.length)return;
        const values=active('batch')(points);
        for(let i=0;i<values.length;i++)out[indices[i]]=scalar(values[i]);
        points.length=indices.length=0;
      }
      for(const z of zr)for(const y of yr)for(const x of xr){
        const count=(x.end-x.first)*(y.end-y.first)*(z.end-z.first);
        const program=count>=8?get(I.brick(g,x.id,y.id,z.id),true):full;
        if(program!==active){flush();active=program;}
        for(let k=z.first;k<z.end;k++)for(let j=y.first;j<y.end;j++){
          const offset=xs.length*(j+ys.length*k);
          for(let i=x.first;i<x.end;i++){
            points.push({x:xs[i],y:ys[j],z:zs[k]});
            indices.push(offset+i);
            if(points.length===32)flush();
          }
        }
      }
      flush();
    }
    return {fill,sample(x,y,z){charge?.(1);return read(x,y,z);}};
  }
  function checked(time){
    let remaining=120e6;
    function charge(n){
      remaining=numberValue(I.charge(remaining,plan.work,n));
      if(remaining<0)throw new RangeError('Signed field exceeds its sampling work budget');
    }
    const read=sparse(time);
    const sample=(x,y,z)=>{charge(1);return read(x,y,z);};
    records.set(sample,{grid:()=>dense(time,charge)});
    return sample;
  }
  return {grid:()=>raw??=dense(undefined),bricks:()=>g.valid?sparse(undefined):source,checked};
}
