import {recordShape} from './record-shapes.mjs';
import {numberValue} from './numeric-values.mjs';

// A numeric input can legitimately be non-finite. Exclude holes, accessors,
// inherited elements and ambiguous shapes before entering a fixed kernel.
const predicates=new Map([
  ['number',value=>typeof value==='number'],
  ['string',value=>typeof value==='string'&&!/[\ud800-\udfff]/u.test(value)],
  ['boolean',value=>typeof value==='boolean']
]);
const invalid=()=>false;
function predicate(type){
  const cached=predicates.get(type);
  if(cached)return cached;
  if(typeof type!=='string')return invalid;
  const fields=recordShape(type);
  if(fields){
    const children=[...fields].map(([name,t])=>[name,predicate(t)]);
    const test=value=>{
      if(!value||typeof value!=='object'||Array.isArray(value))return false;
      const proto=Object.getPrototypeOf(value);
      if(proto!==null&&proto!==Object.prototype)return false;
      const keys=Reflect.ownKeys(value);
      return keys.length===children.length&&children.every(([name,check],i)=>{
        if(keys[i]!==name)return false;
        const d=Object.getOwnPropertyDescriptor(value,name);
        return d?.enumerable&&Object.hasOwn(d,'value')&&check(d.value);
      });
    };
    predicates.set(type,test);
    return test;
  }
  const match=/^(.+)\[(0|[1-9]\d*|)\]$/.exec(type);
  if(!match||+match[2]>4096)return invalid;
  const item=predicate(match[1]),width=match[2]===""?null:+match[2];
  if(item===invalid)return invalid;
  const test=value=>{
    if(!Array.isArray(value)||width!==null&&value.length!==width)return false;
    for(let i=0;i<value.length;i++){
      const entry=Object.getOwnPropertyDescriptor(value,i);
      if(!entry||!Object.hasOwn(entry,'value')||!item(entry.value))return false;
    }
    return true;
  };
  predicates.set(type,test);
  return test;
}
export const matchesShape=(value,type)=>predicate(type)(value);
export function decodeVector(value){
  if(Array.isArray(value))return value.map(decodeVector);
  if(!value||typeof value!=='object'||Object.hasOwn(value,'F64Bits'))return numberValue(value);
  return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,decodeVector(v)]));
}

const N='number',U='number[2]',V='number[3]',M='number[9]';
// Only these reviewed read-only signatures are API replacements. Source
// discovery never registers additional candidates at runtime.
export const vectorKernels=[
  ['KIT.V.add','vectorAdd',[V,V]],
  ['KIT.V.cross','vectorCross',[V,V]],
  ['KIT.V.dist','vectorDistance',[V,V]],
  ['KIT.V.dot','vectorDot',[V,V]],
  ['KIT.V.len','vectorLength',[V]],
  ['KIT.V.lerp','vectorLerp',[V,V,N]],
  ['KIT.V.mad','vectorMad',[V,V,N]],
  ['KIT.V.mul','vectorScale',[V,N]],
  ['KIT.V.sub','vectorSub',[V,V]],
  ['KIT.M.cols','matrixColumns',[V,V,V]],
  ['KIT.M.det','matrixDeterminant',[M]],
  ['KIT.M.id','matrixIdentity',[]],
  ['KIT.M.tr','matrixTranspose',[M]],
  ['KIT.Q.id','quaternionIdentity',[]],
  ['KIT.poly2.rect','rectangle',[N,N]],
  ['KIT.revolvePoint','revolvePoint',[V,N,N,N]],
  ['MeshUV.area2','uvArea',[U,U,U]],
  ['MeshUV.sameUV','uvEqual',[U,U]],
  ['KIT.world.agentStorage.sameVector','agentSameVector',[V,V]],
  ['KIT.curveSplats.renderKernel.overlapsDepth','overlapsDepth',[U,U]],
  ['ColorCurves.luminance','luminance',[V]],
  ['KIT.procedural.materials.colorCurves.luminance','luminance',[V]]
];

// The reviewed kernels above only read literal subscripts. In particular,
// packed XYZ callers may provide a fourth, unused component. Copy only the
// declared prefix when crossing that boundary, never for length-sensitive
// generated operations such as Array.map.
function input(type,path){
  if(type===N)return value=>{
    if(typeof value!=='number')throw TypeError(path+' expects numeric coordinates');
    return value;
  };
  const n=Number(type.slice(7,-1));
  return value=>{
    if(!(Array.isArray(value)||ArrayBuffer.isView(value))||!(value.length>=n))
      throw TypeError(path+' needs '+n+' numeric components');
    const data=new Array(n);
    for(let i=0;i<n;i++){
      const x=value[i];
      if(typeof x!=='number')throw TypeError(path+' expects numeric coordinates');
      data[i]=x;
    }
    return data;
  };
}

// Keep the list entries available to other generated Ink users. The JS
// signatures below can skip building a temporary list per vector.
export function componentSignature(types){
  return types[0]===V&&[V,V+','+V,V+','+N,V+','+V+','+N].includes(types.join(','));
}
function componentCall(fn,types,path){
  function check(v){
    if(!(Array.isArray(v)||ArrayBuffer.isView(v))||!(v.length>=3))
      throw TypeError(path+' needs 3 numeric components');
  }
  function scalar(v){
    if(typeof v!=='number')throw TypeError(path+' expects numeric coordinates');
    return v;
  }
  function result(v){
    if(typeof v==='number')return v;
    if(Array.isArray(v)&&v.length===3&&typeof v[0]==='number'&&typeof v[1]==='number'&&typeof v[2]==='number')return v;
    return decodeVector(v);
  }
  if(types.length===1)return a=>{
    check(a);
    return result(fn(scalar(a[0]),scalar(a[1]),scalar(a[2])));
  };
  if(types[1]===N)return (a,n)=>{
    check(a);
    return result(fn(scalar(a[0]),scalar(a[1]),scalar(a[2]),scalar(n)));
  };
  if(types.length===2)return (a,b)=>{
    check(a);
    const x=scalar(a[0]),y=scalar(a[1]),z=scalar(a[2]);
    check(b);
    return result(fn(x,y,z,scalar(b[0]),scalar(b[1]),scalar(b[2])));
  };
  return (a,b,n)=>{
    check(a);
    const x=scalar(a[0]),y=scalar(a[1]),z=scalar(a[2]);
    check(b);
    return result(fn(x,y,z,scalar(b[0]),scalar(b[1]),scalar(b[2]),scalar(n)));
  };
}

export function vectorBindings(module){
  const bindings=new Map(),shared=new Map();
  for(const [path,name,types] of vectorKernels){
    if(!shared.has(name)){
      const fn=module[name];
      if(typeof fn!=='function')throw Error('Missing raised geometry kernel '+name);
      const args=types.map(type=>input(type,path));
      const flat=componentSignature(types)&&module[name+'Components'];
      const invoke=flat?componentCall(flat,types,path):
        (...values)=>decodeVector(fn(...args.map((convert,i)=>convert(values[i]))));
      Object.defineProperty(invoke,'length',{value:args.length});
      shared.set(name,invoke);
    }
    bindings.set(path,shared.get(name));
  }
  return bindings;
}
