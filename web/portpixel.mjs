import {numberValue as num} from './numeric-values.mjs';
import {validRaster as valid} from './portpixel-values.mjs';
import {meshes} from './portpixel-mesh.mjs';
import {installFilters} from './portpixel-filter.mjs';
import {installBrushes} from './portpixel-brush.mjs';
import {installProtection} from './portpixel-protect.mjs';
import {installLayers} from './portpixel-layers.mjs';
import {installPatterns} from './portpixel-patterns.mjs';
import {installCurve} from './portpixel-curve.mjs';
import {installSchedule} from './portpixel-schedule.mjs';
import {installRows} from './portpixel-rows.mjs';
import {installScan} from './portpixel-scan.mjs';
import {installAddress} from './portpixel-address.mjs';
import {installFlow} from './portpixel-flow.mjs';
import {installWorld} from './portpixel-world.mjs';
import {installMotion} from './portpixel-motion.mjs';
import {installTime} from './portpixel-time.mjs';
import {installTiles} from './portpixel-tiles.mjs';
import {installIndexed} from './portpixel-indexed.mjs';
import {installColor} from './portpixel-color.mjs';
import {installLookup} from './portpixel-lookup.mjs';
import {installMaterials} from './portpixel-material.mjs';
import {installPalette} from './portpixel-palette.mjs';
import {installLook} from './portpixel-look.mjs';
import {installGuides} from './portpixel-guides.mjs';
import {installSelections} from './portpixel-select.mjs';
import {installCraft} from './portpixel-craft.mjs';
import {installBlocks} from './portpixel-blocks.mjs';
import {installVision} from './portpixel-vision.mjs';
import {installAttributes} from './portpixel-attributes.mjs';
import {installEmission} from './portpixel-emission.mjs';
import {installMove} from './portpixel-move.mjs';
import {installTracking} from './portpixel-track.mjs';
import {installRelight} from './portpixel-relight.mjs';
import {installRelief} from './portpixel-relief.mjs';
import {installCanvas} from './portpixel-canvas.mjs';
import {installPaint} from './portpixel-paint.mjs';
import {installPresets} from './portpixel-presets.mjs';
import {installStamps} from './portpixel-stamp.mjs';
import {point} from './geometry-values.mjs';

const finite=Number.isFinite;
const bounded=n=>finite(n)&&Math.abs(n)<=1e9;
const fraction=n=>finite(n)&&n>=0&&n<=1;
const tuple=(a,n,test=bounded)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(test);
const edges=['clamp','transparent','wrap','mirror'];
const raster=(width,height,channels,data)=>({width,height,channels,data});
function size(width,height){
  if(![width,height].every(n=>Number.isSafeInteger(n)&&n>=1&&n<=8192)||width*height>4e6)
    throw new RangeError('Warp dimensions exceed the four-million-pixel budget');
  return {width,height};
}
function output(source,{width=source.width,height=source.height}={}){return size(width,height);}

export function install(studio){
  installGuides(studio);
  installSelections(studio);
  installCraft(studio);
  const relief=installRelief(studio);
  installAttributes(studio,relief);
  installEmission(studio);
  installMove(studio,relief);
  installTracking(studio);
  installRelight(studio,relief);
  installBlocks(studio,relief);
  installVision(studio,relief);
  installCanvas(studio);
  installPaint(studio);
  installBrushes(studio);
  installProtection(studio);
  installLayers(studio);
  installPatterns(studio);
  installPresets(studio);
  installStamps(studio);
  installLookup(studio);
  installMaterials(studio);
  installPalette(studio,installLook(studio));
  installColor(studio);
  installFilters(studio);
  const indexed=installIndexed(studio);
  installTiles(studio,indexed);
  installSchedule(studio,indexed);
  const warp=installWarp(studio);
  installFlow(studio,warp);
  installWorld(studio,warp);
  installMotion(studio,warp);
  installTime(studio,warp);
  installAddress(studio,warp);
  installCurve(studio,warp);
  installScan(studio,warp);
  installRows(studio);
}

export function installWarp({ink,provide,load}){
  const I=ink('portpixel_core');
  const rgba=source=>load('KIT.procedural.raster.rgba')(source);
  function view(source){
    if(!valid(source))throw new TypeError('Warp needs a typed raster');
    const {width,height,data}=source;
    size(width,height);
    return raster(width,height,source.channels??data.length/(width*height),data);
  }
  function fieldFrom(width,height,channels,formula){
    size(width,height);
    const data=new Float32Array(width*height*channels);
    for(let y=0,p=0;y<height;y++)for(let x=0;x<width;x++,p++){
      const {x:u,y:v,z:a}=formula(I.center(x,width),I.center(y,height),x,y,p);
      if(!bounded(u)||!bounded(v)||(channels===3&&!bounded(a)))
        throw new RangeError('UV field produced a nonfinite or out-of-range coordinate');
      data[p*channels]=u;
      data[p*channels+1]=v;
      if(channels===3)data[p*channels+2]=a;
    }
    return raster(width,height,channels,data);
  }
  function batches(width,height,outputChannels,projection,input,channels=0){
    size(width,height);
    const data=new Float32Array(width*height*outputChannels);
    const q={a:point([0,0,0]),b:point([0,0,0]),w:width,h:height,clockwise:false,strip:false,...projection};
    const step=Math.max(1,Math.floor(4096/width)),halo=q.kind==='refract'?1:0;
    for(let start=0;start<height;start+=step){
      const count=Math.min(step,height-start);
      const lo=Math.max(0,start-halo)*width*channels,hi=(start+count+halo)*width*channels;
      const values=input?Array.from(input.subarray?input.subarray(lo,hi):input.slice(lo,hi)):[];
      const batch=I.coordinates(q,{width,height,start,count,channels},values);
      if(batch.length===1)throw new RangeError('Refraction height gradients are out of range');
      if(!batch.length)throw new RangeError('UV field produced a nonfinite or out-of-range coordinate');
      data.set(batch,start*width*outputChannels);
    }
    return raster(width,height,outputChannels,data);
  }
  function field({width,height,matrix=[[1,0,0],[0,1,0]]}={}){
    if(!tuple(matrix,2,row=>tuple(row,3)))throw new TypeError('UV transform needs a finite 2 by 3 matrix');
    const [a,b]=matrix.map(point);
    return batches(width,height,2,{kind:'field',a,b});
  }

  // Preserve the caller's output storage, including rounding at every tap
  // when createSampler is used with a Float32Array or byte array.
  function visit(width,height,filter,s,t){
    const linear=filter==='linear';
    return (u,v,add)=>{
      const q=I.taps(u,v,width,height,s,t,linear);
      const w=I.weights(num(q.u),num(q.v));
      for(const key of ['a','b','c','d']){
        const i=num(q[key]),weight=num(w[key]);
        if(!(i<0)&&weight)add(i,weight);
      }
    };
  }
  function createSampler(source,{filter='linear',edge='clamp',edgeU=edge,edgeV=edge}={}){
    view(source);
    if(!['nearest','linear'].includes(filter))throw new TypeError('Warp sampling needs nearest or linear filtering');
    const {width,height,data}=rgba(source);
    const s=edges.indexOf(edgeU),t=edges.indexOf(edgeV);
    if(s<0||t<0)throw new RangeError('Warp edges need transparent, clamp, wrap or mirror addressing');
    const each=visit(width,height,filter,s,t);
    return (u,v,out)=>{
      out.fill(0);
      each(+u,+v,(p,w)=>{
        const i=p*4;
        const col=I.add(+out[0],+out[1],+out[2],+out[3],+data[i],+data[i+1],+data[i+2],+data[i+3],w);
        out[0]=num(col.red);out[1]=num(col.green);out[2]=num(col.blue);out[3]=num(col.alpha);
      });
    };
  }
  function paint(pixels,p,out,a=1){
    const c=I.paint(...out,a);
    pixels[p]=c.red;pixels[p+1]=c.green;pixels[p+2]=c.blue;pixels[p+3]=c.alpha;
  }
  function sample(source,uv,settings={}){
    const {width,height,data,channels}=view(uv);
    if(channels!==2&&channels!==3)throw new TypeError('UV field needs U,V and optional coverage channels');
    const at=createSampler(source,settings),pixels=new Uint8Array(width*height*4),out=new Float64Array(4);
    for(let i=0,p=0;i<data.length;i+=channels,p+=4){
      const u=data[i],v=data[i+1],a=channels===3?data[i+2]:1;
      if(!bounded(u)||!bounded(v)||!fraction(a))throw new RangeError('Invalid UV field sample');
      if(!a)continue;
      at(u,v,out);
      paint(pixels,p,out,a);
    }
    return raster(width,height,4,pixels);
  }
  function composeFields(fields,{width=fields?.[0]?.width,height=fields?.[0]?.height,...options}={}){
    size(width,height);
    if(!Array.isArray(fields)||!fields.length||fields.length>16||width*height*fields.length>16e6)
      throw new RangeError('Texture map composition needs 1 to 16 fields within its work budget');
    const {filter='nearest',edge='clamp',edgeU=edge,edgeV=edge}={edge:'transparent',...options};
    const s=edges.indexOf(edgeU),t=edges.indexOf(edgeV);
    if(!['nearest','linear'].includes(filter)||s<0||t<0)
      throw new RangeError('Texture addressing needs a valid filter and edge policies');
    const steps=Array.from(fields,item=>{
      const {width,height,channels,data}=view(item);
      if(channels!==2&&channels!==3)throw new RangeError('Texture map needs 2 or 3 UV channels');
      for(let i=0;i<data.length;i+=channels)
        if(!bounded(data[i])||!bounded(data[i+1])||(channels===3&&!fraction(data[i+2])))
          throw new RangeError('Invalid composed UV field coordinate or coverage');
      const each=visit(width,height,filter,s,t);
      return p=>{
        let sum={x:0,y:0,z:0};
        each(p.x,p.y,(index,w)=>{
          const i=index*channels;
          sum=I.gather(sum,data[i],data[i+1],channels===3?data[i+2]:1,w);
        });
        return I.resolve(sum,p.z);
      };
    });
    return fieldFrom(width,height,3,(x,y)=>{
      let p={x,y,z:1};
      for(const step of steps){if(!p.z)break;p=step(p);}
      return p;
    });
  }
  const mapped=(source,field,settings)=>({value:sample(source,field,settings),field});
  function displace(source,map,{units='pixels',center=0,scale=[1,0],amount=1,continuousEdges=false,...settings}={}){
    view(source);
    const {width,height,channels,data}=view(map),offset=Array.isArray(center)?center:[center,center];
    if(![1,2].includes(channels)||!['pixels','normalized'].includes(units)||!tuple(offset,2)||
       !tuple(scale,2)||!bounded(amount)||typeof continuousEdges!=='boolean')
      throw new RangeError('Displacement needs one or two numeric channels and a finite centre and scale');
    const sx=I.scale(amount,scale[0],units==='pixels'?source.width:1);
    const sy=I.scale(amount,scale[1],units==='pixels'?source.height:1);
    const edge=settings.edge??'clamp';
    if(continuousEdges&&(!edges.slice(0,3).includes(edge)||settings.edgeU||settings.edgeV))
      throw new RangeError('Continuous UV edges need one empty, clamp, or wrap policy');
    const mode=continuousEdges?edges.indexOf(edge):-1;
    const uv=batches(width,height,continuousEdges?3:2,{kind:'displace',
      a:point([...offset,mode]),b:point([sx,sy,0])},data,channels);
    return mapped(source,uv,continuousEdges?{...settings,edge:'clamp'}:settings);
  }
  function refract(source,map,{channel=0,heightScale=1/255,index=1.33,depth=8,...settings}={}){
    view(source);
    const {width,height}=view(map);
    if(!bounded(heightScale)||!finite(index)||index<1||index>4||!finite(depth)||depth<0||depth>4096)
      throw new RangeError('Invalid refraction height scale, index or depth');
    const a=load('KIT.procedural.raster.channel')(map,{channel}).data;
    const uv=batches(width,height,2,{kind:'refract',w:source.width,h:source.height,
      a:point([heightScale,index,depth])},a,1);
    return mapped(source,uv,settings);
  }
  function polar(source,{mode='fromPolar',center=[.5,.5],radii=[0,.5],angle=0,clockwise=true,...settings}={}){
    view(source);
    const {width,height}=output(source,settings),strip=mode==='fromPolar';
    if(!['fromPolar','toPolar'].includes(mode)||!tuple(center,2)||!tuple(radii,2,n=>finite(n)&&n>=0&&n<=16)||
       radii[0]>=radii[1]||!bounded(angle)||typeof clockwise!=='boolean')throw new RangeError('Invalid polar mapping coordinates');
    const dim=strip?{width,height}:source;
    const uv=batches(width,height,3,{kind:'polar',w:dim.width,h:dim.height,
      a:point([...center,angle]),b:point([...radii,0]),clockwise,strip});
    return mapped(source,uv,strip?{...settings,edgeU:settings.edgeU??'wrap'}:settings);
  }
  function flowSampler(motion,{confidence,minConfidence=.15,scale=1}={}){
    const {width,height,channels,data}=view(motion);
    if(channels!==2||!fraction(minConfidence)||!bounded(scale)||Math.abs(scale)>1024||
       !data.every(n=>bounded(n)&&Math.abs(n)<=16384))
      throw new RangeError('Flow sampling needs bounded XY displacements, confidence threshold, and scale');
    let mask;
    if(confidence!=null){
      mask=view(confidence);
      if(mask.channels!==1||mask.width!==width||mask.height!==height||!mask.data.every(fraction))
        throw new RangeError('Flow confidence needs an aligned single-channel raster in 0–1');
    }
    return (x,y,out=[0,0])=>{
      if(!bounded(x)||!bounded(y))throw new RangeError('Flow coordinates must be finite and bounded');
      if(x<0||x>=width||y<0||y>=height){out[0]=0;out[1]=0;return out;}
      const {a,b,c,d,u,v}=I.footprint(x,y,width,height,0,0,true);
      const read=(arr,s,k)=>I.bilinear(arr[a*s+k],arr[b*s+k],arr[c*s+k],arr[d*s+k],u,v);
      const q=I.offset(read(data,2,0),read(data,2,1),scale,mask?read(mask.data,1,0):1,minConfidence);
      out[0]=q.x;out[1]=q.y;return out;
    };
  }
  function flow(source,motion,settings={}){
    const {width,height}=view(source),read=flowSampler(motion,settings);
    if(motion.width!==width||motion.height!==height)throw new RangeError('Flow warping needs matching image and displacement dimensions');
    const uv=fieldFrom(width,height,2,(u,v,x,y)=>I.advect(x+.5,y+.5,...read(x+.5,y+.5),width,height));
    return mapped(source,uv,settings);
  }
  function flowPoints(points,motion,settings){
    if(!Array.isArray(points)||points.length>100000||!Array.from(points).every(p=>tuple(p,2)))
      throw new RangeError('Flow advection needs up to 100,000 bounded XY points');
    const read=flowSampler(motion,settings);
    return points.map(([x,y])=>{
      const q=I.advect(x,y,...read(x,y),1,1);
      return [q.x,q.y];
    });
  }
  const {mesh,grid,morph}=meshes({ink,load},{view,output,tuple,bounded,raster,rgba,field,sample,createSampler,paint});
  const prefix='KIT.procedural.rasterWarp.';
  const register=(name,fn)=>provide(prefix+name,fn);
  for(const [name,fn] of Object.entries({field,sample,createSampler,composeFields,polar,displace,refract,flowSampler,flow,flowPoints,mesh,grid,morph}))
    register(name,fn);
  const runs={
    mesh:({source,control,options})=>mesh(source,control,options),
    grid:({source,control,options})=>grid(source,control,options),
    morph:({a,b,control,amount,options})=>({value:morph(a,b,control,amount,options)}),
    field:input=>({value:field(input)}),
    sample:({source,field,options})=>({value:sample(source,field,options)}),
    compose:({fields,options})=>({value:composeFields(fields,options)}),
    polar:({source,options})=>polar(source,options),
    displace:({source,map,options})=>displace(source,map,options),
    refract:({source,map,options})=>refract(source,map,options),
    flow:({source,motion,confidence,options})=>flow(source,motion,{...options,confidence:confidence??options.confidence}),
    flowPoints:({points,motion,confidence,options})=>({value:flowPoints(points,motion,{...options,confidence:confidence??options.confidence})})
  };
  for(const [name,fn] of Object.entries(runs))register('operations.warp%2E'+name+'.run',fn);
  return {view,size,tuple,bounded,sample,center:I.center,raster,sampler:createSampler,paint};
}
