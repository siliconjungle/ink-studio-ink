import {axes,point,rows,xyz} from './geometry-values.mjs';

const origin={x:0,y:0,z:0},identity=axes([1,0,0,0,1,0,0,0,1]);
const at=(a,i)=>({x:a[i],y:a[i+1],z:a[i+2]});
function eachCell(n,fn){
  for(let k=0;k<n[2];k++)for(let j=0;j<n[1];j++)for(let i=0;i<n[0];i++)fn(i,j,k);
}
const weights=w=>[w.first,w.second,w.w];
const components=[0,1,2,4,5,6,8,9,10];

export function surfaces(I,R,T,H,deform,setFrames){
  function lattice(box,size){
    const n=size||[2,2,2],rest=new Float32Array(n[0]*n[1]*n[2]*3);
    const grid={lo:point(box.min),hi:point(box.max),n:point(n)};
    const index=(i,j,k)=>(i+n[0]*(j+n[1]*k))*3;
    eachCell(n,(i,j,k)=>rest.set(xyz(I.cell(grid,i,j,k,false)),index(i,j,k)));
    const sample=p=>{
      const v=point(p),cell=I.lattice_cell(grid,v),a=map.pts;
      // Transfer the eight touched corners, independent of cage resolution.
      const displacement=cell.indices.map(i=>({x:a[i]-rest[i],y:a[i+1]-rest[i+1],z:a[i+2]-rest[i+2]}));
      return I.lattice(v,cell,displacement);
    };
    const map=p=>xyz(sample(p).p);
    map.jacobian=p=>rows(sample(p).j);
    map.n=n;
    map.restPts=rest;
    map.pts=rest.slice();
    map.handle=(i,j,k)=>xyz(at(map.pts,index(i,j,k)));
    map.set=(i,j,k,p)=>{
      const q=index(i,j,k);
      for(let a=0;a<3;a++)map.pts[q+a]=p[a];
      return map;
    };
    map.move=(i,j,k,d)=>{
      const q=index(i,j,k);
      for(let a=0;a<3;a++)map.pts[q+a]=rest[q+a]+d[a];
      return map;
    };
    map.reset=()=>{map.pts.set(rest);return map;};
    map.mix=(a,b,w)=>{map.pts.set(T.lerp(a,b,w));return map;};
    return map;
  }
  function rest(world,ids){
    const data=new Float32Array(ids.length*9),frames=world.splatFootprints?.frames;
    if(frames)data.footprintFrames=new Float32Array(ids.length*6);
    for(let j=0;j<ids.length;j++){
      const base=ids[j]*16;
      for(let k=0;k<9;k++)data[j*9+k]=world.data[base+components[k]];
      if(frames&&ids[j]*6+6<=frames.length)
        data.footprintFrames.set(frames.subarray(ids[j]*6,ids[j]*6+6),j*6);
    }
    return data;
  }
  function apply(world,ids,bind,map,o){
    const shape=!o||o.shape!==false,out=world.data,dirty=world.anim?.rows;
    const brush=bind.footprintFrames,frames=shape&&brush&&world.splatFootprints?.frames?.slice();
    for(let j=0;j<ids.length;j++){
      const i=ids[j],offset=i*16,q=j*9,p=xyz(at(bind,q)),v=map(p);
      for(let k=0;k<3;k++)out[offset+k]=v[k];
      if(shape){
        const jac=axes(deform.jac(map,p));
        const result=I.shape(jac,at(bind,q+3),at(bind,q+6),frames?at(brush,j*6):origin,frames?at(brush,j*6+3):origin);
        for(let k=0;k<6;k++){
          out[offset+components[k+3]]=result[k];
          if(frames)frames[i*6+k]=result[k+6];
        }
      }
      if(dirty)dirty[i>>9]=1;
    }
    if(frames)setFrames(world,frames);
  }
  function skin(world,ids,settings){
    const o=settings||{},bid=new Uint16Array(ids.length),bid2=new Uint16Array(ids.length),w2=new Float32Array(ids.length);
    const cells=[],points=Array.from(ids,i=>at(world.data,i*16));
    let weightsAt;
    if(o.pieces){
      for(const c of o.pieces)cells.push(c.slice(0,3));
      weightsAt=p=>{
        const j=H.nearest(point(p),cells.map(point));
        return [j,j,0];
      };
    }else if(o.grid){
      const {lo,hi}=R.extent(points),grid={lo,hi,n:point(o.grid)};
      eachCell(o.grid,(i,j,k)=>cells.push(xyz(I.cell(grid,i,j,k,true))));
      weightsAt=p=>weights(I.grid_weight(grid,point(p)));
    }else {
      const n=Math.max(1,o.slices||1),s=I.slabs(points,point(o.axis||[0,1,0]),n);
      if(o.from!==undefined)s.lo=o.from;
      if(o.to!==undefined)s.hi=o.to;
      for(let i=0;i<n;i++)cells.push(xyz(I.slab(s,i)));
      weightsAt=p=>weights(I.slab_weight(s,point(p)));
    }
    for(let i=0;i<ids.length;i++)[bid[i],bid2[i],w2[i]]=weightsAt(xyz(points[i]));
    return {weightsAt,bid,bid2,w2,cells,n:cells.length,fill(buffer,first,map,post){
      const transform=post?{axes:axes(post.A),offset:point(post.t)}:{axes:identity,offset:origin};
      for(let i=0;i<cells.length;i++){
        const c=cells[i],j=map?axes(deform.jac(map,c)):identity,p=map?map(c):c;
        const bone=I.bone(point(p),point(c),j,transform,!!post),k=(first+i)*12;
        const data=rows(bone.axes).concat(xyz(bone.offset));
        for(let n=0;n<12;n++)buffer[k+n]=data[n];
      }
    }};
  }
  function tags(surface){
    const by={},prev=surface.emit;
    surface.emit=(solid,start,end)=>{
      if(prev)prev(solid,start,end);
      if(!solid?.tag||end<=start)return;
      const a=by[solid.tag]||(by[solid.tag]=[]);
      for(let i=start;i<end;i++)a.push(i);
    };
    Object.defineProperty(by,'of',{value:(...names)=>names.flatMap(name=>by[name]||[]).sort((a,b)=>a-b)});
    return by;
  }
  return {lattice,rest,apply,skin,tags};
}
