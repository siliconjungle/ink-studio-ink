import {point,axes} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const page=256,identity=[1,0,0,0,1,0,0,0,1],zero=[0,0,0];
const finite=(v,n=3)=>(Array.isArray(v)||ArrayBuffer.isView(v))&&v.length===n&&Array.from(v).every(Number.isFinite);
const triplet=(data,i)=>({x:data[i],y:data[i+1],z:data[i+2]});
const read=(data,i)=>({center:triplet(data,i),alpha:data[i+3],low:triplet(data,i+4),color:data[i+7],
  high:triplet(data,i+8),flags:data[i+11]});
function center(data,k,{center,alpha}){
  data[k]=numberValue(center.x);data[k+1]=numberValue(center.y);data[k+2]=numberValue(center.z);
  data[k+3]=numberValue(alpha);
}
function shape(data,k,{low,color,high,flags},tagged=true){
  data[k+4]=numberValue(low.x);data[k+5]=numberValue(low.y);data[k+6]=numberValue(low.z);
  data[k+7]=numberValue(color);
  data[k+8]=numberValue(high.x);data[k+9]=numberValue(high.y);data[k+10]=numberValue(high.z);
  if(tagged)data[k+11]=numberValue(flags);
}
function write(st,id,row,tagged=true,model=false){
  if(st.physicsOwned?.[id])return;
  const k=id*16;
  center(st.D,k,row);
  shape(st.D,k,row,tagged);
  if(st.base){st.base[k+3]=st.D[k+3];st.base[k+7]=st.D[k+7];}
  if(model)st.touch(id);
  else st.rows[id>>9]=1;
}
// Keep the private model in Float32 pages. This preserves rounding after
// subtracting the capture origin, including when the caller edits the world.
function capturePages(I,world,origin,indices){
  if(!(world?.data instanceof Float32Array)||!Number.isSafeInteger(world.count)||
    world.count<0||world.count*16>world.data.length||!finite(origin))
    throw new Error('Capture needs a baked world and a finite model origin');
  const {data,count}=world,pages=[];
  let total=0;
  const batch=[];
  function flush(){
    const visible=I.capture(batch,point(origin));
    batch.length=0;
    if(!visible.length)return;
    const rows=new Float32Array(visible.length*12);
    for(let i=0;i<visible.length;i++){
      center(rows,i*12,visible[i]);
      shape(rows,i*12,visible[i]);
    }
    total+=visible.length;
    pages.push(rows);
  }
  function append(i){
    batch.push(read(data,i*16));
    if(batch.length===page)flush();
  }
  if(indices===undefined){
    for(let i=0;i<count;i++)append(i);
  }else for(const i of indices){
    if(!Number.isInteger(i)||i<0||i>=count)throw new RangeError('Captured splat indices must belong to the world');
    append(i);
  }
  if(batch.length)flush();
  return {pages,total};
}
export function frameSystems(I,D){
  const models=new WeakMap();
  function pool(B,n,flags){
    const first=B.count();
    for(let i=0;i<n;i++)B.iso(0,-99,0,.05,B.P[0],0,{nd:true,...flags?.(i)});
    let next=0;
    return {first,n,live:new Float32Array(n),take(){
      const loan=I.take(first,next,+n);
      next=numberValue(loan.next);
      return numberValue(loan.slot);
    },put(st,i,x,y,z,s,col,alpha,ax,sl){
      if(st.physicsOwned?.[i])return;
      const paint={width:+s,packed:+col,density:+alpha,flags:0};
      write(st,i,I.ellipse(point([+x,+y,+z]),paint,point(ax||zero),ax?+sl:0,!!ax),false);
    },hide(st,i){
      if(st.physicsOwned?.[i])return;
      st.D[i*16+3]=0;
      if(st.base)st.base[i*16+3]=0;
      st.D[i*16+1]=-99;
      st.rows[i>>9]=1;
    }};
  }
  function capture(world,origin=[0,0,0],{indices}={}){
    const {pages,total}=capturePages(I,world,origin,indices);
    const model=Object.freeze({count:total});
    models.set(model,pages);
    return model;
  }
  function frameSplats(B,capacity,render){
    if(!Number.isSafeInteger(capacity)||capacity<=0||typeof render!=='function')
      throw new Error('Frame splats need a positive integer capacity and a draw callback');
    const bank=pool(B,capacity);
    const palette=I.palette(B.P.map(([r,g,b])=>[r,g,b])).map(numberValue);
    let stage=null,drawing=false,used=0,previous=0;
    function check(){
      if(!drawing)throw new Error('Frame splat commands are only available inside its draw callback');
    }
    function style({width=.04,color=1,rgb,density=2,emissive=true,depth=false}){
      if(!(width>0)||!Number.isFinite(width)||!(density>=0)||!Number.isFinite(density)||
        (rgb===undefined?!Number.isInteger(color)||color<0||color>=palette.length:
          !finite(rgb)||!Array.from(rgb).every(v=>v>=0&&v<=1)))
        throw new Error('A stroke needs a positive width, a palette index and a nonnegative density');
      return {width,packed:rgb===undefined?palette[color]:I.rgb(point(rgb)),density,flags:I.flags(!!depth,!!emissive)};
    }
    function emit(rows){
      for(const row of rows)write(stage,bank.first+used++,row);
    }
    function model(model,at,{matrix=identity,opacity=1,deform,color}={}){
      check();
      const pages=models.get(model);
      if(!pages||!finite(at)||!finite(matrix,9)||!Number.isFinite(opacity)||opacity<0||opacity>1||
        (deform!==undefined&&typeof deform!=='function'))
        throw new Error('A model instance needs a captured model, finite transform and opacity from 0 to 1');
      if(!opacity)return true;
      if(used+model.count>capacity)return false;
      const tint=color===undefined?0:style({color}).packed;
      for(const rows of pages){
        if(!deform){
          const source=Array.from({length:rows.length/12},(_,i)=>read(rows,i*12));
          for(const row of I.model(source,axes(matrix),point(at),opacity,tint,color!==undefined))
            write(stage,bank.first+used++,row,true,true);
          continue;
        }
        // A user deformation can observe the draw count, the staged
        // position and the original point during Jacobian evaluation.
        for(let k=0;k<rows.length;k+=12){
          const id=bank.first+used++,o=id*16;
          if(stage.physicsOwned?.[id])continue;
          const p=Array.from(rows.subarray(k,k+3)),mapped=deform(p);
          center(stage.D,o,I.position(axes(matrix),point(at),point(mapped),rows[k+3],opacity));
          const jac=D.jac(deform,p);
          shape(stage.D,o,I.deform(read(rows,k),axes(matrix),axes(jac),tint,color!==undefined));
          if(stage.base){stage.base[o+3]=stage.D[o+3];stage.base[o+7]=stage.D[o+7];}
          stage.touch(id);
        }
      }
      return true;
    }
    function sweep(sections,{width=.06,spacing=.05,color=1,density=3.5,emissive=false}={}){
      check();
      if(!Array.isArray(sections)||sections.length<2||sections.length>25||
        sections.some(s=>!finite(s?.base)||!finite(s?.tip))||!Number.isFinite(width)||width<=0||
        !Number.isFinite(spacing)||spacing<=0)
        throw new Error('A sweep needs two to 25 sections, positive thickness and spacing');
      const paint=style({color,density,emissive,depth:true,width:I.sweep_width(spacing)});
      if(!density)return true;
      const plan=I.sweep(sections.map(s=>({base:point(s.base),tip:point(s.tip)})),width,spacing);
      if(used+plan.count>capacity)return false;
      for(const face of plan.faces)for(let i=0;i<face.count;i+=page)
        emit(I.patch(face,paint,i,Math.min(page,face.count-i)));
      return true;
    }
    function vortex(center,options={}){
      check();
      const {axis=[0,1,0],radius=[.3,1.2],height=2,turns=1,phase=0,arms=3,segments=16}=options;
      const radii=typeof radius==='number'?[radius,radius]:radius,orientation=finite(axis)&&I.axis(point(axis));
      if(!finite(center)||!orientation.valid||!finite(radii,2)||radii[0]<0||radii[1]<0||
        ![height,turns,phase].every(Number.isFinite)||!Number.isSafeInteger(arms)||arms<1||
        !Number.isSafeInteger(segments)||segments<1)
        throw new Error('A vortex needs finite geometry, a nonzero axis and positive integer arm and segment counts');
      const paint=style(options),count=arms*segments;
      if(!paint.density)return true;
      if(used+count>capacity)return false;
      const spin=I.vortex(point(center),orientation.up,...radii,height,turns,phase,arms,segments);
      for(let i=0;i<count;i+=page)emit(I.spiral(spin,paint,i,Math.min(page,count-i)));
      return true;
    }
    const draw=Object.freeze({get count(){check();return used;},model,sweep,vortex,
      point(p,options){return draw.streak(p,p,options);},
      streak(a,b,options={}){
        check();
        if(!finite(a)||!finite(b))throw new Error('A streak needs two finite endpoints');
        const paint=style(options);
        if(!paint.density)return true;
        if(used===capacity)return false;
        write(stage,bank.first+used++,I.streak(point(a),point(b),paint));
        return true;
      }});
    return {first:bank.first,count:capacity,
      bind(st){
        if(stage)throw new Error('A frame splat system can only be attached once');
        if(bank.first+capacity>st.N)throw new Error('Allocate frame splats before finishing the world');
        stage=st;
      },update(dt,time,st){
        if(!stage||stage!==st)throw new Error('Attach the frame splat system to a stage before drawing');
        if(drawing)throw new Error('A frame splat system cannot draw recursively');
        drawing=true;
        used=0;
        try{render(draw,dt,time);}
        finally{
          for(let i=used;i<previous;i++)bank.hide(st,bank.first+i);
          previous=used;
          drawing=false;
        }
      }};
  }
  frameSplats.capture=capture;
  return {pool,frameSplats};
}
