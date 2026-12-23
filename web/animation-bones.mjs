import {axes,rows as matrixValues,point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

// Keep working sets bounded independent of the size of the splat world.
// Only the public row arrays and compact rest data live between updates.
const page=256,components=[0,1,2,4,5,6,8,9,10];
const read=(data,i)=>({x:+data[i],y:+data[i+1],z:+data[i+2]});
function write(data,i,p){
  data[i]=numberValue(p.x);
  data[i+1]=numberValue(p.y);
  data[i+2]=numberValue(p.z);
}
function matrix(data,id){
  const i=id*12;
  return {axes:{x:read(data,i),y:read(data,i+3),z:read(data,i+6)},offset:read(data,i+9)};
}
function layout(I,rest,bid,n){
  const cells=new Array(n),zero=I.empty_cell(),centers=new Array(n);
  let bounds=I.empty_bounds();
  for(let start=0;start<rest.length/9;start+=page){
    const slots=new Map(),members=[];
    for(let j=start;j<Math.min(start+page,rest.length/9);j++){
      if(!slots.has(bid[j]))slots.set(bid[j],slots.size);
      members.push({position:read(rest,j*9),slot:slots.get(bid[j])});
    }
    const result=I.accumulate({bounds,cells:Array.from(slots.keys(),id=>cells[id]??zero)},members);
    bounds=result.bounds;
    for(const [id,k] of slots)if(id<n)cells[id]=result.cells[k];
  }
  for(let start=0;start<n;start+=page){
    const positions=I.centers(Array.from(cells.slice(start,start+page),c=>c??zero));
    for(let i=0;i<positions.length;i++)if(cells[start+i])centers[start+i]=positions[i];
  }
  const extent=I.extent(bounds);
  return {centers,base:xyz(extent.base),size:numberValue(extent.size)};
}
function bends(I,deform,matrices,centers,map,output){
  output.set(matrices);
  for(let b=0;b<centers.length;b++){
    if(!centers[b])continue;
    const base=matrix(matrices,b),q=xyz(I.world(base,centers[b]));
    const j=deform.jac(map,q);
    const moved=I.bend(base,point(q),axes(j),point(map(q)));
    output.set(matrixValues(moved.axes).map(numberValue),b*12);
    write(output,b*12+9,moved.offset);
  }
  return output;
}
function transfer(I,input,output,selection,matrices,bind){
  const gpu=!bind,single=output instanceof Float32Array;
  for(let start=0;start<selection.length;start+=page){
    const source=[],ids=[];
    for(let slot=start;slot<Math.min(start+page,selection.length);slot++){
      const j=selection[slot],id=gpu?j:bind.ids[j];
      if(!gpu&&bind.world.anim?.physicsOwned?.[id])continue;
      const k=gpu?id*16:j*9;
      const weight=gpu?input[k+14]:bind.w2?.[j]??0;
      const primary=matrix(matrices,gpu?input[k+12]:bind.bid[j]);
      const secondary=weight>0?matrix(matrices,gpu?input[k+13]:bind.bid2[j]):primary;
      source.push({center:read(input,k),low:read(input,k+(gpu?4:3)),high:read(input,k+(gpu?8:6)),
        primary,secondary,weight,flags:gpu?input[k+11]:0});
      ids.push(id);
    }
    if(!source.length)continue;
    for(const [slot,row] of I.batch(source,gpu,single).entries()){
      if(!row.active)continue;
      const id=ids[slot],k=id*16;
      write(output,k,row.center);
      write(output,k+4,row.low);
      write(output,k+8,row.high);
      if(gpu){
        output[k+11]=row.flags;
        write(output,k+12,row.payload);
      }else bind.rows[id>>9]=1;
    }
  }
}

export function bones(I,deform,load){
  function tag(world,ids,bid,bid2,w2){
    const data=world.data,gpu=[],cpu=[];
    for(let start=0;start<ids.length;){
      const input=[],seen=new Set();
      for(let j=start;j<Math.min(start+page,ids.length);j++){
        // A repeated ID must see the earlier tag, even inside one page.
        if(seen.has(ids[j]))break;
        seen.add(ids[j]);
        const k=ids[j]*16;
        input.push({flags:+data[k+11],payload:read(data,k+12),marker:+data[k+15],
          first:+bid[j],second:+bid2?.[j],weight:w2?.[j]??0});
      }
      for(const [i,result] of I.tags(input).entries()){
        const j=start+i,k=ids[j]*16;
        if(!result.gpu){cpu.push(j);continue;}
        data[k+11]=result.flags;
        write(data,k+12,result.payload);
        gpu.push(ids[j]);
      }
      start+=input.length;
    }
    return {boned:Int32Array.from(gpu),cpu};
  }
  function posed(world){
    const data=world.data,anim=world.anim;
    if(!anim?.bones||!anim.boned)return data;
    if(!world.posedBuf||world.posedBuf.length!==data.length)world.posedBuf=new Float32Array(data.length);
    const output=world.posedBuf;
    output.set(data);
    transfer(I,data,output,anim.boned,anim.bones);
    return output;
  }
  function bind(world,definition){
    const {ids,bid,bid2,w2,M}=definition,data=world.data,rest=new Float32Array(ids.length*9);
    for(let j=0;j<ids.length;j++){
      const k=ids[j]*16;
      for(let n=0;n<9;n++)rest[j*9+n]=data[k+components[n]];
    }
    const {boned,cpu}=tag(world,ids,bid,bid2,w2),rows=new Uint8Array(Math.ceil(world.count/512));
    const {centers,base,size}=layout(I,rest,bid,M.length/12);
    const binding={ids,bid,bid2,w2,rows,world};
    let warped,hit,held=0;
    function poke(eye,dir){
      const positions=posed(world);
      let ray;
      for(let start=0;start<boned.length;start+=page){
        const locations=Array.from(boned.subarray(start,start+page),id=>read(positions,id*16));
        ray=I.ray(point(eye),point(dir),size,locations,ray?.best??1e9);
      }
      if(!ray?.hit)return null;
      const at=xyz(ray.at);
      world.anim.flinch(at);
      return at;
    }
    const anim={
      start:ids[0],count:ids.at(-1)-ids[0]+1,bones:M,boned,rows,warp:null,base,size,
      flinch(p,options){
        hit={age:0,p:p||base,k:options?.k||.6,kind:options?.kind||'wood'};
        return world.anim;
      },
      poke:definition.react===true?poke:undefined,
      update(dt,time){
        const current=world.anim,stop=hit?load('KIT.acts.ACTION').hitStop:0;
        const clock=I.clock(held,!!hit,hit?.age??0,stop,time,dt);
        held=numberValue(clock.held);
        definition.pose(numberValue(clock.time),numberValue(clock.dt));
        let map=current.warp;
        if(hit){
          const impact=I.hit(hit.age,dt,hit.kind,size,hit.k),user=map;
          hit.age=numberValue(impact.age);
          map=p=>xyz(I.squash(point(user?user(p):p),point(base),impact.sx,impact.sy));
          const kick=load('KIT.acts.kick')(hit.age,numberValue(impact.kick),.09);
          current.kick=kick[0]||kick[1]?[kick[0],kick[1],0]:null;
          if(impact.done){hit=null;current.kick=null;}
        }
        if(map&&!warped)warped=new Float32Array(M.length);
        const transforms=current.bones=map?bends(I,deform,M,centers,map,warped):M;
        transfer(I,rest,data,cpu,transforms,binding);
        for(const item of definition.meshBindings??[])item.pose(transforms);
        for(const item of definition.curveBindings??[])item.pose(world,{bones:transforms,time,dt,rows});
        if(definition.correctPose)current.bones=definition.correctPose(transforms);
        return true;
      }
    };
    world.anim=anim;
    return anim;
  }
  return {tag,bind,posed};
}
