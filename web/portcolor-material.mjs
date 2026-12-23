import {materialBase} from './portcolor-base.mjs';
import {json} from './portcolor-recipes.mjs';

const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
const maskName=/^mask\.[a-zA-Z][\w.-]{0,94}$/;
const empty=Object.freeze({});
const format='ink-studio/material-channels';

function materialChannels(I,images,freeze){
  function validMap(name,map){
    const layout=I.layout(String(name),maskName.test(name));
    if(!layout)return false;
    if(map?.format===images.format){
      if(!images.valid(map))return false;
      const {descriptor,raster}=map;
      return I.compatible(layout,raster.channels??descriptor.layout.length,true,descriptor.intent);
    }
    const {width,height,channels,data}=map??{};
    if(!Number.isSafeInteger(width)||!Number.isSafeInteger(height)||
      !(Array.isArray(data)||ArrayBuffer.isView(data)&&typeof data.length==='number')||
      (channels!=null&&!Number.isSafeInteger(channels)))return false;
    const count=I.raster(width,height,channels??0,data.length);
    if(!count||channels===0||!I.compatible(layout,count,false,''))return false;
    if(!(data instanceof Uint8Array||data instanceof Uint8ClampedArray))
      for(let i=0;i<data.length;i++)if(!Number.isFinite(data[i]))return false;
    return true;
  }

  function valid(value){
    if(!record(value)||value.format!==format||value.version!==1||!record(value.channels)||
       Object.keys(value).some(key=>!['format','version','channels'].includes(key)))return false;
    const rows=Object.entries(value.channels);
    if(!I.integer(rows.length,64))return false;
    return rows.every(([name,entry])=>{
      if(!record(entry)||Object.keys(entry).some(k=>k!=='raster'&&k!=='metadata')||
        !validMap(name,entry.raster)||!record(entry.metadata))return false;
      try{json(entry.metadata);return true;}catch{return false;}
    });
  }

  function withMaps(channels,maps,metadata){
    if(!record(maps)||!record(metadata)||Object.keys(metadata).some(k=>!Object.hasOwn(maps,k)))
      throw new TypeError('Material channel metadata must identify a supplied map');
    const entries=Object.entries(maps),names=entries.map(([name])=>name);
    const plan=I.merge_plan(Object.keys(channels),names,names.map(k=>Object.hasOwn(metadata,k)));
    if(plan[0]===3)throw new RangeError('A material needs 1–64 named channels');
    const result={...channels};
    entries.forEach(([name,raster],i)=>{
      if(!validMap(name,raster))throw new TypeError('Invalid material channel or raster component count for '+name);
      if(plan[i]===2&&!record(metadata[name]))throw new TypeError('Expected metadata for material channel '+name);
      const details=plan[i]===2?freeze(json(metadata[name])):plan[i]===1?channels[name].metadata:empty;
      result[name]=Object.freeze({raster,metadata:details});
    });
    return Object.freeze({format,version:1,channels:Object.freeze(result)});
  }

  const pack=(maps,metadata=empty)=>withMaps(empty,maps,metadata);
  function channel(source,name){
    const channels=source?.channels??empty;
    if(typeof name!=='string'||!I.lookup(Object.getOwnPropertyNames(channels),name))
      throw new RangeError('Missing material channel '+name);
    return channels[name];
  }
  function replace(source,maps,metadata=empty){
    if(!valid(source))throw new TypeError('Expected a version 1 material channel packet');
    return withMaps(source.channels,maps,metadata);
  }
  function layer(base,source,options=empty,mask=null){
    if(!valid(base)||!valid(source))throw new TypeError('Material layering needs two version 1 material channel packets');
    const {maps,metadata}=images.layerMaterials(base.channels,source.channels,options,mask);
    return Object.keys(maps).length?withMaps(base.channels,maps,metadata):base;
  }
  const operations={
    pack:({maps,metadata})=>({value:pack(maps,metadata)}),
    replace:({source,maps,metadata})=>({value:withMaps(source.channels,maps,metadata)}),
    layer:({base,layer:source,options,mask})=>({value:layer(base,source,options,mask)}),
    channel({source,name}){
      const {raster,metadata}=channel(source,name);
      if(raster?.format===images.format)throw new TypeError('Use material.image to read the contract for '+name);
      return {value:raster,metadata};
    },
    image({source,name}){
      const {raster,metadata}=channel(source,name);
      if(raster?.format!==images.format)throw new TypeError('Material channel '+name+' needs image.declare first');
      return {value:raster,metadata};
    }
  };
  return {validMap,valid,channel,pack,replace,layer,operations};
}

export function installMaterial({ink,provide,load}){
  const I=ink('portcolor_material'),root='KIT.procedural.';
  const imageKey=root+'graphImages.';
  const images={get format(){return load(imageKey+'format');}};
  for(const key of ['valid','declare','resize','layerMaterials'])images[key]=(...args)=>load(imageKey+key)(...args);
  const base=materialBase(I,images);
  const channels=materialChannels(I,images,value=>load(root+'data.freeze')(value));
  for(const [name,group] of [['materialBase',base],['materialChannels',channels]]){
    // Metadata must enter Studio's private immutable registry. Layering also
    // currently depends on the partially ported image-layer service.
    const partial=key=>['pack','replace','layer'].includes(key);
    const {operations,...methods}=group;
    for(const [key,fn] of Object.entries(methods))provide(root+name+'.'+key,fn,{partial:partial(key)});
    for(const [key,fn] of Object.entries(operations))
      provide(root+name+'.operations.material%2E'+key+'.run',fn,{partial:partial(key)});
  }
}
