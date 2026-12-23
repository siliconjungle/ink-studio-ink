import {validRaster} from './portpixel-values.mjs';
import {registerChanges} from './portpixel-address.mjs';

const bounded=(w,h)=>[w,h].every(n=>Number.isSafeInteger(n)&&n>0&&n<=8192)&&w*h<=1048576;
function color(value){
  if(typeof value!=='string')throw new TypeError('Raster schedule colors need hex RGB or RGBA');
  if(!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value))throw new TypeError('Drawing color must be #rrggbb or #rrggbbaa');
  return value.slice(1).match(/../g).map(s=>Number.parseInt(s,16));
}
export function installSchedule({ink,provide,load},{prepare,int}){
  const I=ink('portpixel_schedule'),A=ink('portpixel_address');
  function rasterSchedule(source,{width=source?.width,height=source?.height,time=0,schedule=[],palette,cycles={},wrap=false}={}){
    if(!bounded(width,height)||!bounded(source?.width,source?.height)||!Number.isFinite(time))
      throw new RangeError('Raster schedule needs bounded input and output grids and a finite clock');
    if(typeof wrap!=='boolean')throw new TypeError('Raster schedule wrap must be a boolean');
    if(palette!==undefined&&(!Array.isArray(palette)||!int(palette.length,1,256)))
      throw new RangeError('Raster schedule needs a palette of 1 to 256 colors');
    const base=Array.from(palette??[],color);
    const groups=prepare(cycles,index=>{
      if(!int(index,0,base.length-1))throw new RangeError('Raster schedule cycle needs an in-range indexed palette slot');
      return index;
    });
    const entries=typeof schedule==='function'?schedule({width,height,time})??[]:schedule;
    const changes=registerChanges(entries,base.length,color);
    const rows=A.registers(changes,height);
    const banks=base.length?I.banks(I.cycle(base,groups,time),changes,height):null;
    const {width:w,height:h,data:input,channels=input?.length/(w*h)}=source;
    let rgba;
    if(banks){
      if(![1,2].includes(channels)||(!Array.isArray(input)&&!ArrayBuffer.isView(input))||input.length!==w*h*channels)
        throw new RangeError('Raster schedule indices need a bounded one- or two-channel raster');
      for(let i=0;i<input.length;i+=channels){
        if(!int(input[i],-1,base.length-1)||channels===2&&!int(input[i+1],0,255))
          throw new RangeError('Raster schedule indices or coverage are out of range');
      }
    }else{
      if(!validRaster(source)||source.colorSpace==='srgb-linear'||!input.every(n=>Number.isFinite(n)&&n>=0&&n<=255))
        throw new TypeError('Raster schedule needs a display or indexed raster');
      rgba=load('KIT.procedural.raster.rgba')(source).data;
    }
    const data=new Uint8Array(width*height*4),format={width,height,w,h,wrap};
    for(let y=0;y<height;y++){
      const indices=I.addresses(format,rows[y],y);
      if(banks){
        const slots=indices.map(p=>p<0?-1:input[p*channels]);
        const alpha=channels===2?indices.map(p=>p<0?0:input[p*2+1]):[];
        data.set(I.resolve(slots,alpha,banks[y]),y*width*4);
      }else indices.forEach((p,x)=>{
        if(p>=0)data.set(rgba.subarray(4*p,4*p+4),(y*width+x)*4);
      });
    }
    return {width,height,channels:4,data};
  }
  provide('KIT.procedural.pixelEffects.rasterSchedule',rasterSchedule);
  provide('KIT.procedural.pixelEffects.operations.fx%2ErasterSchedule.run',
    ({source,options},{time})=>({value:rasterSchedule(source,{time,...options})}));
}
