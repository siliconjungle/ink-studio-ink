import {list,record,all,integer,label} from './portgraph-abi.mjs';

const finite=Number.isFinite,bytes=v=>v instanceof Uint8Array||v instanceof Uint8ClampedArray;
const numeric=x=>typeof x==='number'?x:NaN;
const tuple=(v,n)=>Array.isArray(v)&&v.length===n&&all(v,finite);
const ratio=v=>record(v)&&Number.isSafeInteger(v.numerator)&&Number.isSafeInteger(v.denominator)&&v.denominator>0&&
  Object.keys(v).every(k=>k==='numerator'||k==='denominator');
const version=(v,kind)=>v?.format==='ink-studio/'+kind&&v.version===1;

// The buffer ABI admits only numbers. Check the host element type before
// passing each chunk, including sparse slots and BigInt typed arrays.
export function contracts(K,load,identifier){
  function buffer(values,rule='finite',limit=0){
    if(!list(values))return false;
    for(let i=0;i<values.length;i+=16384){
      const part=Array.isArray(values)?values.slice(i,i+16384):values.subarray(i,i+16384);
      if(!all(part,x=>typeof x==='number')||!K.bufferOK(part,rule,limit))return false;
    }
    return true;
  }
  const dimensions=v=>K.dimensionsOK(numeric(v?.width),numeric(v?.height));
  function raster(v,kind){
    if(!dimensions(v)||!list(v.data))return false;
    const c=K.rasterSize(v.width,v.height,v.data.length,v.channels==null?0:v.channels===0?NaN:numeric(v.channels));
    if(!c)return false;
    const byte=bytes(v.data);
    if(kind==='linear')return !byte&&v.colorSpace!=='srgb'&&c>=3&&buffer(v.data,c===4?'alpha':'finite');
    if(kind==='scalar'&&(c!==1||v.colorSpace!==undefined&&v.colorSpace!=='none'))return false;
    if(kind==='display'&&v.colorSpace==='srgb-linear')return false;
    return byte||buffer(v.data,kind==='display'?'display':'finite');
  }
  function path(v){
    const points=Array.isArray(v)?v:v?.points,n=points?.[0]?.length;
    return Array.isArray(points)&&points.length>=2&&(n===2||n===3)&&all(points,p=>tuple(p,n))&&
      (v.closed===undefined||typeof v.closed==='boolean');
  }
  function mesh(v){
    if(!record(v))return false;
    const {points,faces}=v;
    if(Array.isArray(points)&&Array.isArray(faces))return points.length>0&&all(points,p=>tuple(p,3))&&
      all(faces,f=>list(f)&&f.length>=3&&buffer(f,'index',points.length));
    const pos=v.pos??v.positions??points,tri=v.tri??v.indices??v.triangles;
    if(!list(pos)||!list(tri))return false;
    const count=K.meshCount(pos.length,tri.length);
    return count>0&&buffer(pos)&&buffer(tri,'index',count);
  }
  function atlas(v){
    if(!record(v))return false;
    if(v[Symbol.for('ink-studio.sprite-atlas')]===true&&typeof v.select==='function'&&typeof v.snapshot==='function')return true;
    const {metadata:m,images}=v;
    if(!dimensions(m)||!record(images)||!list(images.color))return false;
    const frames=m.frames===undefined&&m.scenery!==undefined?[{rect:{x:0,y:0,width:m.width,height:m.height}}]:m.frames;
    return Array.isArray(frames)&&frames.length>0&&Object.values(images).every(data=>list(data)&&
      data.length===m.width*m.height*4&&(bytes(data)||buffer(data,'byte')))&&all(frames,frame=>{
        const r=frame?.rect;
        return dimensions(r)&&K.atlasRect(numeric(r.x),numeric(r.y),r.width,r.height,m.width,m.height);
      });
  }
  function palette(v){
    const colors=list(v)?v:v?.palette;
    return list(colors)&&K.bound(colors.length,256)&&all(colors,c=>typeof c==='string'&&/^#[\da-f]{6}$/i.test(c)||
      integer(c,0,0xffffff)||tuple(c,3)&&all(c,K.check_unit));
  }
  function gridField(v){
    const {shape,components,origin,spacing,data,unit,frame}=v??{};
    return version(v,'grid-field')&&Array.isArray(shape)&&K.bound(shape.length,3)&&all(shape,finite)&&
      list(data)&&K.gridSize(shape,numeric(components),data.length)&&tuple(origin,shape.length)&&
      tuple(spacing,shape.length)&&spacing.every(n=>n>0)&&buffer(data)&&label(unit)&&label(frame);
  }
  function trace(v){
    const {sampleRate,startSample,frames,channels}=v??{};
    return version(v,'sample-trace')&&record(channels)&&
      K.traceOK(numeric(sampleRate),numeric(startSample),numeric(frames),Object.keys(channels).length)&&
      Object.entries(channels).every(([id,row])=>identifier(id,true)&&label(row?.unit)&&
        row.samples?.length===frames&&buffer(row.samples));
  }
  function pointBuffer(v){
    if(!version(v,'point-buffer'))return false;
    const {positions,velocities,velocityValid,ids,count}=v,size=K.pointSize(numeric(count));
    return size>=0&&positions?.length===size&&buffer(positions)&&label(v.frame)&&label(v.unit)&&
      (ids===undefined||Array.isArray(ids)&&ids.length===count&&all(ids,id=>label(id)||Number.isSafeInteger(id))&&
        new Set(ids).size===count)&&(velocities===undefined?velocityValid===undefined:
        velocities?.length===size&&buffer(velocities)&&(velocityValid===undefined||
          velocityValid?.length===count&&buffer(velocityValid,'flag')));
  }
  function eventLog(v){
    return version(v,'event-log')&&Array.isArray(v.entries)&&K.check_count(v.entries.length,100000)&&
      K.check_count(numeric(v.dropped),Number.MAX_SAFE_INTEGER)&&all(v.entries,row=>record(row?.event)&&
        (finite(row.at)&&row.at>=0||ratio(row.at)&&row.at.numerator>=0)&&(row.exact===undefined||
        record(row.exact)&&typeof row.exact.numerator==='string'&&/^(0|[1-9][0-9]{0,127})$/.test(row.exact.numerator)&&
        typeof row.exact.denominator==='string'&&/^[1-9][0-9]{0,127}$/.test(row.exact.denominator)));
  }
  return {path,mesh,palette,atlas,gridField,trace,pointBuffer,eventLog,
    geometry:v=>record(v)&&((v.points&&v.faces)||(v.pos&&v.tri)||v.positions||mesh(v)),
    world:v=>record(v)&&list(v.data)&&K.worldSize(numeric(v.count),v.data.length),
    worldFrame:v=>v===null||version(v,'world-graph-frame')&&identifier(v.world,true)&&identifier(v.branch,true)&&
      Array.isArray(v.events)&&K.worldOK(numeric(v.seed),numeric(v.tick),numeric(v.dt),numeric(v.eventFrom),v.events.length)&&record(v.samples),
    liveSnapshot:v=>v===null||load('KIT.world.liveSnapshots.validPacket')(v)===true,
    audio:v=>list(v?.samples)&&K.audioOK(numeric(v.sampleRate),numeric(v.channels),v.samples.length)&&buffer(v.samples,'audio'),
    image:v=>record(v)&&Number.isSafeInteger(v.width)&&Number.isSafeInteger(v.height)&&v.data,
    renderFrame:v=>record(v)&&list(v.rgb)&&K.renderOK(numeric(v.w),numeric(v.h),v.rgb.length),
    cameraGrid:v=>dimensions(v)&&v.view?.length===16&&buffer(v.view)&&typeof v.ortho==='boolean'&&
      K.cameraOK({tangent:numeric(v.tangent),near:numeric(v.clipNear),far:numeric(v.clipFar)}),
    frameRate:v=>ratio(v)?K.rateOK(v.numerator,v.denominator):K.rateOK(numeric(v),1),
    raster:v=>raster(v),scalarRaster:v=>raster(v,'scalar'),linearRaster:v=>raster(v,'linear'),displayRaster:v=>raster(v,'display'),
    reliefHeight:v=>v===null||raster(v,'scalar')||
      load('KIT.procedural.graphImages.valid')(v,'height')&&v.descriptor.units==='art-px',
    fieldSpriteMaterial:v=>v?.format==='ink-studio/field-sprite-material'&&typeof v.sample==='function',
    fieldSpriteSurface:v=>v?.format==='ink-studio/field-sprite-surface'&&
      ['value','position','normal','illumination','coverage'].every(k=>raster(v[k]))
  };
}
