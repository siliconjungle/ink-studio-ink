// Typed-array and object ABI for the graph types used by simulation outputs.
const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
const list=value=>Array.isArray(value)||ArrayBuffer.isView(value)&&typeof value.length==='number';
const own=(value,key)=>value!=null&&Object.hasOwn(value,key);
const check=(ok,message)=>{if(!ok)throw Error(message);};
const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
const label=value=>typeof value==='string'&&value.length>0&&value.length<=96;
function all(values,valid=Number.isFinite){
  if(!list(values))return false;
  for(let i=0;i<values.length;i++)if(!valid(values[i]))return false;
  return true;
}
function text(units){
  let value='';
  for(let i=0;i<units.length;i+=8192)value+=String.fromCharCode(...units.slice(i,i+8192));
  return value;
}
export function boundary(I,P){
  function unwrap(source){
    if(source?.status===undefined||!record(source)||!('value' in source||'reason' in source))return source;
    check(source.status==='ok','Simulation probe is '+source.status+(source.reason?' ('+source.reason+')':''));
    return source.value;
  }
  function select(source,path){
    let value=unwrap(source);
    if(path!==undefined){
      if(typeof path==='string'){
        const parsed=I.pointer(Array.from({length:path.length},(_,i)=>path.charCodeAt(i)));
        check(parsed.valid,'Expected a JSON Pointer or path array');
        path=parsed.parts.map(text);
      }
      check(Array.isArray(path)&&I.inRange(path.length,1,64)&&path.every(key=>
        typeof key==='string'?I.safe(key):Number.isSafeInteger(key)&&key>=0),'Invalid edit path');
      for(const key of path){
        if(!own(value,key)){value=undefined;break;}
        value=value[key];
      }
      value=unwrap(value);
    }
    check(value!==undefined&&value!==null,'Simulation output path is unavailable');
    return value;
  }
  const types={
    gridField(value){
      const {shape,components,origin,spacing,data,frame,unit}=value??{};
      return value?.format==='ink-studio/grid-field'&&value.version===1&&Array.isArray(shape)&&
        I.inRange(shape.length,1,3)&&all(shape)&&Array.isArray(spacing)&&spacing.length===shape.length&&all(spacing)&&
        Array.isArray(origin)&&origin.length===shape.length&&all(origin)&&Number.isFinite(components)&&list(data)&&
        I.gridLayout(shape,spacing,components,data.length)&&all(data)&&label(unit)&&label(frame);
    },
    raster(value){
      const {width,height,data}=value??{};
      if(!Number.isSafeInteger(width)||!Number.isSafeInteger(height)||!list(data))return false;
      const channels=value.channels??I.rasterChannels(data.length,width,height);
      return Number.isFinite(channels)&&I.rasterLayout(width,height,channels,data.length)&&
        (data instanceof Uint8Array||data instanceof Uint8ClampedArray||all(data));
    },
    pointBuffer(value){
      const {count,positions,velocities,velocityValid,ids,unit,frame}=value??{};
      return value?.format==='ink-studio/point-buffer'&&value.version===1&&Number.isFinite(count)&&
        list(positions)&&I.pointLayout(count,positions.length)&&all(positions)&&label(frame)&&label(unit)&&
        (ids===undefined||Array.isArray(ids)&&ids.length===count&&all(ids,id=>label(id)||Number.isSafeInteger(id))&&
          new Set(ids).size===count)&&
        (velocities===undefined?velocityValid===undefined:velocities?.length===positions.length&&all(velocities)&&
          (velocityValid===undefined||velocityValid?.length===count&&all(velocityValid,n=>n===0||n===1)));
    },
    trace(value){
      const {sampleRate,startSample,frames,channels}=value??{};
      return value?.format==='ink-studio/sample-trace'&&value.version===1&&record(channels)&&
        [sampleRate,startSample,frames].every(Number.isFinite)&&I.traceLayout(sampleRate,startSample,frames,Object.keys(channels).length)&&
        Object.entries(channels).every(([name,row])=>label(name)&&/^[a-z0-9_][\w.-]*$/i.test(name)&&I.safe(name)&&
          label(row?.unit)&&row.samples?.length===frames&&all(row.samples));
    },
    audio(value){
      const {sampleRate,channels,samples}=value??{};
      return Number.isFinite(sampleRate)&&Number.isFinite(channels)&&list(samples)&&
        I.audioLayout(sampleRate,channels,samples.length)&&all(samples,x=>Number.isFinite(x)&&x>=-1&&x<=1);
    }
  };
  function validate(type,value,message){
    const valid=typeof type==='string'&&own(types,type)?types[type](value):P.graphTypes.validator(type)(value);
    check(valid,message??'Invalid simulation '+type+' output');
    return value;
  }
  function plane(source,cut,direction,at,component){
    const layout=I.plane(source.shape,source.components,cut?direction:0,at,component??source.components);
    const {offset,column,row}=layout;
    return {...layout,sample(x,y,c){
      return source.data[I.sampleIndex(component??c,offset,column,row,1,x,y)];
    },copy(data){
      // Keep each ABI transfer bounded even for multi-million sample grids.
      for(let first=0;first<data.length;first+=4096){
        const indices=I.addresses(layout,first,Math.min(4096,data.length-first));
        for(let i=0;i<indices.length;i++)data[first+i]=source.data[indices[i]];
      }
    }};
  }
  return {check,record,own,fields,select,validate,plane};
}
