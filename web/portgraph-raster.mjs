import {layerRuns} from './portgraph-layers.mjs';

// Graph raster storage is interleaved. Preserve byte/float allocation and
// pivot ownership while sharing the generated scalar and sampling kernels.
const bytes=a=>a instanceof Uint8Array||a instanceof Uint8ClampedArray;
const allocate=(a,n)=>bytes(a)?new Uint8Array(n):new Float64Array(n);
function dimensions(w,h){
  if(!Number.isSafeInteger(w)||!Number.isSafeInteger(h)||w<1||h<1||w>8192||h>8192||w*h>16777216)
    throw new RangeError('Raster dimensions exceed the canvas budget');
}
function finiteRaster(source){
  const {width:w,height:h,data}=source??{};
  if(!Number.isSafeInteger(w)||!Number.isSafeInteger(h)||w<1||h<1||!Number.isSafeInteger(w*h)||
    !(Array.isArray(data)||ArrayBuffer.isView(data)&&typeof data.length==='number'))return false;
  const n=source.channels??data.length/(w*h);
  if(!Number.isSafeInteger(n)||n<1||n>4||data.length!==w*h*n)return false;
  if(!bytes(data))for(let i=0;i<data.length;i++)if(!Number.isFinite(data[i]))return false;
  return true;
}
function view(source){
  dimensions(source?.width,source?.height);
  if(!finiteRaster(source))throw new TypeError('Expected a raster with one to four finite channels');
  const {width,height,data,channels=data.length/(width*height),pivot}=source;
  if(pivot!==undefined&&(!Array.isArray(pivot)||pivot.length!==2||!Number.isFinite(pivot[0])||!Number.isFinite(pivot[1])))
    throw new TypeError('Raster pivot needs two finite coordinates');
  return {width,height,channels,data,pivot};
}
function aligned(source,w,h,one=false){
  const r=view(source);
  if(w!==r.width||h!==r.height||one&&r.channels!==1)
    throw new RangeError('Raster channels must have matching dimensions'+(one?' and one channel each':''));
  return r;
}
function image({width,height,pivot},channels,data){
  return {width,height,channels,data,...(pivot&&{pivot:pivot.slice()})};
}
export function rasterRuns(K,valid){
  const mathOps=Object.fromEntries(['add','subtract','multiply','divide','min','max','difference','power','greater','less','equal']
    .map(key=>[key,K[key]]));
  function math({a,b,op}){
    const left=view(a),{width,height,channels,data}=left;
    if(!Object.hasOwn(mathOps,op))throw new RangeError('Unknown raster math operation '+op);
    const right=Number.isFinite(b)?null:aligned(b,width,height);
    if(right&&right.channels!==channels&&right.channels!==1)
      throw new RangeError('Raster math needs matching channel counts or a single-channel right operand');
    const out=new Float64Array(data.length),apply=mathOps[op];
    for(let i=0;i<data.length;i++){
      const v=apply(data[i],right?right.data[right.channels===1?K.floor(K.divide(i,channels)):i]:b);
      if(!Number.isFinite(v))throw new RangeError('Raster math returned a nonfinite sample at index '+i);
      out[i]=v;
    }
    return image(left,channels,out);
  }
  function canvas({width,height,color=[0,0,0,0]}={}){
    dimensions(width,height);
    if(!valid('rgb8',color))throw new TypeError('Canvas color needs three or four values from 0 to 255');
    const pixel=[0,1,2,3].map(i=>K.byte(color[i]??255)),data=new Uint8Array(width*height*4);
    for(let i=0;i<data.length;i+=4)data.set(pixel,i);
    return image({width,height},4,data);
  }
  function rgba(source){
    const r=view(source),{width,height,channels:n,data}=r;
    if(n===4&&bytes(data))return image(r,4,Uint8Array.from(data));
    const out=new Uint8Array(width*height*4),alpha=K.alphaIndex(n),rgb=[0,1,2].map(c=>K.channelIndex(n,c));
    for(let i=0,j=0;j<out.length;i+=n,j+=4){
      for(let c=0;c<3;c++)out[j+c]=K.byte(data[i+rgb[c]]);
      out[j+3]=alpha<0?255:K.toByte(K.unit(data[i+alpha],255));
    }
    return image(r,4,out);
  }
  function sampler({data,channels:n},key){
    if(Number.isInteger(key)&&K.indexValid(key,n))return i=>data[i*n+key];
    if(key==='alpha'){
      const a=K.alphaIndex(n);
      return a<0?()=>255:i=>data[i*n+a];
    }
    if(key==='luma')return n<3?i=>data[i*n]:i=>K.luminance(data[i*n],data[i*n+1],data[i*n+2]);
    const c=['r','g','b'].indexOf(key);
    if(c<0)throw new RangeError('Unknown or unavailable raster channel '+key);
    const lane=K.channelIndex(n,c);
    return i=>data[i*n+lane];
  }
  function channel({source,options:{channel:key=0}={}}){
    const r=view(source),read=sampler(r,key);
    return image(r,1,Float64Array.from({length:r.width*r.height},(_,i)=>read(i)));
  }
  function channels({planes}){
    if(!Array.isArray(planes)||!planes.length||planes.length>4)
      throw new RangeError('Provide one to four raster channels or constants');
    const base=view(planes.find(p=>!Number.isFinite(p))),{width,height}=base;
    const readers=Array.from(planes,p=>Number.isFinite(p)?()=>p:sampler(aligned(p,width,height,true),0));
    const out=new Float64Array(width*height*planes.length);
    for(let i=0;i<width*height;i++){
      const at=K.offset(i,0,width,planes.length);
      for(let c=0;c<planes.length;c++)out[at+c]=readers[c](i);
    }
    return image(base,planes.length,out);
  }
  function coverage(mask,width,height,{channel='luma',scale=255,invert=false}={}){
    if(!Number.isFinite(scale)||scale<=0||typeof invert!=='boolean')
      throw new RangeError('Raster mask needs a positive scale and a boolean invert flag');
    const read=sampler(aligned(mask,width,height),channel);
    return i=>{
      const a=K.unit(read(i),scale);
      return invert?K.subtract(1,a):a;
    };
  }
  function mask({source,mask,options}){
    const result=rgba(source),{width,height,data}=result;
    const read=coverage(mask,width,height,options);
    for(let i=0;i<width*height;i++){
      const index=i*4+3;
      data[index]=K.byte(K.multiply(data[index],read(i)));
    }
    return result;
  }
  function mix({source,edited,mask,options:{amount=1,maskMode='alpha',invert=false,keepTransparentRGB=false,channels=15}={}}){
    const value=rgba(source),{width,height,data}=value;
    aligned(edited,width,height);
    if(!Number.isFinite(amount)||amount<0||amount>1||!['alpha','mean'].includes(maskMode)||typeof invert!=='boolean'||
        typeof keepTransparentRGB!=='boolean'||!Number.isSafeInteger(channels)||channels<0||channels>15)
      throw new RangeError('Invalid raster mix amount, channel selection or mask mode');
    const next=rgba(edited).data;
    if(mask!=null)aligned(mask,width,height);
    const gate=mask==null?null:rgba(mask).data;
    for(let i=0;i<data.length;i+=4){
      let weight=1;
      if(gate){
        weight=maskMode==='alpha'?K.fromByte(gate[i+3]):K.mean(gate[i],gate[i+1],gate[i+2],gate[i+3]);
        if(invert)weight=K.subtract(1,weight);
      }
      const t=K.multiply(weight,amount);
      for(let c=0;c<4;c++){
        if(!(channels&(1<<c)))continue;
        const preserve=c<3&&keepTransparentRGB;
        if(preserve&&!next[i+3])continue;
        data[i+c]=preserve&&!data[i+3]?next[i+c]:K.blendByte(data[i+c],next[i+c],t);
      }
    }
    return value;
  }
  function crop({source,options:{x,y,width,height}={}}){
    const {data,channels:n,width:w,height:h,pivot:p}=view(source);
    dimensions(width,height);
    if(![x,y].every(Number.isSafeInteger)||x<0||y<0||x+width>w||y+height>h)
      throw new RangeError('Crop rectangle must lie inside the raster');
    const out=allocate(data,width*height*n);
    for(let row=0;row<height;row++){
      const at=K.offset(x,y+row,w,n);
      out.set(data.slice(at,at+width*n),row*width*n);
    }
    return image({width,height,pivot:p&&[K.subtract(p[0],x),K.subtract(p[1],y)]},n,out);
  }
  function remap(r,xs,ys,pivot){
    const {data,channels:n}=r,width=xs.length,height=ys.length,out=allocate(data,width*height*n);
    let dst=0;
    for(const y of ys)for(const x of xs){
      const at=K.offset(x,y,r.width,n);
      for(let c=0;c<n;c++)out[dst++]=data[at+c];
    }
    return image({width,height,pivot},n,out);
  }
  function nineSlice({source,options:{width,height,insets,fill='stretch'}={}}){
    const r=view(source);
    dimensions(width,height);
    if(!Array.isArray(insets)||insets.length!==4||!Array.from(insets).every(n=>Number.isSafeInteger(n)&&n>=0)||
      !['stretch','repeat'].includes(fill))throw new TypeError('Nine-slice needs four nonnegative insets and stretch or repeat fill');
    function axis(from,to,a,b){
      const src=from-a-b,dst=to-a-b;
      if(src<0||dst<0||!src&&dst)throw new RangeError('Nine-slice insets do not fit source or target');
      return Array.from({length:to},(_,i)=>K.slice(i,from,to,a,b,Number(fill==='repeat')));
    }
    const [l,t,right,b]=insets,xs=axis(r.width,width,l,right),ys=axis(r.height,height,t,b);
    return remap(r,xs,ys,r.pivot&&[K.place(r.pivot[0],r.width,width,l,right),K.place(r.pivot[1],r.height,height,t,b)]);
  }
  function resize({source,options:{width,height,filter='nearest',premultiply=true}={}}){
    const r=view(source),{data,channels:n,width:w,height:h,pivot:p}=r;
    dimensions(width,height);
    const pivot=p&&[K.rescale(p[0],width,w),K.rescale(p[1],height,h)];
    const axis=(from,to,fn)=>Array.from({length:to},(_,i)=>fn(i,from,to));
    if(filter==='nearest')return remap(r,axis(w,width,K.nearest),axis(h,height,K.nearest),pivot);
    if(filter!=='bilinear'||typeof premultiply!=='boolean')throw new RangeError('Invalid raster resize filter');
    const out=allocate(data,width*height*n),alpha=premultiply?K.alphaIndex(n):-1;
    const xs=axis(w,width,K.parts),ys=axis(h,height,K.parts),quantize=bytes(data);
    let dst=0;
    for(const [y,Y,fy] of ys)for(const [x,X,fx] of xs){
      const indices=[K.offset(x,y,w,n),K.offset(X,y,w,n),K.offset(x,Y,w,n),K.offset(X,Y,w,n)];
      const weights=K.weights(fx,fy);
      let sum=1;
      if(alpha>=0){
        sum=0;
        for(let j=0;j<4;j++){
          weights[j]=K.multiply(weights[j],K.unit(data[indices[j]+alpha],255));
          sum=K.add(sum,weights[j]);
        }
      }
      for(let c=0;c<n;c++){
        const value=c===alpha?K.multiply(sum,255):sum?K.weighted(...indices.map(i=>data[i+c]),...weights,sum):0;
        out[dst++]=quantize?K.byte(value):value;
      }
    }
    return image({width,height,pivot},n,out);
  }
  function colorChannels({source,options:{order=['r','g','b','alpha']}={}}){
    if(!finiteRaster(source)||source.width*source.height>8e6)throw new RangeError('Color operation needs a bounded raster');
    const value=rgba(source);
    if(!Array.isArray(order)||![3,4].includes(order.length))throw new TypeError('Provide three or four output channel selectors');
    const readers=Array.from(order,item=>{
      if(Number.isFinite(item)&&item>=0&&item<=255)return ()=>K.round(item);
      const {channel,gain=1,bias=0}=typeof item==='string'?{channel:item}:item??{};
      if(!['r','g','b','alpha','luma'].includes(channel)||!Number.isFinite(gain)||!Number.isFinite(bias))
        throw new TypeError('A channel selector needs a named input and finite gain or bias');
      const read=sampler(value,channel);
      return i=>K.level(read(i),gain,bias);
    });
    for(let i=0;i<value.width*value.height;i++)value.data.set(readers.map(read=>read(i)),4*i);
    return value;
  }
  function select({sources,index}){
    if(!Number.isSafeInteger(index)||index<0||!K.indexValid(index,sources.length))
      throw new RangeError('Raster selection index is out of range');
    return sources[index];
  }
  const runs={'color.channels':args=>({value:colorChannels(args)})};
  for(const [key,fn] of Object.entries({canvas,rgba:({source})=>rgba(source),channel,channels,mask,mix,math,crop,resize,nineSlice,select}))
    runs['raster.'+key]=args=>({value:fn(args)});
  return {...runs,...layerRuns(K,{dimensions,view,aligned,image,coverage})};
}
