const view=value=>ArrayBuffer.isView(value)&&!(value instanceof DataView);
const plain=value=>[Object.prototype,null].includes(Object.getPrototypeOf(value));
const numeral=value=>Object.is(value,-0)?'-0':String(value);
const numeric=value=>typeof value==='number'?value:NaN;
const mapObject=(obj,fn)=>Object.fromEntries(Object.entries(obj).map(([key,value])=>[key,fn(value)]));

function snapshot(value,seen=new Set()){
  if(value===null||typeof value!=='object'){
    if(typeof value==='function'||typeof value==='symbol')throw new TypeError('Unsupported baked value');
    return value;
  }
  if(view(value))return value.slice();
  if(seen.has(value)||!Array.isArray(value)&&!plain(value))throw new TypeError('Unsupported baked object');
  seen.add(value);
  const copy=item=>snapshot(item,seen);
  const result=Array.isArray(value)?value.map(copy):mapObject(value,copy);
  seen.delete(value);
  return result;
}

export function installCache(I,provide){
  let channels,globals;
  function signature(value){
    const seen=new Set(),tokens=[];
    function visit(input,key='',first=true){
      const token={kind:typeof input,key,value:'',first};
      tokens.push(token);
      if(input===null){token.kind='null';return;}
      switch(typeof input){
        case 'undefined':return;
        case 'number':token.value=JSON.stringify(numeral(input));return;
        case 'string':case 'boolean':token.value=JSON.stringify(input);return;
        case 'object':break;
        default:throw new TypeError('Unsupported bake cache input');
      }
      if(view(input)){
        token.kind='view';
        token.value=JSON.stringify(input.constructor.name)+','+JSON.stringify(Array.from(input,numeral));
        return;
      }
      if(seen.has(input)||!Array.isArray(input)&&!plain(input))throw new TypeError('Unsupported bake cache object');
      seen.add(input);
      if(Array.isArray(input)){
        token.kind='array';
        for(let i=0;i<input.length;i++){
          if(i in input)visit(input[i],'',i===0);
          else tokens.push({kind:'hole',key:'',value:'',first:i===0});
        }
      }else{
        Object.entries(input).forEach(([key,item],i)=>{
          visit(item,JSON.stringify(key),i===0);
          tokens.push({kind:'pair',key:'',value:'',first:true});
        });
      }
      tokens.push({kind:'close',key:'',value:'',first:true});
      seen.delete(input);
    }
    try{visit(value);return I.signature(tokens).join('');}
    catch{return undefined;}
  }
  function sceneKey(spec,style,meshes){
    const geometry=Object.fromEntries(Object.keys(spec).filter(key=>I.include(key)).map(key=>[key,spec[key]]));
    return signature([geometry,style,meshes,(globals??=I.globals()).map(name=>globalThis[name])]);
  }
  function pack(world){
    const selected=I.packedChannels((channels??=I.channels()).map(key=>Object.hasOwn(world,key)));
    return Object.fromEntries(selected.map(key=>[key,world[key]]));
  }
  function isPacked(value){
    return I.packed(numeric(value?.count),value?.data instanceof Float32Array?value.data.length:0,
      value?.data instanceof Float32Array,value?.moving instanceof Int32Array,value?.back instanceof Int32Array);
  }
  function compareRows(before,after,stride){
    if(!(before instanceof Float32Array)||!(after instanceof Float32Array)||before.length!==after.length)return;
    const a=new Uint32Array(before.buffer,before.byteOffset,before.length);
    const b=new Uint32Array(after.buffer,after.byteOffset,after.length);
    const rows=[];
    for(let i=0;i<b.length;i+=stride){
      rows.push(...I.changed(Array.from(a.subarray(i,i+stride)),Array.from(b.subarray(i,i+stride)),stride,i/stride));
    }
    return rows;
  }
  function frameDiff(previousWorld,world){
    if(!isPacked(previousWorld)||!I.comparable(true,previousWorld.count===world.count,
      !!(previousWorld.anim||world.anim),!!(previousWorld.paintCorrections||world.paintCorrections)))return {};
    const changedRows=compareRows(previousWorld.data,world.data,8192);
    if(!changedRows)return {};
    return {previousWorld,changedRows,changedFineRows:compareRows(previousWorld.fine,world.fine,6144),
      changedPatternRows:compareRows(previousWorld.pix,world.pix,8192)};
  }
  function sizeOf(value){
    if(typeof value==='string')return I.leafSize(true,false,value.length);
    if(value===null||typeof value!=='object')return I.leafSize(false,false,0);
    if(ArrayBuffer.isView(value))return I.leafSize(false,true,value.byteLength);
    return I.containerSize(Object.entries(value).map(([key,item])=>({units:key.length,bytes:sizeOf(item)})));
  }
  function create({maxBytes=64*1024*1024,storage}={}){
    if(!I.limit(numeric(maxBytes)))throw new RangeError('Invalid bake cache byte limit');
    const entries=new Map(),totals=new Map();
    let bytes=0;
    function counter(kind){
      if(!totals.has(kind))totals.set(kind,{hits:0,misses:0,stored:0});
      return totals.get(kind);
    }
    function remember(key,value){
      const prior=entries.get(key)?.size??0;
      const payload=sizeOf(value);
      let action=I.admit(maxBytes,bytes,key.length,payload,prior,[]);
      if(action.bytes>maxBytes){
        const sizes=[];
        for(const [id,entry] of entries)if(id!==key)sizes.push(entry.size);
        action=I.admit(maxBytes,bytes,key.length,payload,prior,sizes);
      }
      if(!action.accept)return false;
      entries.delete(key);
      const iterator=entries.keys();
      for(let i=0;i<action.evict;i++)entries.delete(iterator.next().value);
      entries.set(key,{size:action.size,value});
      bytes=action.bytes;
      return true;
    }
    return Object.freeze({
      read(kind,inputs,validate=()=>true){
        const stats=counter(kind);
        if(inputs!==undefined){
          const key=kind+'\n'+inputs,entry=entries.get(key);
          if(entry){
            entries.delete(key);
            entries.set(key,entry);
            Object.assign(stats,I.event(stats,true,true));
            return snapshot(entry.value);
          }
          const value=storage?.read(kind,inputs);
          if(value!==undefined&&validate(value)){
            remember(key,value);
            Object.assign(stats,I.event(stats,true,true));
            return snapshot(value);
          }
        }
        Object.assign(stats,I.event(stats,true,false));
      },
      write(kind,inputs,value){
        if(inputs===undefined)return;
        let copy;
        try{copy=snapshot(value);}catch{return;}
        const written=storage?.write(kind,inputs,copy);
        if(remember(kind+'\n'+inputs,copy)||written){
          const stats=counter(kind);
          Object.assign(stats,I.event(stats,false,true));
        }
      },
      stats:()=>({entries:entries.size,bytes,byKind:Object.fromEntries([...totals].map(([kind,v])=>[kind,{...v}]))}),
      clear(){entries.clear();totals.clear();bytes=0;}
    });
  }
  for(const [name,fn] of Object.entries({signature,sceneKey,create,pack,isPacked,frameDiff}))
    provide('KIT.authoring.bakeCache.'+name,fn,{partial:['signature','sceneKey','create'].includes(name)});
}
