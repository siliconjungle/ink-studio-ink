import {numberValue as num} from './numeric-values.mjs';
import {playback} from './portworld-playback.mjs';
import {installEvidence} from './portworld-evidence.mjs';

export function installComparison({ink,load,provide}){
  installEvidence({ink,load,provide});
  const I=ink('portworld_compare');
  const channels=['luminance','red','green','blue'];
  const check=(ok,message)=>{if(!ok)throw TypeError('Comparison views: '+message)};
  const color=value=>{
    const rgb=typeof value==='string'&&I.color(value);
    check(rgb.length===3,'difference colors need six-digit RGB hex');
    return rgb;
  };
  let api,linear;
  const views=()=>api??=playback(load('KIT'),I,{num,color,channels,check});
  const table=()=>linear??=I.lookup();
  function dimensions(width,height,mode){
    const both=mode==='side-by-side';
    const valid=n=>typeof n==='number'&&I.integer(n,1,Number.MAX_SAFE_INTEGER);
    check(valid(width)&&valid(height)&&(!both||width>=2),'invalid comparison dimensions');
    return I.dimensions(width,height,both);
  }
  const chunk=2048;
  const slice=({pixels,stride,alpha},at,end)=>({stride,pixels:Array.from(pixels.subarray(at*stride,end*stride)),
    alpha:stride===3&&alpha?Array.from(alpha.subarray(at,end)):[]});
  function measure(left,right,{channel='luminance'}={}){
    const [a,b]=views().pair(left,right),c=channels.indexOf(channel);
    check(c>=0,'invalid difference channel');
    const values=new Float32Array(a.w*a.h);
    for(let p=0;p<values.length;p+=chunk)
      values.set(I.measure(slice(a,p,p+chunk),slice(b,p,p+chunk),c,table()),p);
    return {w:a.w,h:a.h,values};
  }
  function compose(left,right,options){
    const {mode,axis,divider,difference}=views().settings(options),[a,b]=views().pair(left,right);
    const {w,h}=a,both=mode==='side-by-side',width=I.output_width(w,mode);
    const rgb=new Uint8Array(width*h*3);
    if(mode==='difference'){
      const {channel,gain,deadband,opacity,context,negative,positive}=difference;
      const paint={channel:channels.indexOf(channel),gain,deadband,opacity,context,cool:color(negative),warm:color(positive)};
      for(let p=0;p<w*h;p+=chunk)
        rgb.set(I.difference(slice(a,p,p+chunk),slice(b,p,p+chunk),paint,table()),p*3);
    }else{
      for(let y=0;y<h;y++)for(let x=0;x<w;x+=chunk){
        const tile=I.tile(w,h,x,y,width,chunk,axis==='x'),p=tile.offset,end=p+tile.count;
        const l=slice(a,p,end),r=slice(b,p,end);
        if(both){
          rgb.set(I.paint_row(l),tile.left);
          rgb.set(I.paint_row(r),tile.right);
        }else rgb.set(I.swipe(l,r,divider,tile.axis,tile.size,axis==='x'),tile.left);
      }
    }
    return {w:width,h,rgb};
  }
  for(const [key,method] of Object.entries({color,dimensions,settings:options=>views().settings(options),
    create:options=>views().create(options),compose,measure}))
    provide('KIT.comparison.'+key,method,{partial:key==='create'});
}
