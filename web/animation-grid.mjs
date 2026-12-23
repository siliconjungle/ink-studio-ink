import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const page=512;
const position=(data,k)=>({x:data[k],y:data[k+1],z:data[k+2]});
function rows(data,first,n){
  return Array.from({length:Math.min(page,n-first)},(_,i)=>{
    const k=(first+i)*16;
    return {at:position(data,k),density:data[k+3]};
  });
}
export function stageQueries(I){
  function grid(st,cell){
    const {base,N}=st;
    let box=I.initial();
    for(let i=0;i<N;i+=page)box=I.include(box,rows(base,i,N));
    cell=cell||.5;
    const grid=I.create(box,+cell),lo=xyz(grid.lo),hi=xyz(box.hi),dim=xyz(grid.dim);
    const head=new Int32Array(numberValue(I.cell_count(grid))).fill(-1),next=new Int32Array(N).fill(-1);
    // The public arrays are mutable. Keep linked indices in those exact
    // buffers and read through them again after each visitor callback.
    for(let first=0;first<N;first+=page){
      const indices=I.indices(grid,rows(base,first,N));
      for(let j=0;j<indices.length;j++){
        const c=numberValue(indices[j]);
        if(c>=0){next[first+j]=head[c];head[c]=first+j;}
      }
    }
    const layout=()=>({lo:point(lo),dim:point(dim),cell:+cell});
    const cellOf=(x,y,z)=>numberValue(I.cell(layout(),{x:+x,y:+y,z:+z}));
    function near(x,y,z,r,fn){
      const g=layout(),center={x:+x,y:+y,z:+z},span=I.span(g,center,+r),count=numberValue(span.count);
      for(let start=0;start<count;start+=page){
        const cells=I.walk(g,span,start,Math.min(page,count-start));
        for(const cell of cells)for(let i=head[cell];i>=0;i=next[i]){
          const result=I.neighbor(position(base,i*16),center,+r);
          if(result.inside)fn(i,numberValue(result.distance));
        }
      }
    }
    return {lo,hi,dim,cell,head,next,cellOf,near};
  }
  function pick(st,o,d,reach){
    const {D,N}=st;
    let hit=I.no_hit();
    for(let first=0;first<N;first+=page)
      hit=I.pick(rows(D,first,N),first,point(o),point(d),+(reach||.16),hit);
    if(!hit.found)return null;
    return {i:hit.index,t:hit.t,p:xyz(hit.p),part:st.rig?st.rig.bid[hit.index]:0};
  }
  return {grid,pick};
}
