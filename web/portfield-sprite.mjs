import {xyz,array} from './portfield-sample.mjs';
import {numberValue} from './numeric-values.mjs';
const uv=([x,y])=>({x,y});
const validField=v=>typeof v==='function'||typeof v?.sample==='function';
const validMaterial=v=>v?.format==='ink-studio/field-sprite-material'&&typeof v.sample==='function';

export function spriteGenerator({I,load,raster,range,integer,vector,dimensions,sampleField,color,validRaster,validPalette}){
  const validSurface=v=>v?.format==='ink-studio/field-sprite-surface'&&
    [v.value,v.position,v.normal,v.illumination,v.coverage].every(validRaster);
  const pack=frame=>({min:xyz(frame.min),max:xyz(frame.max),span:xyz(frame.span),center:xyz(frame.center)});
  const neutral=Object.freeze(raster(1,1,Object.freeze([128])));
  const projected=['cylinder-y','xy','xz','yz','triplanar'];
  const addresses=['clamp','wrap','mirror','transparent'];

  function paletteSampler(ramp) {
    if (ramp==null) return null;
    const parse=load('KIT.procedural.materials.perceptual.parse');
    if (validPalette(ramp)) {
      const colors=Array.from(ramp.palette ?? ramp,parse);
      return t=>colors[I.slot(t,colors.length)];
    }
    if (Array.isArray(ramp.stops))
      return load('ColorCurves.ramp')({stops:ramp.stops,interpolation:ramp.interpolation ?? 'step'},parse);
    throw new TypeError('Field sprite material ramp needs an Ink palette or ordered color stops');
  }

  function textureSampler(source,{projection,scale,offset,filter,edgeU,edgeV,sharpness}) {
    if (!validRaster(source) || source.width*source.height>262144)
      throw new RangeError('Field sprite material texture needs a raster of up to 262,144 pixels');
    const sample=load('KIT.procedural.rasterWarp.createSampler')(source,{filter,edgeU,edgeV});
    const config={projection,scale:uv(scale),offset:uv(offset),sharpness};
    const part=new Float64Array(4);
    return (point,normal,frame)=>{
      const planes=I.planes(xyz(point),xyz(normal),pack(frame),config);
      const inputs=planes.map(({u,v})=>{
        sample(numberValue(u),numberValue(v),part);
        return Array.from(part);
      });
      return I.texture(planes,inputs).map(numberValue);
    };
  }
  function fieldMaterial({texture=neutral,mask=null,maskTexture=null,ramp=null,projection='triplanar',
    scale=[1,1],offset=[0,0],filter='nearest',edgeU=projection==='cylinder-y' ? 'wrap' : 'clamp',edgeV='clamp',
    sharpness=4,opacity=1,maskLevel=0,maskFeather=0,lightGain=1,lightBias=0,textureGain=1}={}) {
    if (!projected.includes(projection) || !vector(scale,2) || !scale.every(n=>range(Math.abs(n),1e-6,1024)) ||
        !vector(offset,2) || !offset.every(n=>range(n,-1e6,1e6)) ||
        !['nearest','linear'].includes(filter) || !addresses.includes(edgeU) || !addresses.includes(edgeV) ||
        !range(sharpness,.25,32) || !range(opacity,0,1) || !range(maskLevel,-1e9,1e9) ||
        !range(maskFeather,0,1e6) || !range(lightGain,0,16) || !range(lightBias,-16,16) ||
        !range(textureGain,0,16) || mask!=null&&!validField(mask))
      throw new RangeError('Invalid field sprite material mapping, light, opacity or mask controls');
    const options={projection,scale:scale.slice(),offset:offset.slice(),filter,edgeU,edgeV,sharpness};
    const shade=textureSampler(texture,options), palette=paletteSampler(ramp);
    const stencil=maskTexture==null ? null : textureSampler(maskTexture,options);
    const rampColor=[0,0,0];
    function sample(point,normal,frame,light,time,out){
      let strength=opacity;
      if(mask!=null&&strength)strength=I.mask(strength,maskLevel,sampleField(mask,...point,time),maskFeather);
      if(!strength)return 0;
      if(stencil)strength=I.stencil(strength,stencil(point,normal,frame));
      if(!strength)return 0;
      const texel=shade(point,normal,frame);
      if(!texel[3])return 0;
      const paint=I.paint(texel,strength,lightBias,lightGain,light,textureGain);
      const rgb=palette?I.tint(Array.from(palette(paint.tone,rampColor))):paint.rgb;
      for(let k=0;k<3;k++)out[k]=numberValue(rgb[k]);
      return paint.alpha;
    }
    return Object.freeze({format:'ink-studio/field-sprite-material',sample});
  }

  function shadeFieldSprite(surface,materials=[],{time=surface?.time ?? 0}={}) {
    if (!validSurface(surface) || !Array.isArray(materials) || materials.length>16 ||
        !Array.from(materials).every(validMaterial) || !Number.isFinite(time))
      throw new TypeError('Field sprite shading needs a traced surface, ≤16 materials and finite time');
    const {value,position,normal,illumination,coverage,bounds}=surface, {width,height}=value;
    if (width*height>262144 || !vector(bounds?.min,3) || !vector(bounds?.max,3) ||
        !bounds.min.every((n,i)=>n<bounds.max[i] && Number.isFinite(bounds.max[i]-n)) ||
        [value,position,normal,illumination,coverage].some((plane,i)=>
          plane.width!==width || plane.height!==height || plane.data.length!==width*height*[4,3,3,1,1][i]))
      throw new RangeError('Field sprite surface requires bounded, aligned trace planes');
    const {min,max}=bounds,packed=I.frame(xyz(min),xyz(max));
    const frame={min,max,span:array(packed.span),center:array(packed.center)};
    const ids=new Int16Array(width*height).fill(-1), data=materials.length ? Uint8Array.from(value.data) : value.data;
    const point=[0,0,0], direction=[0,0,0], tint=[0,0,0];
    for (let i=0;i<ids.length;i++) {
      if (!coverage.data[i]) continue;
      ids[i]=0;
      if (!materials.length) continue;
      const rgb=i*4, geometry=i*3;
      for (let c=0;c<3;c++) {
        point[c]=position.data[geometry+c];
        direction[c]=normal.data[geometry+c];
      }
      const layers=materials.map(material=>{
        const alpha=material.sample(point,direction,frame,illumination.data[i],time,tint);
        return {alpha:alpha?Number(alpha):0,rgb:alpha?tint.slice():[]};
      });
      const result=I.blend(Array.from(data.subarray(rgb,rgb+3)),layers);
      data.set(result.rgb.map(numberValue),rgb);
      ids[i]=result.id;
    }
    return {value:{...value,data},materialId:raster(width,height,ids)};
  }
  function fieldSprite(source, { bounds = source?.bounds, center, orbit = [0,.18], roll = 0, scale,
    steps = 64, epsilon = .007, safety = .75, light = [-.6,.8,.6], ambient = .24,
    bands = 6, ink = '#b7c7d1', paint, materials = [], time = 0, ...options } = {}) {
    const { width,height } = dimensions(options), area=width*height;
    if (area>262144 || !validField(source) ||
        !vector(bounds?.min,3) || !vector(bounds?.max,3) ||
        !bounds.min.every((v,i)=>v<bounds.max[i]) || !vector(orbit,2) || !Number.isFinite(roll) ||
        !range(epsilon,1e-6,1) || !range(safety,.1,1) || !integer(steps,8,128) ||
        !vector(light,3) || !range(Math.hypot(...light),1e-8,1e9) || !range(ambient,0,1) ||
        !integer(bands,1,64) || !Number.isFinite(time) || paint!==undefined&&typeof paint!=='function' ||
        !Array.isArray(materials) || materials.length>16 ||
        !Array.from(materials).every(validMaterial))
      throw new RangeError('A field sprite needs bounded geometry, a finite view and limited steps');
    const box=I.bounds(xyz(bounds.min),xyz(bounds.max),width,height),radius=numberValue(box.radius);
    const tint=parseInt(color(ink).slice(1),16), rgb=[tint>>16,tint>>8&255,tint&255];
    center??=[width/2,height/2];
    scale??=numberValue(box.scale);
    if(!vector(center,2)||!range(scale,1e-5,1e6)||!(radius>epsilon&&Number.isFinite(radius)))
      throw new RangeError('Field sprite scale and center must be finite');
    const basis=I.basis(...orbit,roll,xyz(light));
    const config={basis,center:uv(center),pivot:box.center,radius,scale,epsilon,safety,steps};
    const rgba=new Uint8Array(area*4),normal=new Float32Array(area*3),depth=new Float32Array(area);
    const position=new Float64Array(area*3),lightMap=new Float64Array(area),coverage=new Float32Array(area);
    const materialId=new Int16Array(area).fill(-1);
    const value=p=>sampleField(source,...array(p),time);
    for(let row=0,i=0;row<height;row++){
      for(let ray of I.rays(config,width,row)){
        while(ray.remaining)ray=I.advance(ray,config,value(ray.point));
        if(ray.hit){
          const [x,y,z]=array(ray.point),hit=[x,y,z];
          const probes=I.probes(ray.point,epsilon).map(value);
          const result=I.light(probes,basis.sun,ambient,bands,ray.distance,radius,rgb);
          const n=array(result.normal),illumination=result.illumination;
          const shaded=paint?paint(hit,n,illumination,time):result.rgb;
          if(!vector(shaded,3)||!shaded.every(c=>range(c,0,255)))throw new RangeError('Field sprite paint needs RGB8 channels');
          depth[i]=result.depth;
          normal.set(n,i*3);position.set([x,y,z],i*3);lightMap[i]=illumination;
          coverage[i]=1;materialId[i]=0;rgba.set(shaded,i*4);rgba[i*4+3]=255;
        }
        i++;
      }
    }
    const surface=Object.freeze({
      format:'ink-studio/field-sprite-surface',time,
      bounds:Object.freeze({min:Object.freeze(bounds.min.slice()),max:Object.freeze(bounds.max.slice())}),
      value:raster(width,height,rgba,4),position:raster(width,height,position,3),normal:raster(width,height,normal,3),
      illumination:raster(width,height,lightMap),coverage:raster(width,height,coverage)
    });
    const painted=materials.length ? shadeFieldSprite(surface,materials,{time}) :
      {value:surface.value,materialId:raster(width,height,materialId)};
    return {...painted,depth:raster(width,height,depth),position:surface.position,normal:surface.normal,
      illumination:surface.illumination,coverage:surface.coverage,surface};
  }
  return {fieldMaterial,fieldSprite,shadeFieldSprite};
}
