// Objects and opaque values stay in their JS realm. Ink addresses entries by
// slot so that precedence, deletions and grouping never clone user values.
const record=value=>value!==null && typeof value==='object' && !Array.isArray(value);
const numeric=value=>typeof value==='number'?value:NaN;
const text=value=>typeof value==='string'?value:'';
const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
const enumKeys=obj=>Object.keys(obj??{});
const scopes=['project','prefab','instance'];
const kind=x=>Array.isArray(x)?2:record(x)?1:0;
function valueSlots(a,b){
  const rows=[];
  function marshal(x,y,present){
    const identical=x===y,left=kind(x),right=kind(y);
    const keys=!identical&&left&&right?Object.keys(x):[];
    rows.push({identical,present,left,right,leftSize:keys.length,rightSize:!identical&&left&&right?Object.keys(y).length:0});
    for(const key of keys){
      const has=own(y,key);
      marshal(x[key],has?y[key]:undefined,has);
    }
  }
  marshal(a,b,true);
  return rows;
}

export function graphOrder(I,names,links){
  const index=new Map(names.map((name,i)=>[name,i]));
  const graph=names.map(name=>links(name).map(target=>index.get(target)??names.length));
  const {order,cycle}=I.dependencies(graph);
  return {order:order.map(i=>names[i]),cycle:cycle.map(i=>names[i])};
}

export function recordServices(I){
  const equal=(a,b)=>I.sameValue(valueSlots(a,b));
  const id=value=>typeof value==='string'&&I.worldName(value);
  const named=value=>typeof value==='string'&&I.named(value);
  function clone(value,path){
    path=path||'$';
    if(value===null||typeof value==='string'||typeof value==='boolean'||Number.isFinite(value))return value;
    if(Array.isArray(value))return Array.from(value,(entry,i)=>clone(entry,path+'['+i+']'));
    if(record(value)&&[Object.prototype,null].includes(Object.getPrototypeOf(value))){
      const out={};
      for(const key of Object.keys(value)){
        if(!I.safe(key))throw Error(path+': unsafe key '+key);
        out[key]=clone(value[key],path+'.'+key);
      }
      return out;
    }
    throw Error(path+': expected finite JSON data');
  }
  function overlay(a,b,patch){
    const left=new Map(Object.entries(a)),right=new Map(Object.entries(b));
    const keys=[...new Set([...left.keys(),...right.keys()])];
    const writes=I.overlay(keys.map(k=>({prior:left.has(k),incoming:right.has(k),
      erase:patch&&right.get(k)===null,nested:!patch&&record(left.get(k))&&record(right.get(k))})));
    const out=patch?{}:a;
    for(const {index,action} of writes){
      const key=keys[index];
      if(action===0&&!patch)continue;
      const value=action===2?overlay(left.get(key),right.get(key),false):action===1?right.get(key):left.get(key);
      if(patch)Object.defineProperty(out,key,{value,enumerable:true,configurable:true,writable:true});
      else out[key]=value;
    }
    return out;
  }
  function merge(a,b){
    const left=clone(a),right=clone(b);
    if(left==null){
      // Preserve JS assignment errors on non-record roots.
      for(const [k,v] of Object.entries(right))left[k]=v;
      return left;
    }
    return overlay(left,right,false);
  }
  function hash(value,seed){
    const start=seed===undefined?2166136261:seed>>>0;
    return I.hash(Array.from({length:value.length},(_,i)=>value.charCodeAt(i)),start);
  }
  const derivedId=(owner,rule,key)=>I.derived(...[owner,rule,key].map(encodeURIComponent));
  function validate(spec){
    return validateOwned(clone(typeof spec==='string'?JSON.parse(spec):spec));
  }
  function validateOwned(doc){
    if(!doc||doc.format!=='ink-studio/authoring')throw Error('Not an ink-studio authoring document');
    if(doc.version!==1)throw Error('Unsupported authoring document version: '+doc.version);
    if(!I.identity(text(doc.id),numeric(doc.seed),numeric(doc.nextId)))throw Error('Invalid document identity, seed or nextId');
    const {entities,styles,environment}=doc;
    if(!record(entities)||!record(styles)||!record(environment))throw Error('Document maps are required');
    for(const [key,style] of Object.entries(styles))if(!named(key)||!record(style))throw Error('Invalid style: '+key);
    for(const [key,e] of Object.entries(entities)){
      if(!named(key))throw Error('Invalid entity: '+key);
      const same=e.id===key,{anchor,derived}=e;
      const owner=!derived||(own(entities,derived.owner)&&derived.owner!==key&&named(derived.rule)&&named(derived.key));
      const issue=I.entity({key,same,kind:text(e.type),seed:numeric(e.seed),maps:record(e.parameters)&&record(e.overrides),
        parent:e.parent===null||(named(e.parent)&&own(entities,e.parent)&&e.parent!==key),
        style:e.styleRef===null||(named(e.styleRef)&&own(styles,e.styleRef)),
        host:anchor===null||!!(anchor&&own(entities,anchor.host)&&anchor.host!==key),
        surface:anchor===null||named(anchor?.surface),
        uv:anchor===null||!!(Array.isArray(anchor?.uv)&&anchor.uv.length===2&&anchor.uv.every(Number.isFinite)),
        owner,stable:!derived||!owner||key===derivedId(derived.owner,derived.rule,derived.key)});
      if(issue)throw Error(['','Invalid entity: ','Entity parameters and overrides must be objects: ',
        'Missing or self parent: ','Missing style '+e.styleRef+' on ','Missing or self anchor host: ',
        'Anchor needs a named surface: ','Anchor needs finite uv: ','Invalid generated ownership: ',
        'Unstable generated identity: '][issue]+key);
    }
    const {cycle}=graphOrder(I,Object.keys(entities),key=>{
      const e=entities[key];
      return [e.parent,e.anchor?.host,e.derived?.owner].filter(Boolean).map(String);
    });
    if(cycle.length)throw Error('Cyclic parent, anchor or ownership at '+cycle.at(-1));
    return doc;
  }
  function schema(raw={}){
    if(!record(raw)||!I.schemaSize(Object.keys(raw).length))throw new TypeError('Expected a map of up to 256 property definitions');
    for(const [key,row] of Object.entries(raw)){
      const kind=text(row?.type),choices=kind==='enum'&&Array.isArray(row.choices)?Array.from(row.choices):[];
      const slots=new Map();
      const ids=choices.map(choice=>{
        if(!slots.has(choice))slots.set(choice,slots.size);
        return slots.get(choice);
      });
      const bound=(value,otherwise)=>value===undefined?otherwise:Number.isFinite(value)?value:NaN;
      const issue=I.definition(key,kind,record(row)&&I.propertyFields(kind,Object.keys(row)),
        choices.length,slots.size,I.definitionChoices(ids,choices.map(c=>typeof c==='string'&&c.length>0)),
        bound(row?.min,-Infinity),bound(row?.max,Infinity));
      if(issue)throw new TypeError(['','Invalid definition for custom property '+key,
        'Enum property '+key+' needs distinct string choices','Invalid number bounds for custom property '+key][issue]);
    }
    return raw;
  }
  function validateProperties(values={},definitions,label){
    if(!record(values))throw new TypeError(label+' needs a map of custom property values');
    for(const [key,value] of Object.entries(values)){
      if(!own(definitions,key))throw new RangeError(label+' uses unknown custom property '+key);
      const row=definitions[key];
      if(!I.accepts(text(row.type),typeof value,numeric(value),row.min??-Infinity,row.max??Infinity,
        row.type==='enum'&&row.choices.includes(value)))
        throw new TypeError(label+' property '+key+' needs a valid '+row.type+' value');
    }
    return values;
  }
  function project(scene,env={}){
    const source=scene?.customProperties;
    const namedFile=typeof source==='string',usable=namedFile&&!!source.trim();
    const action=I.projectSource(namedFile,usable,usable&&env.customProperties!==undefined,source===undefined);
    if(action===3)throw new TypeError('Load the named customProperties file before building');
    if(action===0)return {definitions:{},values:{}};
    const raw=action===2?env.customProperties:source;
    if(!record(raw)||!Object.keys(raw).every(k=>['version','definitions','values'].includes(k))||
       raw.version!==undefined&&raw.version!==1)throw new TypeError('Expected a version 1 customProperties document');
    const definitions=schema(raw.definitions);
    return {definitions,values:validateProperties(raw.values,definitions,'Project')};
  }
  function resolve(project,prefab,instance){
    // Object spread copies enumerable own properties. Source attribution
    // uses hasOwn, which also sees hidden overrides on imported records.
    const maps=[project.values,prefab,instance].map(row=>({...row}));
    const keys=[...new Set(maps.flatMap(row=>Reflect.ownKeys(row)))];
    const select=rows=>I.resolve(keys.map(key=>({project:own(rows[0],key),prefab:own(rows[1],key),instance:own(rows[2],key)})));
    const values=Object.fromEntries(select(maps).map(({index,scope})=>[keys[index],maps[scope][keys[index]]]));
    const sources=Object.fromEntries(select([project.values,prefab,instance]).flatMap(({index,scope})=>
      typeof keys[index]==='string'?[[keys[index],scopes[scope]]]:[]));
    return {values,sources};
  }
  function patchMap(before,changes){
    if(!record(changes))throw new TypeError('Custom property changes need a named map');
    for(const key of Object.keys(changes))if(!id(key))throw new TypeError('Invalid custom property name '+key);
    return overlay(before??{},changes,true);
  }
  function stored(row,values){
    const copy={...row},keys=I.stored(Object.keys(copy),Object.keys(values).length);
    return Object.fromEntries([...keys,...Object.getOwnPropertySymbols(copy)].map(k=>[k,k==='properties'?values:copy[k]]));
  }
  function combine(links){
    const names=[...new Set(links.flatMap(([,link])=>enumKeys(link.propertyValues)))];
    const units=names.map(name=>Array.from({length:name.length},(_,i)=>name.charCodeAt(i)));
    const keys=I.orderedKeys(units).map(i=>names[i]);
    const decisions=I.combine(keys.map(k=>links.map(([,link])=>({
      same:equal(link.propertyValues?.[k],links[0][1].propertyValues?.[k]),scope:text(link.propertySources?.[k])}))));
    const values=[],differences=[];
    decisions.forEach((action,i)=>{
      const key=keys[i];
      if(action===1)values.push([key,links[0][1].propertyValues?.[key]]);
      if(action===2)differences.push({reason:'different-module-property-values',property:key,
        instances:links.map(([instance,link])=>({instance,value:link.propertyValues?.[key]??null}))});
    });
    return {values:Object.fromEntries(values),differences};
  }
  return {schema,validateOwned,data:{clone,merge,hash,derivedId,validate},
    customProperties:{project,validate:validateProperties,resolve,patchMap,stored,combine},world:{id,record,equal,own}};
}
