import {arrayOperations} from './portgraph-arrays.mjs';
import {controlOperations} from './portgraph-control.mjs';
import {zoneOperations,schemaOperations} from './portgraph-zones.mjs';

const own=Object.hasOwn;
const text=x=>typeof x==='string'?x:'';
const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v)&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const every=(a,test)=>{
  for(let i=0;i<a.length;i++)if(!test(a[i]))return false;
  return true;
};
function types(K,valid,original){
  const validType=t=>typeof t==='string'&&K.validType(t);
  const validResultType=t=>typeof t==='string'&&K.validResultType(t);
  const validInputType=t=>typeof t==='string'&&K.validInputType(t);
  const fnCompatible=(a,b)=>a===b||K.fnCompatible(text(a),text(b))&&typeof a==='string'&&typeof b==='string';
  const element=t=>t==='array'||t==='points'?'any':typeof t==='string'&&K.arrayType(t)?t.slice(6,-1):undefined;
  function known(t){
    if(typeof t!=='string'||t.length>128)return false;
    while(t){
      if(K.known(t))return true;
      t=element(t);
    }
    return false;
  }
  function compatible(a,b){
    if(a===b||a==='any'||b==='any')return true;
    if(typeof a!=='string'||typeof b!=='string')return false;
    const step=K.compatibility(a,b);
    if(step!==2)return step===1;
    const from=K.semantic(a),to=K.semantic(b);
    if(from||to){
      if(from&&to)return false;
      const key=from?a:b,other=from?b:a;
      return [K.base2(key),K.base3(key)].some(base=>base&&compatible(base,other));
    }
    const left=element(a),right=element(b);
    return Boolean(left&&right&&compatible(left,right));
  }
  // Group contracts require only known(). A standalone validator also
  // needs opaque Studio handle checks, resolved lazily for that path alone.
  const tests=new Map(Object.entries({
    any:()=>true,number:Number.isFinite,seconds:Number.isFinite,integer:Number.isSafeInteger,frames:Number.isSafeInteger,
    array:Array.isArray,points:Array.isArray,record,boolean:x=>typeof x==='boolean',string:x=>typeof x==='string',
    field:x=>typeof x==='function'||typeof x?.sample==='function',
    pixelCount:x=>typeof x==='number'&&K.bound(x,Number.MAX_SAFE_INTEGER),
    axialDepth:x=>Number.isFinite(x)&&x>0,
    unitScalar:x=>typeof x==='number'&&K.inRange(x,0,1),
    pixels:x=>valid('vec2',x),uv:x=>valid('vec2',x),worldPosition:x=>valid('vec3',x)
  }));
  for(const type of ['vec2','vec3','vec4','srgb','srgb-linear','rgb8'])tests.set(type,x=>valid(type,x));
  function validator(t){
    if(!known(t))return undefined;
    if(tests.has(t))return tests.get(t);
    if(!K.known(t)){
      const check=validator(element(t));
      return values=>Array.isArray(values)&&every(values,check);
    }
    return original('KIT.procedural.graphTypes.validator')(t);
  }
  function identifier(s,world=false,limit=world?96:64){
    if(typeof s!=='string'||!K.bound(s.length,limit)||K.reserved(s))return false;
    for(let i=0;i<s.length;i++)if(!K.identifier(s.charCodeAt(i),i===0,world))return false;
    return true;
  }
  function description(type){
    const key=String(type),label=K.description(key);
    return label===key?type:label;
  }
  return {known,identifier,record,validType,validResultType,validInputType,fnCompatible,compatible,validator,
    description,conversion:(a,b)=>K.conversion(a+'/'+b)||undefined};
}
export function installGroups({ink,provide,original},{valid,literal}){
  const K=Object.fromEntries(Object.entries(ink('portgraph_groups')).filter(([key])=>key.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const api={...types(K,valid,original),valid,literal};
  const {validType,validResultType,validInputType,fnCompatible,compatible,description,conversion,validator}=api;
  const bind=(name,fn,partial=false)=>provide('KIT.procedural.'+name,fn,{partial});
  for(const [key,fn] of Object.entries({validType,validResultType,validInputType,compatible:fnCompatible}))
    bind('graphFunctions.'+key,fn);
  for(const [key,fn] of Object.entries({compatible,description,conversion,validator}))
    bind('graphTypes.'+key,fn,key==='validator');
  const {stableSort,operations,seedFor}=arrayOperations(K,api);
  for(const [key,fn] of Object.entries(zoneOperations(K,api,seedFor)))bind('graph.'+key,fn);
  for(const [key,fn] of Object.entries(schemaOperations(K,api,original)))bind('graph.'+key,fn,true);
  bind('graph.arrays.stableSort',stableSort);
  for(const [key,fn] of Object.entries(operations)){
    for(const branch of ['graph','graph.arrays'])bind(branch+'.operations.'+key.replace('.','%2E')+'.specialize',fn);
  }
  for(const [name,fn] of Object.entries(controlOperations(K,api))){
    for(const branch of ['graph','graphFunctions'])bind(branch+'.operations.fn%2E'+name+'.specialize',fn);
  }
}
