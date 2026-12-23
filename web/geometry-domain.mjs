import {numberValue} from './numeric-values.mjs';

const pair=q=>[numberValue(q.x),numberValue(q.y)];
const dimensions=n=>Number.isSafeInteger(n)&&n>=1&&n<=768;
const vector=q=>Array.isArray(q)&&q.length===2&&Number.isFinite(q[0])&&Number.isFinite(q[1]);
const layout=(width,height,[dx,dz],[ox,oz])=>({width,height,dx,dz,ox,oz});

export function gridDomains(I,data){
  function gridSpacing({width,height,cell=.1,origin=[0,0],mask}={}){
    const spacing=typeof cell==='number'?[cell,cell]:cell;
    if(!dimensions(width)||!dimensions(height)||!vector(origin)||!vector(spacing)||
       mask!==undefined&&typeof mask!=='function'||!I.valid(layout(width,height,spacing,origin)))
      throw Error('Motion grids need finite XZ dimensions and spacing');
    return spacing;
  }
  function gridDomain({width,height,cell,origin=[0,0],mask}={}){
    const spacing=gridSpacing({width,height,cell,origin,mask}),grid=layout(width,height,spacing,origin);
    const {ox,oz,dx,dz}=grid,size=width*height,open=new Uint8Array(size);
    const bounds=data.freeze({min:[ox,oz],max:pair(I.maximum(grid))});
    const center=i=>pair(I.center(grid,+i));
    if(!mask)open.fill(1);
    else for(let first=0;first<size;first+=2048){
      const points=I.centers(grid,first,Math.min(size-first,2048));
      for(const [k,{x,y}] of points.entries())open[first+k]=Number(!!mask(x,y,first+k));
    }
    // Callers own the mutable mask. Read only the cells touched by a query,
    // so editing a cell never needs a second full copy of the field.
    const inside=(x,z)=>Number.isFinite(x)&&Number.isFinite(z)&&!!open[I.address(grid,x,z)];
    const available=({index,across,along})=>!!(open[index]&&open[across]&&open[along]);
    function trace(x,z,qx,qz){
      if(!inside(x,z)||!Number.isFinite(qx)||!Number.isFinite(qz))return 0;
      const blocked=I.trace(grid,x,z,qx,qz).find(row=>!available(row));
      return blocked?numberValue(blocked.t):1;
    }
    function distribute(x,z,write){
      if(!inside(x,z))return;
      const rows=I.stencil(grid,x,z);
      const cells=I.distribute(rows,rows.map(available));
      for(const {index,value} of cells)write(index,value);
    }
    function sample(values,x,z){
      if(!inside(x,z))return 0;
      const rows=I.stencil(grid,x,z);
      return numberValue(I.sample(rows,rows.map(q=>open[q.index]),rows.map(q=>+values[q.index])));
    }
    return {width,height,size,dx,dz,ox,oz,bounds,open,center,inside,trace,distribute,sample};
  }
  return {gridSpacing,gridDomain};
}
