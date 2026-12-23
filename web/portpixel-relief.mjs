import {numberValue as num} from './numeric-values.mjs';
import {view,rgba} from './portpixel-rows.mjs';

const plane=({width,height},data)=>({width,height,channels:1,data});
const chunk=(data,start,size)=>Array.from(data.subarray(start,start+size));
const finite=Number.isFinite,maxCells=6000000;
export function installRelief({ink,provide,load}){
  const I=ink('portpixel_relief'),R=ink('portpixel_rows');
  const service=(name,...args)=>load('KIT.procedural.'+name)(...args);
  const image=source=>service('raster.rgba',view(source));
  function channel(source,name){
    const {width,height,data}=view(source),count=source.channels??data.length/(width*height);
    return service('raster.channel',source,{channel:name??([2,4].includes(count)?'alpha':'luma')}).data;
  }
  function selection(source,{channel:name,threshold=128,invert=false}={}){
    if(!finite(threshold)||typeof invert!=='boolean')throw new TypeError('Invalid pixel selection threshold or invert flag');
    const samples=channel(source,name),{data,channels=data.length/samples.length}=source;
    const binary=new Uint8Array(samples.length);
    for(let p=0;p<samples.length;p+=8192){
      const input=Array.from(data.slice(p*channels,(p+8192)*channels));
      binary.set(I.select(chunk(samples,p,8192),input,channels,threshold,invert),p);
    }
    return binary;
  }
  function padded(source,options,radius=0){
    const {width,height}=view(source),{width:w,height:h,pad}=I.padded(width,height,radius);
    if(w>8192||h>8192||w*h>maxCells)throw new RangeError('Pixel shape exceeds the padded distance budget');
    const binary=selection(source,options),mask=new Uint8Array(w*h);
    for(let y=0;y<height;y++)mask.set(binary.subarray(y*width,(y+1)*width),(y+pad)*w+pad);
    return {size:[w,h],mask,binary,pad,row:(data,y)=>chunk(data,(y+pad)*w+pad,width)};
  }
  const distance=(shape,mask=shape.mask,signed=true,indices=false)=>
    service('geometry.distanceTransform',mask,{size:shape.size,maxCells,indices,signed});
  function erode(source,options={}){
    const {radius=1}=options;
    if(!finite(radius)||radius<0||radius>128)throw new RangeError('Erosion radius must be in [0,128]');
    const value=image(source),{width:w,height:h,data}=value,shape=padded(source,options);
    const inside=radius?distance(shape).distance:null,mask=new Uint8Array(w*h);
    for(let y=0;y<h;y++){
      const p=y*w;
      const row=I.erode(chunk(data,p*4,w*4),chunk(shape.binary,p,w),inside?shape.row(inside,y):[],radius);
      data.set(row.pixels,p*4);mask.set(row.mask,p);
    }
    return {value,mask:plane(value,mask)};
  }
  function outline(source,options={}){
    const {outer=1,inner=0,feather=0,color='#1b2036',innerColor=color}=options;
    if(![outer,inner,feather].every(n=>finite(n)&&n>=0&&n<=128))throw new RangeError('Outline widths must be in [0,128]');
    const value=image(source),{width,height,data}=value,shape=padded(source,options);
    const fields=service('materials.outline',shape.mask,{size:shape.size,outer,inner,feather,maxCells});
    const a=rgba(color),b=rgba(innerColor);
    const outside=new Uint8Array(width*height),inside=new Uint8Array(width*height);
    const under={width,height,channels:4,data:new Uint8Array(data.length)};
    for(let y=0;y<height;y++){
      const p=y*width;
      const line=I.inner(chunk(data,p*4,width*4),shape.row(fields.inside,y),b);
      const layer=R.tint(shape.row(fields.outside,y),a,1);
      data.set(line.pixels,p*4);inside.set(line.mask,p);
      under.data.set(layer.colors,p*4);outside.set(layer.mask,p);
    }
    const merged=service('raster.stack',{width,height,layers:[{source:under},{source:value}]}).value;
    return {value:value.pivot?{...merged,pivot:value.pivot.slice()}:merged,outer:plane(value,outside),inner:plane(value,inside)};
  }
  function bevel(source,options={}){
    const {width=3,direction=[-1,-1],strength=.8,highlight='#fff1d4',shadow='#25304f'}=options;
    if(!finite(width)||width<=0||width>128||!Array.isArray(direction)||direction.length!==2||
       !Array.from(direction).every(finite)||!finite(strength)||strength<0||strength>1)
      throw new RangeError('Bevel needs a positive width, direction and strength in [0,1]');
    const magnitude=num(I.magnitude(...direction));
    if(!finite(magnitude)||!magnitude)throw new RangeError('Bevel light direction must be nonzero');
    const value=image(source),{width:w,height:h,data}=value,shape=padded(source,options);
    const signed=distance(shape).distance,stride=shape.size[0],height=new Float32Array(w*h);
    const style=I.light(...direction,width,strength,rgba(highlight),rgba(shadow));
    const relief=y=>I.relief(chunk(signed,y*stride,stride),width);
    let above=relief(0),current=relief(1);
    for(let y=0;y<h;y++){
      const p=y*w,below=relief(y+2);
      const line=I.bevel(chunk(data,p*4,w*4),chunk(shape.binary,p,w),above,current,below,style);
      data.set(line.pixels,p*4);height.set(line.height,p);
      above=current;current=below;
    }
    return {value,height:plane(value,height)};
  }
  function repair(source,options={}){
    const {radius=1,method='close',maxGap=1,color}=options;
    if(!finite(radius)||radius<0||radius>128||!Number.isSafeInteger(maxGap)||maxGap<1||maxGap>64||
       !['close','bridge'].includes(method))throw new RangeError('Invalid gap repair method, radius or maximum gap');
    const value=image(source),{width:w,height:h}=value,replacement=color===undefined?[]:rgba(color);
    if(replacement.length===3)replacement.push(255);
    const shape=method==='close'?padded(source,options,radius):null;
    const binary=shape?.binary??selection(source,options);
    const mask=new Uint8Array(binary.length),added=new Uint8Array(binary.length);
    // Donors are always in the original selection and never destinations.
    function apply(start,count,owners){
      const result=I.repair(start,chunk(binary,start,count),owners);
      mask.set(result.mask,start);added.set(result.added,start);
      for(const {dest,src} of result.copies)
        value.data.set(replacement.length?replacement:value.data.subarray(src,src+4),dest);
    }
    if(method==='bridge'){
      if(binary.length*maxGap*8>96e6)throw new RangeError('Gap repair exceeds its bridge sample budget');
      const step=Math.max(1,Math.floor(8192/w));
      for(let y=0;y<h;y+=step){
        const count=Math.min(step,h-y)*w;
        const lo=Math.max(0,y-maxGap),hi=Math.min(h,y+step+maxGap);
        const grid={w,h:hi-lo,gap:maxGap};
        apply(y*w,count,I.bridge(grid,chunk(binary,lo*w,(hi-lo)*w),(y-lo)*w,count,lo*w));
      }
    }else if(radius&&binary.includes(1)){
      const spread=distance(shape,shape.mask,false,true);
      const expanded=new Uint8Array(spread.distance.length);
      for(let p=0;p<expanded.length;p+=8192)expanded.set(I.binary(chunk(spread.distance,p,8192),radius),p);
      const closed=distance(shape,expanded).distance;
      for(let y=0;y<h;y++)apply(y*w,w,I.close(chunk(binary,y*w,w),shape.row(closed,y),shape.row(spread.nearest,y),w,shape.pad,radius));
    }else{
      for(let y=0;y<h;y++)apply(y*w,w,[]);
    }
    return {value,mask:plane(value,mask),added:plane(value,added)};
  }
  function tvStatic(source,options={}){
    const value=image(source),{width,height,data}=value;
    const noise=service('generator.tvStatic',{...options,width,height}).data;
    for(let i=0;i<data.length;i+=16384)data.set(I.noise(chunk(data,i,16384),chunk(noise,i,16384)),i);
    return value;
  }
  const prefix='KIT.procedural.pixelEffects.';
  for(const [name,fn] of Object.entries({erode,outline,bevel,repair,tvStatic})){
    provide(prefix+name,fn);
    provide(prefix+'operations.fx%2E'+name+'.run',name==='tvStatic'?
      ({source,options},{seed,time})=>({value:tvStatic(source,{seed,time,...options})}):({source,options})=>fn(source,options));
  }
  return {selection,image,channel};
}
