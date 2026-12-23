import {numberValue} from './numeric-values.mjs';
const vector=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite);
const positive=n=>Number.isFinite(n)&&n>1e-8;
const triple=p=>vector(p)?p:[0,0,0];
const width=f=>Number.isFinite(f?.footprint)&&f.footprint>0?f.footprint:0;

export function masks(I,distance){
  function triplanar(sample,{scale=1,origin=[0,0,0],sharpness=4}={}){
    const sizes=typeof scale==='number'?[scale,scale,scale]:scale;
    const samplers=typeof sample==='function'?[sample,sample,sample]:sample;
    if(!vector(sizes)||!sizes.every(positive)||!vector(origin)||
      !Array.isArray(samplers)||samplers.length!==3||!samplers.every(fn=>typeof fn==='function')||
      !Number.isFinite(sharpness)||sharpness<.25||sharpness>32)
      throw new Error('Triplanar mapping needs planar samplers, positive scales and valid weights');
    const pos=origin.slice(),stretch=sizes.slice(),inputs=samplers.slice();
    return function(x,y,z,frame){
      let rgb,output=[];
      for(const {axis,u,v,sign,footprint,weight} of I.planes([+x,+y,+z],pos,stretch,triple(frame?.normal),sharpness,width(frame))){
        const value=inputs[axis](numberValue(u),numberValue(v),{axis,sign,footprint:footprint.map(numberValue)});
        const color=vector(value);
        if((!Number.isFinite(value)&&!color)||(rgb!==undefined&&color!==rgb))
          throw new Error('Triplanar samples must all share a scalar or RGB format');
        rgb=color;
        output=I.accumulate(output,color?value:[value],weight).map(numberValue);
      }
      return rgb?output:output[0]??0;
    };
  }
  function tangent(sample,{scale=[1,1],origin=[0,0,0],angle=0,coordinates}={}){
    if(typeof sample!=='function'||!vector(origin)||!Array.isArray(scale)||scale.length!==2||
      !scale.every(positive)||!Number.isFinite(angle)||(coordinates!==undefined&&typeof coordinates!=='function'))
      throw new Error('Tangent mapping needs a planar sampler, world origin and two scales');
    const pos=origin.slice(),sizes=scale.slice();
    return function(x,y,z,frame){
      const uv=coordinates?coordinates(x,y,z,frame):I.uv([+x,+y,+z],pos,triple(frame?.normal),vector(frame?.tangent)?frame.tangent:[]).map(numberValue);
      if(!Array.isArray(uv)||uv.length!==2||!uv.every(Number.isFinite))
        throw new Error('Tangent coordinates must be two finite numbers');
      const [u,v,...footprint]=I.rotate(...uv,angle,...sizes,width(frame)).map(numberValue);
      return sample(u,v,{footprint});
    };
  }
  function threshold(field,{level=.5,feather=0,samples=5,seed=0,invert=false}={}){
    if(typeof field!=='function'||!Number.isFinite(level)||!Number.isFinite(feather)||feather<0||
      !Number.isSafeInteger(samples)||samples<1||samples>11||!Number.isSafeInteger(seed)||typeof invert!=='boolean')
      throw new Error('Threshold masks need a field, finite level and bounded sample count');
    const strata=I.strata(samples,seed>>>0);
    function evaluate(x,y,z,frame){
      const value=field(x,y,z,frame);
      if(!Number.isFinite(value))throw new Error('Threshold masks must sample a finite scalar field');
      return value;
    }
    return function(x,y,z,frame){
      const f=width(frame);
      const points=I.locations([+x,+y,+z],triple(frame?.normal),vector(frame?.tangent)?frame.tangent:[],f,strata);
      const subframe=points.length&&{...frame,footprint:I.footprint(f,samples)};
      const values=points.length?points.map(p=>evaluate(...p.map(numberValue),subframe)):[evaluate(x,y,z,frame)];
      return numberValue(I.cover(values,level,feather,invert));
    };
  }
  function outline(mask,{size,spacing=1,outer=1,inner=0,feather=0,maxCells}={}){
    if(![outer,inner,feather].every(v=>Number.isFinite(v)&&v>=0))throw new Error('Distance outlines need nonnegative widths');
    const result=distance(mask,{size,spacing,signed:true,indices:false,maxCells});
    const outside=new Float32Array(result.distance.length),inside=new Float32Array(outside.length);
    for(const [i,d] of result.distance.entries())[outside[i],inside[i]]=I.outline(d,outer,inner,feather);
    return Object.freeze({size:result.size,distance:result.distance,outside,inside});
  }
  return {triplanar,tangent,threshold,outline};
}

export function installMasks({ink,provide,load}){
  const api=masks(ink('portcolor_masks'),(...args)=>load('KIT.procedural.geometry.distanceTransform')(...args));
  for(const [name,fn] of Object.entries(api))provide('KIT.procedural.materials.'+name,fn);
}
