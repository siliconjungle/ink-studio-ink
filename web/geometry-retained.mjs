// A prepared Ink call owns one immutable copy of its leading argument.
// Small values cost less on the direct ABI. Larger documents can exceed
// the compiler's private capture limits and keep the same direct ABI.
const bits=new DataView(new ArrayBuffer(8));
function argument(value){
  if(typeof value!=='number'||Number.isFinite(value))return value;
  bits.setFloat64(0,value);
  return {F64Bits:bits.getBigUint64(0).toString()};
}
export function retained(module,value,enabled=true){
  const calls=new Map(),captures=new Map();
  return function bind(name){
    if(calls.has(name))return calls.get(name);
    const schema=module.compiledValues?.[name];
    if(!enabled||!schema){
      const invoke=(...args)=>module.functions[name](value,...args);
      calls.set(name,invoke);
      return invoke;
    }
    const {params,result}=schema;
    const first=params[0];
    if(!captures.has(first.identity))captures.set(first.identity,first.capture(value));
    const token=module.prepareCompiled(name,[[0,captures.get(first.identity)]]);
    const invoke=(...args)=>{
      const inputs=args.map((v,i)=>params[i+1].capture(argument(v)));
      return result.materialize(module.callPreparedCompiled(token,inputs));
    };
    calls.set(name,invoke);
    return invoke;
  };
}
