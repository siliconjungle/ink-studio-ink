import {numberValue} from './numeric-values.mjs';

function decode(value){
  if(Array.isArray(value))return value.map(decode);
  if(!value||typeof value!=='object'||Object.hasOwn(value,'F64Bits'))return numberValue(value);
  return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,decode(v)]));
}
const fallback={number:0,boolean:false,string:''};
function reader(input,bindings){
  const {index,kind}=input;
  if(kind==='defined')return args=>args[index]!==undefined;
  if(kind==='argument')return input.optional?
    args=>args[index]===undefined?fallback[input.type]:args[index]:
    args=>args[index];
  if(kind==='constant'){
    const value=input.name==='Infinity'?Infinity:NaN;
    return ()=>value;
  }
  if(kind==='capture'&&!Object.hasOwn(bindings,input.name))throw Error('No binding for '+input.name);
  if(kind!=='field'&&kind!=='capture')throw Error('Unknown parameter binding '+kind);
  return args=>{
    let value=kind==='field'?args[index]:bindings[input.name];
    for(const key of input.path)value=value[key];
    return value;
  };
}
export function bindParameters(call,layout,bindings={}){
  if(typeof call!=='function')throw TypeError('Missing compiled Ink function');
  const read=layout.map(entry=>reader(entry,bindings));
  return (...args)=>decode(call(...read.map(get=>get(args))));
}
