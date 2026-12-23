import {axes,point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const traces=new WeakMap();
export const sampledSDFTrace=source=>traces.get(source);

const finite=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
const coords=p=>xyz(p).map(numberValue);
const empty={start:point([0,0,0]),size:point([0,0,0]),pitch:0,plane:0,data:[]};
const batch=48;

export function sampledFields(I,R,T){
  function sampledSDF({origin,spacing,shape,values}={}){
    const step=typeof spacing==='number'?[spacing,spacing,spacing]:spacing;
    if(!finite(origin)||!finite(step)||step.some(n=>n<1e-6)||!finite(shape)||
      shape.some(n=>!Number.isSafeInteger(n)||n<2||n>513)||shape[0]*shape[1]*shape[2]>2000000||
      values?.length!==shape[0]*shape[1]*shape[2])
      throw TypeError('Sampled SDF needs bounded XYZ axes and one distance per lattice point');
    const data=Float64Array.from(values);
    if(!data.every(v=>Number.isFinite(Math.fround(v))))
      throw RangeError('Sampled SDF distances must fit the finite float32 range');
    const grid=I.grid(point(origin),point(step),point(shape));
    if(!grid.valid)throw RangeError('Sampled SDF extent is not representable');
    const bounds=Object.freeze({min:Object.freeze(origin.slice()),max:Object.freeze(coords(grid.hi))});
    const {pitch,plane}=grid;
    function cell(i){
      return {a:data[i],x:data[i+1],y:data[i+pitch],z:data[i+plane],xy:data[i+pitch+1],
        xz:data[i+plane+1],yz:data[i+plane+pitch],xyz:data[i+plane+pitch+1]};
    }
    function value({start,t}){return numberValue(I.value(cell(start),t));}
    function sample(x,y,z){return value(I.probe(grid,{x,y,z}));}
    function differences(x,y,z,epsilon){
      const probes=I.stencil(grid,{x,y,z},epsilon);
      if(probes.length===1){
        const {start,t}=probes[0];
        return coords(I.gradient(cell(start),t,grid.step,epsilon));
      }
      return coords(I.differences(probes.map(value)));
    }

    // Keep only a small working set of brick samples. Empty space is
    // represented by one skip width per brick, with no dense cubic table.
    let index,surface;
    const cache=new Map();
    function gather({start,size,pitch,plane,rows}){
      const samples=[];
      for(const row of rows)for(let i=0;i<pitch;i++)samples.push(data[row+i]);
      return {start,size,pitch,plane,data:samples};
    }
    function remember(id,block){
      if(cache.size>=32)cache.delete(cache.keys().next().value);
      cache.set(id,block);
      return block;
    }
    function brick(id){return cache.get(id)??remember(id,gather(I.layout(grid,id)));}
    function prepare(){
      const magnitudes=[];
      for(let i=0;i<grid.brickCount;i+=batch){
        const blocks=I.layouts(grid,i,Math.min(batch,grid.brickCount-i)).map(gather);
        const values=I.classifyBricks(blocks);
        for(let j=0;j<blocks.length;j++){
          const magnitude=numberValue(values[j]);
          magnitudes.push(magnitude);
          if(magnitude>=0)remember(i+j,blocks[j]);
        }
      }
      return I.tree(grid,magnitudes);
    }
    function boxes(){
      const output=[],blocks=[];
      function flush(){
        if(blocks.length)output.push(...T.boxes(blocks,index.magnitude));
        blocks.length=0;
      }
      for(let i=0;i<index.spans.length;i++){
        if(index.spans[i]!==1)continue;
        blocks.push(brick(i));
        if(blocks.length===batch)flush();
      }
      flush();
      return output;
    }
    function tileRanges({view:m,pose:{eye},ortho},focal,width,height){
      index??=prepare();
      surface??=boxes();
      const matrix=axes([m[0],m[1],m[2],m[4],m[5],m[6],m[8],m[9],m[10]]);
      const camera=T.camera(matrix,point(eye),!!ortho,focal,width,height);
      const {cols,rows}=camera,rectangles=[];
      for(let i=0;i<surface.length;i+=512){
        const {valid,rects}=T.project(grid,camera,surface.slice(i,i+512));
        if(!valid)return;
        rectangles.push(...rects);
      }
      const near=new Float64Array(cols*rows),far=new Float64Array(cols*rows);
      const heightPerBatch=Math.max(1,Math.floor(32768/cols));
      for(let j=0;j<rows;j+=heightPerBatch){
        const result=T.ranges(cols,j,Math.min(heightPerBatch,rows-j),rectangles);
        for(let i=0,k=j*cols;i<result.near.length;i++,k++){
          near[k]=numberValue(result.near[i]);
          far[k]=numberValue(result.far[i]);
        }
      }
      return {cols,near,far};
    }

    function trace(from,direction,start,end,anyHit=false,hint){
      const ray=R.ray(grid,point(from),point(direction),start,end);
      if(!ray.span.valid)return Infinity;
      index??=prepare();
      if(anyHit&&hint?.cell>=0&&hint.cell<grid.count){
        const i=hint.cell;
        const witness=numberValue(R.witness(grid,ray,i,cell(R.hintSample(grid,i))));
        if(Number.isFinite(witness))return witness;
      }
      let cursor=R.begin(grid,ray);
      while(!cursor.done){
        const span=index.spans[cursor.brick];
        cursor=R.traverse(grid,ray,cursor,span,span===1?brick(cursor.brick):empty,!!anyHit);
      }
      if(anyHit&&hint)hint.cell=cursor.hit?cursor.cell:-1;
      return cursor.hit?numberValue(cursor.t):Infinity;
    }
    function raycast({origin:from,direction,maxDistance=100}={}){
      const unit=finite(direction)&&R.direction(point(direction));
      if(!finite(from)||!unit.valid||!(maxDistance>0)||!Number.isFinite(maxDistance))
        throw TypeError('Sampled SDF ray needs finite XYZ, a nonzero direction and a positive distance');
      const distance=trace(from,coords(unit.axis),0,maxDistance);
      return Number.isFinite(distance)?{distance,point:coords(R.pointAt(point(from),unit.axis,distance))}:null;
    }
    const field=Object.freeze({bounds,sample,raycast});
    traces.set(field,{trace,differences,tileRanges});
    return field;
  }
  return {sampledSDF};
}
