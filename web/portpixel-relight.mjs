import {view} from './portpixel-rows.mjs';
export function installRelight({ink,provide,load,original},{image,channel}){
  const I=ink('portpixel_relight'),K=ink('portpixel_raised');
  const range=K.range,int=(v,a,b)=>Number.isSafeInteger(v)&&range(v,a,b);
  const maxPixels=1048576;
  const raster=(width,height,channels,data)=>({width,height,channels,data});
  function grid(source, width, height, allowed, label) {
    const data=view(source).data, channels=data.length/(source.width*source.height);
    if (source.width!==width || source.height!==height || !allowed.includes(channels))
      throw new RangeError('Raster relight '+label+' needs matching dimensions and '+allowed.join(' or ')+' channels');
    return {data,channels};
  }

  function relight(emission,{normals,height:heightMap,mask,radius=32,emitterHeight=8,strength=1,heightScale=1,
    normalEncoding='signed',emissionEncoding=emission?.colorSpace==='srgb-linear' ? 'linear' : 'srgb',
    emissionScale=emission?.colorSpace==='srgb-linear' ? 1 : 255,maskScale=255,sampleStep=1}={}) {
    const {width,height,data}=view(emission), area=width*height;
    if (area>maxPixels || !range(radius,1,256) || !range(emitterHeight,-4096,4096) ||
        !range(strength,0,1024) || !range(heightScale,-4096,4096) ||
        !range(emissionScale,1/65536,65536) || !range(maskScale,1/65536,65536) ||
        !int(sampleStep,1,32) || !['signed','rgb8'].includes(normalEncoding) ||
        !['srgb','linear'].includes(emissionEncoding))
      throw new RangeError('Invalid raster relight grid, reach, strength, encoding, scale or sample step');
    const g={w:width,h:height};
    const map=normals==null?null:grid(normals,width,height,[3,4],'normals');
    const z=heightMap==null?[]:I.heights(Array.from(grid(heightMap,width,height,[1],'height').data),heightScale);
    if(heightMap!=null&&!z.length)throw new RangeError('Raster relight height exceeds its art-pixel range');
    if(mask!=null&&(mask.width!==width||mask.height!==height))throw new RangeError('Raster relight mask needs matching dimensions');
    const receiver=I.receiver(g,z,{normals:Array.from(map?.data??[]),channels:map?.channels??0,rgb:normalEncoding==='rgb8',
      mask:mask==null?[]:Array.from(channel(mask)),scale:maskScale});
    if(receiver.invalid)throw new RangeError('Raster relight normal magnitude must be finite');
    const style={radius,height:emitterHeight,strength,scale:emissionScale,step:sampleStep,channels:data.length/area,linear:emissionEncoding==='linear'};
    const light=I.relight(g,Array.from(data),style,receiver);
    if(light.error===1)throw new RangeError('Raster relight linear emission exceeds 4096 after scaling');
    if(light.error===2)throw new RangeError('Raster relight exceeds its light visit budget. Reduce radius or increase sampleStep.');
    const value=new Uint8Array(area*4),intensity=new Float64Array(area);
    for(let p=0;p<area;p+=4096){
      const chunk=I.display(light.data.slice(3*p,3*(p+4096)));
      value.set(chunk.rgba,p*4);intensity.set(chunk.intensity,p);
    }
    return {value:{...raster(width,height,4,value),colorSpace:'srgb'},
      irradiance:{...raster(width,height,3,Float64Array.from(light.data)),colorSpace:'srgb-linear'},
      intensity:raster(width,height,1,intensity)};
  }
  function compositeVideo(source,{time=0,...options}={}){
    const value=image(source),{width:w,height:h,data:rgba}=value;
    const signal=load('KIT.cameraAtlas.video.prepare')(options);
    const out=load('KIT.cameraAtlas.video.filter')({w,h,rgba},signal,time);
    return {...value,data:out.rgba};
  }
  const prefix='KIT.procedural.pixelEffects.';
  provide(prefix+'compositeVideo',compositeVideo);
  provide(prefix+'operations.fx%2EcompositeVideo.run',({source,options},{time})=>({value:compositeVideo(source,{time,...options})}));
  provide(prefix+'relight',relight);
  provide(prefix+'operations.fx%2Erelight.run',({emission,normals,height,mask,options})=>{
    const typed=height?.format===original('KIT.procedural.graphImages.format');
    if(typed&&options.heightScale!==undefined&&options.heightScale!==1)
      throw new TypeError('Typed relief is already in art pixels. Use image.toHeight to change its scale');
    return relight(emission,{...options,normals,height:typed?height.raster:height,mask});
  });
}
