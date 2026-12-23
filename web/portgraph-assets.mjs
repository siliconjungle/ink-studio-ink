import {all,integer,list} from './portgraph-abi.mjs';
import {layeredAssets} from './portgraph-frames.mjs';

const finite=Number.isFinite;
const range=(v,min,max)=>finite(v)&&v>=min&&v<=max;
const vector=(v,n)=>Array.isArray(v)&&v.length===n&&all(v,finite);
const axis=(v,n)=>Array.isArray(v)&&v.length===n&&v.every(finite);
function dimensions(width,height){
  if(!integer(width,1,8192)||!integer(height,1,8192)||width*height>4e6)
    throw new RangeError('Generator dimensions exceed the four-million-pixel budget');
}
function clock(time,seed){
  if(!range(time,-1e9,1e9)||!Number.isSafeInteger(seed))throw new RangeError('Generators need a bounded time and an integer seed');
}
function validRaster(source){
  const {width,height,data,channels}=source??{};
  if(!integer(width,1,Number.MAX_SAFE_INTEGER)||!integer(height,1,Number.MAX_SAFE_INTEGER)||
    !Number.isSafeInteger(width*height)||!list(data))return false;
  const count=channels??data.length/(width*height);
  return integer(count,1,4)&&data.length===width*height*count&&
    (data instanceof Uint8Array||data instanceof Uint8ClampedArray||all(data,finite));
}
const slice=(data,a,b)=>ArrayBuffer.isView(data)?data.subarray(a,b):data.slice(a,b);
function factories(K){
  function material({height=0,wetness=0,ink=0,palette='stone',spacing=.005,normalStrength=1}={}){
    if(!finite(spacing)||spacing<=0||!finite(normalStrength)||normalStrength<0)
      throw new RangeError('Material spacing must be positive and normal strength nonnegative');
    for(const [name,value] of Object.entries({height,wetness,ink,palette}))
      if(typeof value!=='function'&&(name==='palette'?typeof value!=='string':!finite(value)))
        throw new TypeError('Invalid material output '+name);
    function sample(x,y,time=0,context={}){
      if(![x,y,time].every(finite))throw new RangeError('Material coordinates and time must be finite');
      const read=(v,u=x,w=y)=>typeof v==='function'?v(u,w,time,context):v;
      const h=K.probes(x,y,spacing).map(([u,v])=>read(height,u,v));
      const wet=read(wetness),mask=read(ink),role=read(palette);
      if(![h[0],wet,mask].every(finite)||typeof role!=='string')throw new TypeError('Invalid material sample');
      const result=K.material(h.map(Number),spacing,normalStrength,wet,mask);
      if(!result.ok)throw new TypeError('Invalid material sample');
      return {height:h[0],normal:result.normal,wetness:result.wetness,ink:result.ink,palette:role};
    }
    const keys=['height','normal','wetness','ink','palette'];
    return Object.freeze({sample,...Object.fromEntries(keys.map(k=>[k,(...args)=>sample(...args)[k]]))});
  }
  function tiles({bounds,cell=[1,1],seed=0,mask=()=>1,vector=()=>[0,0],scale=1,jitter=.25,limit=65536,time=0}={}){
    const {min,max}=bounds??{};
    if(!axis(min,2)||!axis(max,2)||min.some((n,i)=>n>=max[i])||!axis(cell,2)||cell.some(n=>n<=0)||
      !Number.isSafeInteger(seed)||typeof mask!=='function'||typeof vector!=='function'||!finite(time)||
      !range(jitter,0,1)||!(typeof scale==='function'||finite(scale)&&scale>0))
      throw new RangeError('Invalid mask- and vector-driven tile settings');
    const grid=K.bounds(min,max,cell);
    if(grid.count>limit||!integer(limit,1,250000))throw new RangeError('Material tile work budget exceeded');
    const out=[];
    for(let first=0;first<grid.count;first+=1024){
      for(const {x,y} of K.cells(grid.x,grid.y,grid.width,first,Math.min(1024,grid.count-first))){
        const id=x+'/'+y;
        const {u,v,roll}=K.candidate(K.seed(id,seed>>>0),x,y,cell[0],cell[1],jitter);
        if(!K.inside(u,v,min[0],min[1],max[0],max[1]))continue;
        const gate=mask(u,v,time);
        if(!finite(gate))throw new TypeError('Tile masks must return finite weights');
        if(!K.accepted(roll,gate))continue;
        const flow=vector(u,v,time),size=typeof scale==='function'?scale(u,v,time,gate):scale;
        if(!axis(flow,2)||!finite(size)||size<=0)throw new TypeError('Tile flow and size must be finite');
        out.push({id,...K.tile(u,v,flow[0],flow[1],gate,size)});
      }
    }
    return out;
  }
  return {material,tiles};
}
function generators(K){
  function pattern({kind='checker',size=8,axes='xy',fill=.5,angle=0,offset=[0,0],velocity=[0,0]}={}){
    const cell=typeof size==='number'?[size,size]:size;
    if(!K.patternKind(String(kind))||!['xy','xz','yz'].includes(axes)||!vector(cell,2)||cell.some(v=>!range(v,1e-7,1e7))||
       !range(fill,0,1)||!finite(angle)||!vector(offset,2)||!vector(velocity,2))
      throw new RangeError('Invalid procedural pattern, dimensions or motion');
    const rotation=K.rotation(angle),evaluate=K['pattern_'+kind];
    return (x,y,z,time=0)=>{
      const local=K.local(Number(x),Number(y),Number(z),Number(time),axes,rotation,cell,offset,velocity);
      return kind==='checker'?evaluate(local.x,local.y):evaluate(local.x,local.y,fill);
    };
  }
  function sample(source,{origin=[0,0,0],u=[1,0,0],v=[0,1,0],time=0,width=128,height=96}={}){
    dimensions(width,height);
    if(!(typeof source==='function'||typeof source?.sample==='function')||![origin,u,v].every(p=>vector(p,3)))
      throw new TypeError('Field sampling needs a scalar field and finite plane vectors');
    clock(time,0);
    const data=new Float64Array(width*height);
    for(let y=0,i=0;y<height;y++)for(let x=0;x<width;x++){
      const p=K.planePoint(x,y,width,height,origin,u,v);
      const raw=typeof source==='function'?source(...p,time):source.sample(...p,time);
      const value=typeof raw==='number'?raw:raw?.value;
      if(!finite(value))throw new TypeError('Expected a finite scalar field sample');
      data[i++]=value;
    }
    return {width,height,data,channels:1};
  }
  function repeat(source,{width=source?.width,height=source?.height,offset=[0,0],scale=[1,1]}={}){
    dimensions(width,height);
    if(!validRaster(source)||!vector(offset,2)||!vector(scale,2)||scale.some(n=>!range(n,.0001,1e4)))
      throw new TypeError('Repeating pixels needs a raster, finite pixel offset and positive scale');
    const channels=source.channels??K.channels(source.data.length,source.width,source.height);
    const array=Array.isArray(source.data),data=array?new Array(width*height*channels):new source.data.constructor(width*height*channels);
    const xs=K.repeatAxis(width,source.width,offset[0],scale[0]),ys=K.repeatAxis(height,source.height,offset[1],scale[1]);
    const stride=source.width*channels;
    let at=0;
    for(const y of ys){
      const row=K.repeatRow(slice(source.data,y*stride,(y+1)*stride),xs,channels);
      if(array)for(const v of row)data[at++]=v;
      else{data.set(row,at);at+=row.length;}
    }
    return {width,height,data,channels};
  }
  function tileImage(layout,images){
    const {status,width:columns,height:rows,tiles}=layout??{};
    if(status!=='ok'||!integer(columns,1,65536)||!integer(rows,1,65536)||!Array.isArray(tiles)||
      tiles.length!==columns*rows||!images||typeof images!=='object')
      throw new TypeError('Tile rendering needs a successful socket layout and named images');
    const art=new Map();
    for(const name of new Set(tiles)){
      if(name===null)continue;
      if(typeof name!=='string'||!Object.hasOwn(images,name)||!validRaster(images[name]))throw new TypeError('Missing tile raster '+name);
      art.set(name,images[name]);
    }
    const first=art.values().next().value??Object.values(images)[0];
    if(!validRaster(first))throw new TypeError('Tile rendering needs a raster to establish cell size');
    const {width:w,height:h}=first,{width,height}=K.dimensions(w,h,columns,rows);
    dimensions(width,height);
    if([...art.values()].some(v=>v.width!==w||v.height!==h))throw new RangeError('All tiles in a layout need the same pixel dimensions');
    for(const [name,source] of art){
      if(source.pivot!==undefined&&!vector(source.pivot,2))throw new TypeError('Raster pivot needs two finite coordinates');
      const n=source.channels??K.channels(source.data.length,w,h),rgba=new Uint8Array(w*h*4);
      for(let y=0;y<h;y++)rgba.set(K.tileRow(slice(source.data,y*w*n,(y+1)*w*n),n),y*w*4);
      art.set(name,rgba);
    }
    const data=new Uint8Array(width*height*4);
    for(let start=0;start<tiles.length;start+=8192){
      const offsets=K.tileOffsets(start,Math.min(8192,tiles.length-start),columns,w,h);
      for(let i=0;i<offsets.length;i++){
        const src=art.get(tiles[start+i]);
        if(src)for(let y=0;y<h;y++)data.set(src.subarray(y*w*4,(y+1)*w*4),offsets[i]+y*width*4);
      }
    }
    return {width,height,data,channels:4};
  }
  function path(points,{mode='spline',closed=false,steps=8,samples}={}){
    const n=points?.length,axes=points?.[0]?.length;
    if(!Array.isArray(points)||!integer(n,closed?3:2,4096)||![2,3].includes(axes)||!all(points,p=>vector(p,axes))||
      !['linear','spline'].includes(mode)||typeof closed!=='boolean'||!integer(steps,1,128)||n*steps>100000||
      samples!==undefined&&!integer(samples,closed?3:2,16384))
      throw new RangeError('Path needs a bounded list of consistently planar or spatial points');
    const curve=K.curve(points.map(([x,y,z=0])=>({x,y,z})),steps,closed,mode==='spline');
    if(!finite(curve.distance)||!curve.distance)throw new RangeError('Path must have finite nonzero length');
    if(samples!==undefined&&samples*curve.points.length>12e6)throw new RangeError('Path resampling exceeds its work budget');
    const rows=samples===undefined?curve.points:K.resample(curve,samples,closed);
    if(closed&&samples===undefined)rows.pop();
    const result=rows.map(({x,y,z})=>axes===2?[x,y]:[x,y,z]);
    return {value:{points:result,closed},points:result,length:curve.distance};
  }
  return {pattern,sample,repeat,tileImage,path};
}

function broadcast(K){
  function smpteColorBars({pattern='eg1',levels='full',blueOnly=false,width=128,height=K.barHeight(Number(width),pattern==='rp219')}={}){
    dimensions(width,height);
    if(!['eg1','rp219'].includes(pattern)||!['full','limited'].includes(levels)||typeof blueOnly!=='boolean')
      throw new RangeError('Invalid SMPTE color bar pattern, levels or blue-only setting');
    const data=new Uint8Array(width*height*4);
    let y=0;
    for(const [band,end] of K[pattern](height).entries()){
      if(y===end)continue;
      const row=K.barRow(width,band,pattern==='rp219',levels==='limited',blueOnly);
      for(;y<end;y++)data.set(row,y*row.length);
    }
    return {width,height,data,channels:4};
  }
  function tvStatic({preset='snow',...settings}={}){
    if(typeof preset!=='string'||!K.hasPreset(preset))throw new RangeError('Unknown TV static preset');
    const d=K['preset_'+preset.replaceAll('-','_')]();
    const {width=128,height=96,time=0,seed=0,opacity=1,density=1,rate=d.rate,grain=d.grain,contrast=d.contrast,
      chroma=d.chroma,rowNoise=d.rowNoise,scanlines=d.scanlines,band={}}=settings;
    dimensions(width,height);
    clock(time,seed);
    if(!band||typeof band!=='object'||Array.isArray(band))throw new TypeError('TV static band needs a record');
    const {height:bh=.18,speed=0,strength=0}={height:d.height,speed:d.speed,strength:d.strength,...band};
    if(rate!==0&&!range(rate,.01,240)||!range(contrast,0,2)||![opacity,density,chroma,rowNoise,scanlines,strength].every(x=>range(x,0,1))||
      !range(bh,.001,1)||!range(speed,-10,10)||!Array.isArray(grain)||grain.length!==2||!integer(grain[0],1,128)||!integer(grain[1],1,128))
      throw new RangeError('Invalid TV static grain, clock or appearance');
    const data=new Uint8Array(width*height*4),frame=K.staticFrame(time,rate),key='tv-static:'+seed+':'+frame;
    const plan={width,height,seed:K.seed(key+':grain',2166136261),lines:K.seed(key+':lines',2166136261),
      gx:grain[0],gy:grain[1],center:K.staticCenter(frame,rate,speed),bh,strength,scan:scanlines,amplitude:rowNoise,
      chroma,density,alpha:K.alpha(255,opacity),contrast};
    if(plan.alpha&&density)for(let y=0;y<height;y++)data.set(K.staticRow(plan,y),y*width*4);
    return {width,height,data,channels:4};
  }
  return {smpteColorBars,tvStatic};
}
export function installAssets({ink,provide,original,load=original}){
  const K=Object.fromEntries(Object.entries(ink('portgraph_assets')).filter(([name])=>name.startsWith('graph_'))
    .map(([name,fn])=>[name.slice(6),fn]));
  const bind=(name,fn,partial=false)=>provide('KIT.procedural.graph.'+name,fn,{partial});
  const {material,tiles}=factories(K);
  bind('material',material);
  bind('tiles',tiles);
  bind('operations.tiles.run',({settings},{time,seed})=>({value:tiles({seed,time,...settings})}));
  const G={...generators(K),...broadcast(K)};
  const proc=(name,fn)=>bind('operations.proc%2E'+name+'.run',fn);
  proc('pattern',({options})=>({value:G.pattern(options)}));
  proc('sample',({source,options},{time})=>({value:G.sample(source,{time,...options})}));
  proc('repeat',({source,options})=>({value:G.repeat(source,options)}));
  proc('tileImage',({layout,images})=>({value:G.tileImage(layout,images)}));
  proc('path',({points,options})=>G.path(points,options));
  proc('smpteColorBars',({options})=>({value:G.smpteColorBars(options)}));
  proc('tvStatic',({options},{time,seed})=>({value:G.tvStatic({time,seed,...options})}));
  layeredAssets(K,bind,load,validRaster,G.tvStatic);
}
