const units=value=>Array.from({length:value.length},(_,i)=>value.charCodeAt(i));
const bounded=(value,max)=>typeof value==='string'&&value.length<=max?units(value):[];
const text=value=>typeof value==='string'?value:'';
const record=value=>value!==null&&typeof value==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(value));
const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
const at=(value,path)=>path.reduce((entry,key)=>entry?.[key],value);
function set(value,[key,...rest],next){
  return {...value,[key]:rest.length?set(value[key],rest,next):next};
}
function refData(value){
  return {asset:bounded(value?.asset,160),revision:typeof value?.revision==='number'?value.revision:0,
    missing:value?.sha256===undefined,sha:bounded(value?.sha256,64)};
}
function intern(index,key){
  if(!index.has(key))index.set(key,index.size);
  return index.get(key);
}
function decode(chars){
  let str='';
  for(let i=0;i<chars.length;i+=8192)str+=String.fromCharCode(...chars.slice(i,i+8192));
  return str;
}

export function installPaths(I,provide){
  const isRef=value=>record(value)&&I.isRef(Object.hasOwn(value,'asset'),typeof value.asset==='string',typeof value.revision==='number');
  const validRef=value=>fields(value,['asset','revision','sha256'])&&I.validRef(refData(value));
  const validSlots=value=>record(value)&&I.slots(Object.keys(value))&&Object.values(value).every(validRef);
  const key=value=>I.key(''+value.asset,''+value.revision);
  const localFile=value=>typeof value==='string'&&value.trim()===value&&I.pathChars(bounded(value,4096),true);
  function compile(document,{draft=false}={}){
    if(!fields(document,['format','version','entries'])||document.format!=='ink-studio/asset-registry'||
      document.version!==1||!Array.isArray(document.entries)||document.entries.length>4096)
      throw new TypeError('Expected a version 1 Ink asset registry');
    const names=new Map(),keys=new Map();
    const rows=Array.from(document.entries,row=>{
      const allowed=fields(row,['asset','revision','kind','file','sha256'])&&localFile(row.file);
      const ref=refData(row);
      return {ref,kind:text(row?.kind),file:allowed?row.file.toLowerCase():'',allowed,
        asset:intern(names,row?.asset),identity:intern(keys,ref.asset.length?I.key(row.asset,String(ref.revision)):'')};
    });
    const {code,index}=I.compile(rows,!!draft),row=document.entries[index];
    if(code===1)throw new TypeError('Invalid asset registry entry. Use a namespaced ID, exact revision, typed local file and SHA-256.');
    if(code===2)throw new TypeError('Duplicate asset revision '+key(row));
    if(code===3)throw new TypeError('Asset kind changed across revisions of '+row.asset);
    const entries=Object.freeze(Array.from(document.entries,row=>Object.freeze({...row})));
    function bind(ref,expected){
      if(!validRef(ref))throw new TypeError('Expected an asset ID with an exact positive revision');
      const name=key(ref),entry=entries[keys.get(name)],types=[].concat(expected);
      const issue=I.bind(!!entry,entry?.kind??'',!!expected,types.map(text),ref.sha256===undefined||ref.sha256===entry?.sha256);
      if(issue===1)throw new RangeError('Unknown asset revision '+name);
      if(issue===2)throw new TypeError(name+' has kind '+entry.kind+'. Expected '+types.join(' or ')+'.');
      if(issue===3)throw Error('Asset reference SHA-256 does not match registry for '+name);
      return entry;
    }
    return Object.freeze({entries,bind});
  }
  let sceneRoutes,worldRoutes;
  function routes(type){
    if(type==='scene')return sceneRoutes??=I.routes(type);
    if(type==='world')return worldRoutes??=I.routes(type);
  }
  function visual(document,type,resolve){
    let result=document;
    const route=routes(type);
    if(!route)throw new TypeError('visualSlots[type] is not iterable');
    for(const [i,path] of route.paths.entries()){
      const ref=at(document,path);
      if(isRef(ref))result=set(result,path,resolve(ref,route.kinds[i]));
    }
    return result;
  }
  function restoreScene(document,authored,resolved,equal){
    for(const path of routes('scene').paths){
      const ref=at(authored,path);
      if(isRef(ref)&&equal(at(document,path),at(resolved,path)))document=set(document,path,ref);
    }
    return document;
  }
  function resolvePath(owner,ref){
    if(typeof ref!=='string'||!ref.trim()||!I.pathChars(bounded(ref,4096),false))
      throw new TypeError('Project references need local relative paths: '+ref);
    const base=owner?owner.split('/').slice(0,-1):[],parts=[...base,...ref.split(/[\\/]/)];
    const answer=I.relative(base.length,parts);
    if(answer.outside)throw new RangeError('Project reference leaves the root: '+ref);
    if(!answer.parts.length)throw new TypeError('Expected a project filename');
    return answer.parts.map(i=>parts[i]).join('/');
  }
  function mapAtlasImages({metadata,images},transform){
    const next=structuredClone(metadata),cels=next.cels;
    const map=items=>Object.fromEntries(Object.entries(items).map(([name,value])=>[name,transform(value)]));
    // Break aliases before writing. Tracks can share clips, frames or arrays.
    if(cels?.replacements)cels.replacements=cels.replacements.slice();
    const tracks=['transitions','silhouettes'].map(name=>{
      if(cels?.[name])return cels[name]=cels[name].map(clip=>({...clip,frames:clip.frames.slice()}));
    });
    const schedule=I.imageMaps(cels?.replacements?.length??0,tracks.map(clips=>
      (clips||[]).map(clip=>clip.frames.map(cel=>!!cel.images))));
    for(const {track,clip,cel} of schedule){
      if(!track){
        const {images,...edit}=cels.replacements[clip];
        cels.replacements[clip]={...edit,images:map(images)};
      }else{
        const frames=tracks[track-1][clip].frames;
        frames[cel]={...frames[cel],images:map(frames[cel].images)};
      }
    }
    return {metadata:next,images:map(images)};
  }
  function selector(path){
    if(typeof path==='string'){
      const result=I.pointer(units(path));
      if(!result.valid)throw Error('Expected a JSON Pointer or path array');
      path=result.values.map(decode);
    }
    if(!Array.isArray(path)||!I.validPath(Array.from(path,(key,i)=>!(i in path)||(typeof key==='string'?I.component(key):
      typeof key==='number'&&I.pathNumber(key)))))throw Error('Invalid edit path');
    return path;
  }
  const kindOf=format=>I.storyKind(text(format))||undefined;
  const storyPath=(value,json=false)=>{
    const path=text(value);
    return I.storyPath(path.length,!!path.trim(),json,path.slice(-5).toLowerCase());
  };
  const jsonPath=value=>storyPath(value,true);
  function storyEntries(map,valid,section){
    const names=record(map)&&Object.keys(map);
    if(!names||!I.storySection(names)||!names.every(key=>valid(map[key])))
      throw new TypeError('Invalid story exchange '+section);
    return names.length;
  }
  // Sparse lists skip holes in every(), but Set counts undefined once.
  const files=(values,assets)=>Array.isArray(values)&&I.storyFileCount(values.length,assets)&&
    I.storyFiles(values.length,new Set(values).size,values.flatMap(path=>[jsonPath(path)]));
  function validate(manifest){
    const kind=kindOf(manifest?.format);
    if(!kind||!record(manifest)||!I.storyHeader(kind,Object.keys(manifest),
        typeof manifest.version==='number'?manifest.version:0,text(manifest.id),
        manifest.revision==null?1:typeof manifest.revision==='number'?manifest.revision:0))
      throw new TypeError('Expected a version 1 story pack or run recipe with an ID and positive revision');
    const {inputs={},media={}}=manifest;
    storyEntries(inputs,value=>storyPath(value),'inputs');
    storyEntries(media,value=>storyPath(value),'media');
    if(kind==='story-pack'){
      const {documents=[],templates={},assets={},assetPacks=[],assetRegistry}=manifest;
      if(!files(documents,false))throw new TypeError('Story pack needs up to 32 distinct story document files');
      const count=storyEntries(templates,jsonPath,'templates');
      if(!I.storySources(documents.length,count))throw new TypeError('Story pack needs story documents or templates');
      const pinned=storyEntries(assets,validRef,'pinned assets');
      if(!I.storyRegistry(pinned,assetRegistry!==undefined,jsonPath(assetRegistry),files(assetPacks,true)))
        throw new TypeError('Story pack assets need a locked registry or distinct native asset-pack files');
    }else if(!I.storyRun(jsonPath(manifest.events),manifest.pack!==undefined,jsonPath(manifest.pack),
        manifest.recording!==undefined,jsonPath(manifest.recording)))
      throw new TypeError('Story run needs an event log and optional story pack and native recording files');
    return manifest;
  }
  const storyExchange={kindOf,validate};
  const assetReferences={compile,isRef,validRef,validSlots,visual,restoreScene,key,localFile};
  const projectBundles={resolvePath,mapAtlasImages};
  for(const [domain,methods] of Object.entries({assetReferences,projectBundles,storyExchange}))
    for(const [name,fn] of Object.entries(methods))
      provide('KIT.authoring.'+domain+'.'+name,fn,{partial:['visual','restoreScene'].includes(name)});
  return {selector,assetReferences,projectBundles};
}
