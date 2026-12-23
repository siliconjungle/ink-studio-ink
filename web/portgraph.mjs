import {installRuntime} from './portgraph-runtime.mjs';
import {installDispatch} from './portgraph-dispatch.mjs';
import {installServices} from './portgraph-services.mjs';
import {installNodes} from './portgraph-nodes.mjs';
import {installTimeline} from './portgraph-timeline.mjs';
import {installAssets} from './portgraph-assets.mjs';
import {vectors} from './portgraph-vectors.mjs';
import {installGroups} from './portgraph-groups.mjs';
import {installOutputs} from './portgraph-outputs.mjs';
import {rasterRuns} from './portgraph-raster.mjs';
import {conversions} from './portgraph-conversions.mjs';

const scalars=['number','integer'],vectorTypes=['vec2','vec3','vec4'],colors=['srgb','srgb-linear'];
const types=[...scalars,...vectorTypes,...colors,'unitScalar','boolean','string'];
const casts=[...scalars,'boolean','unitScalar'];
const rounding={type:'string',default:'exact'};
const binary=type=>({a:type,b:type});
const unit=x=>Number.isFinite(x)&&x>=0&&x<=1;
const tuple=(a,width,predicate)=>Array.isArray(a)&&a.length===width&&Array.from(a).every(predicate);
function valid(type,x){
  switch(type){
    case 'number':return Number.isFinite(x);
    case 'integer':return Number.isSafeInteger(x);
    case 'unitScalar':return unit(x);
    case 'boolean':case 'string':return typeof x===type;
    case 'srgb':case 'srgb-linear':case 'rgb8':
      return [3,4].includes(x?.length)&&tuple(x,x.length,(v,i)=>type==='rgb8'?
        Number.isFinite(v)&&v>=0&&v<=255:type==='srgb'||i===3?unit(v):Number.isFinite(v));
    default:return tuple(x,Number(type.at(-1)),Number.isFinite);
  }
}
function typed(type,inputs,compute){
  return {inputs,outputs:{value:type},run(values){
    const value=compute(values);
    if(!valid(type,value))throw new RangeError('Function operation result is outside the '+type+' domain');
    return {value};
  }};
}
function literal(node,key,fallback){
  const item=Object.hasOwn(node.inputs??{},key)?node.inputs[key]:node.params?.[key];
  if(item===undefined)return fallback;
  if(item&&typeof item==='object'&&!Array.isArray(item)){
    if(Object.hasOwn(item,'value'))return item.value;
    if(['input','node','keys'].some(k=>Object.hasOwn(item,k)))return undefined;
  }
  return item;
}
function need(type,allowed,family){
  if(!allowed.includes(type))throw new TypeError(family+' needs a declared type from '+allowed.join(', '));
}
function choose(node,family,variants,fallback){
  const name=literal(node,'operation',fallback);
  if(typeof name!=='string'||!Object.hasOwn(variants,name))
    throw new RangeError(family+' needs a literal operation from '+Object.keys(variants).join(', '));
  const selected=variants[name],variant=typeof selected==='function'?selected():selected;
  return {...variant,inputs:{operation:{type:'string',default:fallback},...variant.inputs}};
}
function arithmetic(K){
  // Direct run calls may omit sockets. Preserve JS numeric coercion (including
  // undefined -> NaN) before entering the compiler's strict f64 ABI.
  const numeric=fn=>(a,b)=>fn(Number(a),Number(b));
  const binaryOps={add:(a,b)=>typeof a==='string'||typeof b==='string'?NaN:K.add(Number(a),Number(b)),
    subtract:numeric(K.subtract),multiply:numeric(K.multiply),
    divide(a,b){
      if(b===0)throw new RangeError('Function division by zero');
      return K.divide(Number(a),Number(b));
    },
    modulo(a,b){
      if(b===0)throw new RangeError('Function remainder by zero');
      return K.modulo(Number(a),Number(b));
    },min:numeric(K.min),max:numeric(K.max),power:numeric(K.power)};
  function clamp(a,min,max){
    if(min>max)throw new RangeError('Function clamp minimum exceeds maximum');
    return K.clamp(Number(a),Number(min),Number(max));
  }
  function math(node){
    const type=node.type??'number',real=type==='number',variants={};
    need(type,scalars,'fn.math');
    const operators=real?binaryOps:{...binaryOps,
      divide(a,b){
        if(b===0)throw new RangeError('Function division by zero');
        // BigInt conversion rejects fractional inputs on direct run calls.
        return K.integerDivide(Number(BigInt(a)),Number(BigInt(b)));
      },
      power(a,b){
        if(a!==1&&a!==-1&&!(a===0&&b>0)&&b!==0){
          if(b<0||b>52)throw new RangeError('Function power is outside the integer domain');
          BigInt(a); BigInt(b);
        }
        return K.integerPower(a,b);
      }};
    for(const [op,fn] of Object.entries(operators))variants[op]=typed(type,binary(type),({a,b})=>fn(a,b));
    const unary=['negate','abs'];
    if(real)unary.push('floor','ceil','round','sqrt','sin','cos','tan','exp','log');
    for(const op of unary)variants[op]=typed(type,{a:type},({a})=>K[op](Number(a)));
    const bounds={a:type,min:type,max:type};
    variants.clamp=typed(type,bounds,({a,min,max})=>clamp(a,min,max));
    if(real){
      variants.lerp=typed(type,{...binary(type),t:'unitScalar'},({a,b,t})=>K.lerp(Number(a),Number(b),Number(t)));
      variants.atan2=typed(type,{y:type,x:type},({y,x})=>K.atan2(Number(y),Number(x)));
      variants.smoothstep=typed(type,bounds,({a,min,max})=>{
        if(min>=max)throw new RangeError('Function smoothstep needs distinct, increasing bounds');
        return K.smoothstep(Number(a),Number(min),Number(max));
      });
    }
    return choose(node,'fn.math',variants,'add');
  }
  return {binaryOps,math,clamp};
}
function functions(K){
  const rounds={floor:K.floor,ceil:K.ceil,round:K.round,exact:K.exact,trunc:K.trunc};
  function integer({a,rounding}){
    if(!Object.hasOwn(rounds,rounding))throw new RangeError('Unknown function integer rounding policy');
    return rounding==='exact'&&typeof a!=='number'?a:rounds[rounding](Number(a));
  }
  function cast(node){
    const from=literal(node,'from'),to=node.type;
    need(from,casts,'fn.cast source');
    need(to,casts,'fn.cast result');
    const round=to==='integer'&&['number','unitScalar'].includes(from);
    return typed(to,{a:from,from:'string',...(round&&{rounding})},args=>{
      if(round)return integer(args);
      if(to==='boolean')return K.truth(Number(args.a));
      return typeof args.a==='boolean'?K.asNumber(args.a):K.exact(Number(args.a));
    });
  }
  // JS orders strings by UTF-16 code units. Feed the first differing pair
  // (or the common-prefix lengths) to the same comparison as numeric ports.
  function compare(node){
    const type=node.type;
    need(type,types,'fn.compare');
    const variants={};
    const names=['eq','ne'];
    if(scalars.includes(type)||type==='string')names.push('lt','lte','gt','gte');
    for(const op of names)variants[op]=typed('boolean',binary(type),({a,b})=>{
      if(Array.isArray(a)){
        const equal=K.eq(a.length,b.length)&&a.every((v,i)=>K.eq(v,b[i]));
        return op==='eq'?equal:K.not(equal);
      }
      if(typeof a==='string'&&typeof b==='string'){
        for(let i=0;i<a.length&&i<b.length;i++){
          const x=a.charCodeAt(i),y=b.charCodeAt(i);
          if(K.ne(x,y))return K[op](x,y);
        }
        return K[op](a.length,b.length);
      }
      if(typeof a==='boolean'&&typeof b==='boolean')return K[op](K.asNumber(a),K.asNumber(b));
      if((op==='eq'||op==='ne')&&(typeof a!=='number'||typeof b!=='number')){
        const equal=a===b;
        return op==='eq'?equal:K.not(equal);
      }
      return K[op](Number(a),Number(b));
    });
    return choose(node,'fn.compare',variants,'eq');
  }
  function logic(node){
    const variants={};
    for(const op of ['and','or','xor'])variants[op]=typed('boolean',binary('boolean'),({a,b})=>K[op](a,b));
    variants.not=typed('boolean',{a:'boolean'},({a})=>K.not(a));
    return choose(node,'fn.logic',variants,'and');
  }
  function select({type}){
    need(type,types,'fn.select');
    return typed(type,{condition:'boolean',whenTrue:type,whenFalse:type},
      ({condition,whenTrue,whenFalse})=>[whenTrue,whenFalse][K.select(Boolean(condition))]);
  }
  function text(node){
    return choose(node,'fn.text',{
      concat:typed('string',binary('string'),({a,b})=>K.concat(a,b)),
      length:typed('integer',{a:'string'},({a})=>K.length(a)),
      contains:typed('boolean',binary('string'),({a,b})=>K.contains(a,b))
    },'concat');
  }
  return {cast,compare,logic,select,text,integer:typed('integer',{a:'number',rounding},integer).run};
}

function broadcast(K,{arrays,mode,limit=100000}){
  if(!['zip','cycle','hold','cartesian','cartesianReverse'].includes(mode)||!Number.isSafeInteger(limit)||limit<1||limit>100000)
    throw new RangeError('Array broadcast needs an explicit mode and a limit from 1 to 100000');
  if(!arrays||typeof arrays!=='object'||Array.isArray(arrays)||![Object.prototype,null].includes(Object.getPrototypeOf(arrays)))
    throw new TypeError('Array broadcast needs named arrays');
  const keys=Object.keys(arrays).sort(),axes=keys.map(key=>arrays[key]);
  if(!axes.length||!axes.every(Array.isArray))throw new TypeError('Array broadcast needs at least one named array');
  const {status,cells}=K.alignment(axes.map(a=>a.length),mode,limit);
  if(status===1)throw new RangeError('Zip requires equal array lengths');
  if(status===2)throw new RangeError('Array broadcast exceeds its '+limit+' row budget');
  if(status===3)throw new RangeError('Array broadcast exceeds its cell budget');
  let at=0;
  return {value:Array.from({length:cells.length/keys.length},()=>
    Object.fromEntries(keys.map((key,j)=>[key,axes[j][cells[at++]]])))};
}
export function installCore({ink,provide}){
  const K=Object.fromEntries(Object.entries(ink('portgraph_core')).filter(([key])=>key.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const api={typed,choose,need,valid,binary,literal,vectorTypes,colors,...arithmetic(K)};
  const {integer,...simple}=functions(K);
  const {color,runs}=conversions(K,api);
  const prefix='KIT.procedural.graph.';
  function register(key,method,fn,branch='operations.'){
    provide(prefix+branch+key.replaceAll('.','%2E')+'.'+method,fn);
  }
  for(const [name,fn] of Object.entries({...simple,math:api.math,vector:vectors(K,api),color})){
    register('fn.'+name,'specialize',fn);
    provide('KIT.procedural.graphFunctions.operations.fn%2E'+name+'.specialize',fn);
  }
  register('fn.toInteger','run',integer);
  provide('KIT.procedural.graphFunctions.operations.fn%2EtoInteger.run',integer);
  for(const [key,fn] of Object.entries({...runs,...rasterRuns(K,valid)}))register(key,'run',fn);
  const align=args=>broadcast(K,args);
  for(const branch of ['operations.','arrays.operations.'])register('array.broadcast','run',align,branch);
  provide(prefix+'arrays.broadcast',(arrays,{mode,limit}={})=>broadcast(K,{arrays,mode,limit}).value);
}
export function install(bridge){
  installDispatch(bridge,literal);
  installRuntime(bridge);
  installServices(bridge);
  installNodes(bridge);
  installTimeline(bridge);
  installAssets(bridge);
  installCore(bridge);
  installGroups(bridge,{literal,valid});
  installOutputs(bridge,literal);
}
export {literal,valid};
