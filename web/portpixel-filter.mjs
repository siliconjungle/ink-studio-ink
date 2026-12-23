import {numberValue as num} from './numeric-values.mjs';

const int=(x,lo,hi)=>Number.isSafeInteger(x)&&x>=lo&&x<=hi;
const tuple=(v,n,check)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(check);
const finite=Number.isFinite;
function validateEdge(edge){
  if(!['clamp','transparent','wrap'].includes(edge))throw new TypeError('Pixel filter edge must be clamp, transparent or wrap');
}
export function installFilters({ink,load,provide}){
  const I=ink('portpixel_filter');
  function layout({width,height},size,taps,row,count){
    const pixels=width*height;
    if(!int(width,1,8192)||!int(height,1,8192)||pixels>16777216)
      throw new RangeError('Tiled filters need a raster within the canvas budget');
    size??=pixels>1048576?256:false;
    if(size!==false&&!int(size,1,1024)&&!tuple(size,2,n=>int(n,1,1024)))
      throw new TypeError('Filter tileSize needs an integer or two integers from 1 to 1024, or false');
    const [sx,sy]=Array.isArray(size)?size:[+size,+size],whole=size===false||!count;
    const {halo,tw,th,tiles,gather,samples,scratch}=I.layout(width,height,sx,sy,row?(row.length-1)/2:0,taps??[],count,!!row);
    if(size===false&&pixels>4e6)throw new RangeError('Pixel effects need tiling above four million pixels');
    if(whole&&samples>96e6)throw new RangeError('Pixel filter exceeds its sample budget');
    if(!whole&&samples>512e6)throw new RangeError('Tiled filter exceeds its total sample budget');
    const common={width,height,halo,tileSize:whole?null:[tw,th],tiles,strategy:whole?'whole':gather?'gather':'halo',resultBytes:pixels*4};
    return whole?{...common,scratchBytes:scratch,samples}:{...common,samples,scratchBytes:scratch};
  }
  function custom(kernel){
    const h=kernel?.length,w=kernel?.[0]?.length;
    if(!int(h,1,31)||!int(w,1,31)||!(w%2&&h%2)||!Array.isArray(kernel)||
       !Array.from(kernel).every(row=>tuple(row,w,n=>finite(n)&&n>=0)))
      throw new TypeError('A blur kernel needs odd dimensions up to 31 and nonnegative weights');
    const total=kernel.reduce((s,row)=>s+row.reduce((a,b)=>a+b,0),0);
    if(!finite(total)||!total)throw new RangeError('A blur kernel needs a finite positive weight sum');
    return kernel.flatMap((row,y)=>row.map((v,x)=>({x:x-(w-1)/2,y:y-(h-1)/2,z:I.ratio(v,total)}))).filter(t=>t.z);
  }
  function prepareKernel(size,{kind='gaussian',radius=2,sigma,kernel,edge='clamp',tileSize}={}){
    validateEdge(edge);
    const taps=kernel===undefined?null:custom(kernel);
    let row=null;
    if(!taps){
      if(sigma===undefined)sigma=Math.max(.5,radius/2);
      if(!int(radius,0,64)||!['box','gaussian'].includes(kind)||!finite(sigma)||sigma<=0)
        throw new RangeError('Blur needs a radius from 0 to 64 and a positive sigma');
      row=I.weights(radius,kind==='box',sigma);
    }
    const count=taps?.length??(radius?row.length*2:0);
    return {edge,taps,row,plan:layout(size,tileSize,taps,row,count)};
  }
  function pathTaps(path,samples,anchor,falloff){
    const vertices=Array.isArray(path)?path:path?.points,closed=path?.closed??false;
    if(!Array.isArray(vertices)||!int(vertices.length,2,4096)||
       !Array.from(vertices).every(p=>tuple(p,2,x=>finite(x)&&Math.abs(x)<=1e6))||typeof closed!=='boolean')
      throw new TypeError('Path blur needs a finite 2D path');
    const points=closed?[...vertices,vertices[0]]:vertices,lengths=[0];
    for(let i=1;i<points.length;i++)lengths.push(I.length_step(lengths.at(-1),...points[i],...points[i-1]));
    const total=lengths.at(-1);
    if(!total)return [{x:0,y:0,z:1}];
    function at(t){
      const d=I.scale(total,t);
      let first=0,last=lengths.length-1;
      while(last-first>1){
        const mid=(first+last)>>1;
        if(lengths[mid]<=d)first=mid;
        else last=mid;
      }
      return points[first].map((n,c)=>I.interpolate(n,points[last][c],d,lengths[first],lengths[last]));
    }
    const [x,y]=at(anchor==='start'?0:anchor==='end'?1:.5);
    const taps=Array.from({length:samples},(_,i)=>{
      const t=I.ratio(i,samples-1);
      return I.path(x,y,...at(t),t,falloff);
    });
    const sum=taps.reduce((s,t)=>s+t.z,0);
    return taps.filter(t=>t.z).map(({x,y,z})=>({x,y,z:I.ratio(z,sum)}));
  }
  function preparePath(size,path,{samples=13,anchor='start',falloff='uniform',filter='linear',edge='transparent',tileSize}={}){
    validateEdge(edge);
    if(!int(samples,2,128)||!['start','center','end'].includes(anchor)||
       !['uniform','start','end'].includes(falloff)||!['linear','nearest'].includes(filter))
      throw new TypeError('Invalid path blur sample count, anchor or filter');
    const raw=pathTaps(path,samples,anchor,falloff),linear=filter==='linear';
    const taps=raw.flatMap(t=>I.effective(t,linear)).filter(t=>t.z);
    return {edge,taps,plan:layout(size,tileSize,taps,null,raw.length*(linear?4:1))};
  }
  function apply(source,{plan,row,taps,edge}){
    if(!plan.samples)return load('KIT.procedural.raster.rgba')(source);
    const {width,height,pivot,read}=load('KIT.procedural.raster.rgbaReader')(source);
    const data=new Uint8Array(plan.resultBytes),[tw,th]=plan.tileSize??[width,height];
    const radius=plan.halo.top;
    const horizontal=row?row.map((z,i)=>({x:i-radius,y:0,z})):taps;
    const vertical=row?.map((z,i)=>({x:0,y:i,z}));
    // Bound the temporary tap list even for long paths. Sparse paths never
    // allocate a rectangle spanning distant endpoints.
    const block=Math.max(1,Math.floor(1024/horizontal.length));
    const rgba=new Uint8Array(4);
    function line(x,y,w,h,count,filter,first,finish,store,dst,buffer){
      for(let start=0;start<count;start+=block){
        const cols=Array.from({length:Math.min(count-start,block)},(_,i)=>x+start+i);
        const addresses=I.addresses(cols,y,w,h,filter,edge),samples=[];
        for(const p of addresses){
          if(p<0)samples.push(0,0,0,0);
          else if(first){
            read(p,rgba);
            samples.push(rgba[0],rgba[1],rgba[2],rgba[3]);
          }else{
            const i=p*4;
            samples.push(buffer[i],buffer[i+1],buffer[i+2],buffer[i+3]);
          }
        }
        store.set(I.convolve(cols,samples,filter,first,finish).map(num),dst+start*4);
      }
    }
    for(let oy=0;oy<height;oy+=th)for(let ox=0;ox<width;ox+=tw){
      const w=Math.min(tw,width-ox),h=Math.min(th,height-oy);
      if(!row){
        for(let y=0;y<h;y++)line(ox,oy+y,width,height,w,horizontal,true,true,data,((oy+y)*width+ox)*4);
        continue;
      }
      const rows=h+2*radius,first=new Float32Array(w*rows*4);
      for(let y=0;y<rows;y++)line(ox,oy+y-radius,width,height,w,horizontal,true,false,first,y*w*4);
      for(let y=0;y<h;y++)line(0,y,w,rows,w,vertical,false,true,data,((oy+y)*width+ox)*4,first);
    }
    return {width,height,channels:4,data,...(pivot&&{pivot:pivot.slice()})};
  }
  const kernelBlur=(source,options)=>apply(source,prepareKernel(source,options));
  const pathBlur=(source,path,options)=>apply(source,preparePath(source,path,options));
  const planKernelBlur=(size,options)=>prepareKernel(size,options).plan;
  const planPathBlur=(size,path,options)=>preparePath(size,path,options).plan;
  const prefix='KIT.procedural.pixelEffects.';
  for(const [key,fn] of Object.entries({kernelBlur,pathBlur,planKernelBlur,planPathBlur}))provide(prefix+key,fn);
  provide(prefix+'operations.fx%2EkernelBlur.run',({source,options})=>({value:kernelBlur(source,options)}));
  provide(prefix+'operations.fx%2EpathBlur.run',({source,path,options})=>({value:pathBlur(source,path,options)}));
}
