// Validation and freezing for the selector ABI shared by staging and probes.
const keys=['entity','object','part','material','surface','prefab','tag','medium','mediumKind','mark','markLayer'];
const record=v=>v&&Object.getPrototypeOf(v)===Object.prototype;
export const name=v=>typeof v==='string'&&v.trim().length>0&&v.length<=256;
export function prepare(selector){
  if(!record(selector)||!Object.keys(selector).length)throw new TypeError('Expected a nonempty target selector');
  for(const [key,value] of Object.entries(selector)){
    if(!keys.includes(key)||!(name(value)||(['object','entity','material'].includes(key)&&Number.isSafeInteger(value))))
      throw new TypeError('Invalid target selector field: '+key);
  }
  return Object.freeze({...selector});
}
// Build a compact ABI for open-ended metadata. Separate interned numbers
// and strings preserve strict equality, including an entity named "1".
export function matchRows(I,world,profiles,first=false){
  const interned=new Map();
  const token=value=>{
    if(!interned.has(value))interned.set(value,interned.size);
    return interned.get(value);
  };
  const selectors=profiles.map(({select})=>({entries:Object.entries(select).map(([key,value])=>
    ({key:token(key),value:token(value)}))}));
  const cache=new Map();
  const {objectIds,materialIds,targetIds,objects,materials,targets}=world.renderMetadata??{};
  return i=>{
    const o=objectIds?.[i]||0,m=materialIds?.[i]||0,t=targetIds?.[i]||0;
    const slot=world.surfaceData?.[i*8]||0,glass=I.glass(world.data?.[i*16+11]??0);
    const id=[o,m,t,slot,+glass].join('/');
    if(cache.has(id))return cache.get(id);
    const object=objects?.[o],material=materials?.[m],extra=targets?.[t];
    const surface=extra?.surface??world.surfaces?.[slot-1]?.settings?.id;
    const target={kind:'splat',...(object!=null&&{object,entity:object}),...(material!=null&&{material}),
      ...(name(surface)&&{surface}),...(glass&&{mediumKind:'glass',...(name(surface??object)&&{medium:surface??object})}),...extra};
    const row=[];
    for(const [key,value] of Object.entries(target)){
      if(key==='tag'||key==='prefab')continue;
      if(key==='tags'||key==='prefabs'){
        const field=token(key==='tags'?'tag':'prefab');
        if(Array.isArray(value))for(const member of value)row.push({key:field,value:token(member)});
        else if(value!=null)for(const {select} of profiles){
          const member=select[key==='tags'?'tag':'prefab'];
          if(member!==undefined&&value.includes(member))row.push({key:field,value:token(member)});
        }
      }else if(typeof value==='string'||typeof value==='number')row.push({key:token(key),value:token(value)});
    }
    const result=first?I.first(selectors,row):I.matchMask(selectors,row);
    cache.set(id,result);
    return result;
  };
}

export function mask(value){
  if(value===undefined)return;
  if(!record(value)||Object.keys(value).some(k=>k!=='include'&&k!=='exclude'))
    throw new TypeError('Invalid shadow target mask');
  const read=list=>{
    if(list===undefined)return;
    if(!Array.isArray(list))throw new TypeError('Shadow include and exclude masks need arrays of selectors');
    return Object.freeze(Array.from(list,rule=>{
      const selector=prepare(rule);
      if('medium' in selector||'mediumKind' in selector)throw new TypeError('Shadow masks select solids');
      return selector;
    }));
  };
  const include=read(value.include),exclude=read(value.exclude);
  return Object.freeze({...(include&&{include}),...(exclude&&{exclude})});
}
