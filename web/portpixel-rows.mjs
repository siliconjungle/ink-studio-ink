import {validRaster} from './portpixel-values.mjs';
import {numberValue as num} from './numeric-values.mjs';
const finite=Number.isFinite;
const coordinate=n=>Number.isSafeInteger(n)&&n>=0&&n<=65536;
export function view(source){
  if(!validRaster(source)||source.width>8192||source.height>8192||source.width*source.height>4e6)
    throw new RangeError('Pixel effects need a bounded raster of at most four million pixels');
  return source;
}
function changes(edits=[]){
  if(!Array.isArray(edits)||edits.length>4096)throw new TypeError('Scanline edits need an array of up to 4096 ranges');
  return Array.from(edits,edit=>{
    if(!edit||Object.getPrototypeOf(edit)!==Object.prototype||Object.keys(edit).some(k=>!['mode','start','count','source'].includes(k)))
      throw new TypeError('Invalid scanline edit');
    const {mode,start,count=1,source}=edit;
    if(!['repeat','skip','blank'].includes(mode)||!coordinate(start)||!coordinate(count)||count===0||
       source!==undefined&&(mode!=='repeat'||!coordinate(source)))
      throw new RangeError('Scanline edit needs a valid mode, start, count and optional repeat source');
    return {mode,start,count,source:source??-1};
  });
}
export function rgba(value){
  if(typeof value!=='string'||!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value))
    throw new TypeError('Drawing color must be #rrggbb or #rrggbbaa');
  return value.slice(1).match(/../g).map(s=>parseInt(s,16));
}
export function installRows({ink,load,provide}){
  const I=ink('portpixel_rows');
  function scanlineRemap(source,{edits}={}){
    const {width,height,data,pivot}=view(source);
    if(pivot!==undefined&&(!Array.isArray(pivot)||pivot.length!==2||!Array.from(pivot).every(finite)))
      throw new TypeError('Raster pivot needs two finite coordinates');
    const channels=source.channels??data.length/(width*height);
    const addresses=Int32Array.from(I.addresses(changes(edits),height));
    const input=ArrayBuffer.isView(data)?data:Float64Array.from(data);
    const Type=data instanceof Uint8Array||data instanceof Uint8ClampedArray?Uint8Array:Float64Array;
    const output=new Type(data.length),stride=width*channels;
    addresses.forEach((row,i)=>{
      if(row>=0)output.set(input.subarray(row*stride,(row+1)*stride),i*stride);
    });
    return {value:{width,height,channels,data:output,...(pivot!==undefined&&{pivot:[...pivot]})},
      addresses:{width:1,height,channels:1,data:addresses}};
  }
  function glow(source,{channel:name='alpha',threshold=1,radius=5,sigma,strength=1.2,color='#ffc476',placement='behind',mode='screen'}={}){
    if(!finite(threshold)||!finite(strength)||strength<0||strength>16||!['behind','over'].includes(placement)||
       !['normal','screen','add'].includes(mode))throw new RangeError('Invalid glow threshold, strength, placement or blend');
    const image=load('KIT.procedural.raster.rgba')(view(source)),{width,height}=image;
    const channels=source.channels??source.data.length/(width*height);
    const samples=load('KIT.procedural.raster.channel')(source,{channel:name??([2,4].includes(channels)?'alpha':'luma')}).data;
    if(!Number.isSafeInteger(radius)||radius<0||radius>64||sigma!==undefined&&(!finite(sigma)||sigma<=0))
      throw new RangeError('Blur needs a radius from 0 to 64 and a positive sigma');
    const kernel=I.gaussian(radius,sigma??-1);
    if(radius&&width*height*kernel.length*2>96e6)throw new RangeError('Pixel filter exceeds its sample budget');
    const field=new Float32Array(width*height);
    for(let p=0;p<field.length;p+=width){
      const data=Array.from(source.data.slice(p*channels,(p+width)*channels));
      const values=I.coverage(Array.from(samples.slice(p,p+width)),data,channels,threshold,name==='alpha');
      field.set(I.convolve(values,kernel,radius).map(num),p);
    }
    if(radius)for(let x=0;x<width;x++){
      const column=Array.from({length:height},(_,y)=>field[y*width+x]);
      I.convolve(column,kernel,radius).forEach((v,y)=>{field[y*width+x]=num(v);});
    }
    const tint=rgba(color),data=new Uint8Array(field.length*4),mask=new Uint8Array(field.length);
    for(let p=0;p<field.length;p+=4096){
      const block=I.tint(Array.from(field.subarray(p,p+4096)),tint,strength);
      data.set(block.colors,p*4);
      mask.set(block.mask,p);
    }
    const glow={width,height,channels:4,data};
    const layers=placement==='behind'?[{source:glow},{source:image}]:[{source:image},{source:glow,mode}];
    const value=load('KIT.procedural.raster.stack')({width,height,layers}).value;
    return {value:image.pivot?{...value,pivot:image.pivot.slice()}:value,glow,mask:{width,height,channels:1,data:mask}};
  }
  const prefix='KIT.procedural.pixelEffects.';
  for(const [name,fn] of Object.entries({scanlineRemap,glow})){
    provide(prefix+name,fn);
    provide(prefix+'operations.fx%2E'+name+'.run',({source,options})=>fn(source,options));
  }
}
