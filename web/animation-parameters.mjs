import {numberValue} from './numeric-values.mjs';

function decode(value){
  if(Array.isArray(value))return value.map(decode);
  if(!value||typeof value!=='object'||Object.hasOwn(value,'F64Bits'))return numberValue(value);
  return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,decode(v)]));
}
const fallback={number:0,boolean:false,string:''};
const missing=type=>type==='number'?NaN:fallback[type];
function reader(input,bindings){
  const {index,kind}=input;
  if(kind==='defined')return args=>args[index]!==undefined;
  if(kind==='marker')return input.type==='boolean'?
    args=>args[index][input.path[0]]!==null:args=>+args[index][input.path[0]];
  if(kind==='argument')return input.optional?
    args=>args[index]===undefined?fallback[input.type]:args[index]:
    args=>args[index]===undefined?missing(input.type):args[index];
  if(kind==='constant'){
    const value=input.name==='Infinity'?Infinity:NaN;
    return ()=>value;
  }
  if(kind==='capture'&&!Object.hasOwn(bindings,input.name))throw Error('No binding for '+input.name);
  if(kind!=='field'&&kind!=='capture')throw Error('Unknown parameter binding '+kind);
  const width=/^number\[(\d+)\]$/.exec(input.type);
  return args=>{
    let value=kind==='field'?args[index]:bindings[input.name];
    if(input.empty==='undefined'&&value===undefined||input.empty==='falsy'&&!value)value={};
    for(const key of input.path)value=value[key];
    if(input.selector){
      const key=args[input.selector.index];
      value=value[input.selector.fallback===undefined?key:key||input.selector.fallback];
    }
    if(input.presence)return value!==undefined;
    if(width)return Array.from({length:+width[1]},(_,i)=>+value[i]);
    // Missing numeric options behave like JS undefined in arithmetic and
    // truthiness tests. Explicit checks use a distinct presence argument.
    return value===undefined?missing(input.type):value;
  };
}
export function bindParameters(call,layout,bindings={}){
  if(typeof call!=='function')throw TypeError('Missing compiled Ink function');
  const read=layout.map(entry=>reader(entry,bindings));
  return (...args)=>decode(call(...read.map(get=>get(args))));
}
export function bindKernel(ink,{id,layout,sampler,marker,batch,destination},bindings={}){
  const finish=bindParameters(ink[id],layout,bindings);
  if(destination)return (...args)=>{
    const values=finish(...args),out=args[destination.index];
    if(!Array.isArray(values)||values.length!==destination.width)throw Error('Incomplete Ink destination');
    for(let i=0;i<values.length;i++)out[i]=values[i];
    return out;
  };
  if(batch){
    const measure=bindParameters(ink[batch.id],batch.layout,bindings);
    return (...args)=>{
      const count=measure(...args);
      if(count===0)return [];
      args.length=batch.arity;
      if(count<=batch.limit)return finish(...args,0,count);
      const values=new Array(count);
      for(let i=0;i<count;i+=batch.limit){
        const part=finish(...args,i,count-i);
        if(part.length!==Math.min(batch.limit,count-i))throw Error('Incomplete Ink batch');
        for(let k=0;k<part.length;k++)values[i+k]=part[k];
      }
      return values;
    };
  }
  if(marker)return (...args)=>{
    const out=finish(...args);
    if(out.written)args[marker.index][marker.field]=out.value;
    return out.result;
  };
  if(!sampler)return finish;
  const plan=bindParameters(ink[sampler.id],sampler.layout,bindings);
  const {callback,arity,width}=sampler,unused=new Array(width).fill(0);
  return (...args)=>{
    const read=args[callback],inputs=[];
    for(let i=0;i<arity;i++)if(i!==callback)inputs.push(args[i]);
    const [active,...times]=plan(...inputs);
    // A sampler can return the same scratch vector on every call. Resolve
    // all calls in order before reading any component, as the source does.
    const values=times.map(t=>active?read(t):unused);
    const samples=values.map(value=>Array.from({length:width},(_,i)=>+value[i]));
    return finish(...inputs,...samples);
  };
}
