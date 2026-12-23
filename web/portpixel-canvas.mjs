import {numberValue as num} from './numeric-values.mjs';

const schema={crop:['rect'],trim:[],pad:['margins'],resize:['size','anchor'],resample:['size','filter']};
const anchors=['top-left','top','top-right','left','center','right','bottom-left','bottom','bottom-right'];
const integer=(n,lo,hi)=>Number.isSafeInteger(n)&&n>=lo&&n<=hi;
const pair=v=>Array.isArray(v)&&v.length===2;
const size=(v,max)=>pair(v)&&Array.from(v).every(n=>integer(n,1,max));
const record=v=>v&&Object.getPrototypeOf(v)===Object.prototype;
const base=size=>({size,offset:[0,0],scale:[1,1]});

export function installCanvas({ink,provide}){
  const I=ink('portpixel_canvas');
  function extent(width,height){
    let bounds={left:width,top:height,right:-1,bottom:-1};
    return {include(x,y){bounds=I.include(bounds,+x,+y);},rect:()=>I.rect(bounds,width,height).map(num)};
  }
  function plan(width,height,operation,trim,maxEdge=512){
    if(!size([width,height],maxEdge)||!record(operation)||!Object.hasOwn(schema,operation.type)||
       Object.keys(operation).some(k=>k!=='type'&&!schema[operation.type].includes(k)))
      throw new TypeError('Choose a crop, trim, pad, resize, or resample canvas operation');
    const {type}=operation;
    let args,anchor='top-left',filter='nearest';
    if(type==='crop'||type==='trim'){
      args=type==='trim'?trim?.rect():operation.rect;
      if(!Array.isArray(args)||args.length!==4||!integer(args[0],0,width-1)||!integer(args[1],0,height-1)||
         !integer(args[2],1,width-args[0])||!integer(args[3],1,height-args[1]))
        throw new RangeError('Crop needs an in-bounds [x,y,width,height] rectangle');
    }else if(type==='pad'){
      args=operation.margins;
      if(!Array.isArray(args)||args.length!==4||!Array.from(args).every(n=>integer(n,0,511)))
        throw new RangeError('Padding needs nonnegative whole [left,top,right,bottom] margins');
    }else{
      args=operation.size;
      if(!size(args,maxEdge))throw new RangeError('Canvas dimensions must be whole pixels from 1 to '+maxEdge);
      if(type==='resize'){
        if(operation.anchor!==undefined)anchor=operation.anchor;
        if(!anchors.includes(anchor))throw new RangeError('Choose a canvas resize anchor');
      }else{
        filter=operation.filter??'nearest';
        if(!['nearest','area'].includes(filter))throw new RangeError('Choose nearest or area resampling');
      }
    }
    const t=I.transform(width,height,type,args,anchor);
    if(!size([t.w,t.h],maxEdge))throw new RangeError('Canvas dimensions must be whole pixels from 1 to '+maxEdge);
    const index=new Int32Array(t.w*t.h);
    for(let start=0;start<index.length;start+=8192)
      index.set(I.indices(t,start,Math.min(8192,index.length-start)),start);
    return {before:[width,height],size:[t.w,t.h],offset:[t.x,t.y],scale:[t.sx,t.sy],filter,index};
  }
  function raster(map,slots,alpha){
    const {before:[width,height],size:[w,h],index,filter}=map;
    const t={width,height,w,h,x:0,y:0,sx:1,sy:1};
    const keep=map.protectedSamples?Array.from(index,(v,i)=>map.protectedSamples.has(i)?v:-1):[];
    const result=I.raster(t,Array.from(index),Array.from(slots,v=>v??-1),
      alpha==null?[]:Array.from(alpha,v=>v??255),keep,filter);
    const out={slots:result.slots.map(v=>v===-1?null:v)};
    if(result.alpha.some(v=>v!==255))out.alpha=result.alpha;
    return out;
  }
  function region(map,pixels){
    return I.region(map.before[0],map.size[0],pixels.map(([x,y])=>[x,y]),Array.from(map.index));
  }
  const coordinate=(map,value,axis)=>num(I.coordinate(+value,+map.offset[axis],+map.scale[axis]));
  function guides(map,rows){
    const apply=(v,kind,start=0)=>I.guide(v,map.offset,map.scale,kind,start).map(num);
    return rows?.map(guide=>{
      if(guide.kind==='axis')return {...guide,at:apply([guide.at],'axis',Number(guide.axis==='y'))[0]};
      if(guide.kind==='grid')return {...guide,at:apply(guide.at,'grid'),step:apply(guide.step,'step')};
      return {...guide,at:apply(guide.at,'point')};
    });
  }
  function registered(value){
    return record(value)&&Object.keys(value).every(k=>['size','offset','scale'].includes(k))&&
      pair(value.size)&&pair(value.offset)&&pair(value.scale)&&
      [...value.size,...value.offset,...value.scale].every(x=>typeof x==='number')&&
      I.valid(...value.size,...value.offset,...value.scale);
  }
  function preserve(map,previous){
    const prior=previous??base(map.before);
    const result=I.preserve(prior,map.offset,map.scale);
    result.size=prior.size;
    if(!registered(result))throw new RangeError('Canvas registration is outside the numeric range');
    if(!I.identity(result,map.size))return result;
  }
  function mapped(grid,point,registration,uv){
    const p=I.source(registration??base(grid),point,uv);
    return p.inside?p.values.map(num):null;
  }
  const sourcePoint=(grid,point,registration)=>mapped(grid,point,registration,false);
  const uv=(grid,point,registration)=>mapped(grid,point,registration,true);
  for(const [name,fn] of Object.entries({extent,plan,raster,region,coordinate,guides,registered,preserve,sourcePoint,uv}))
    provide('KIT.pixelCanvasTransforms.'+name,fn);
}
